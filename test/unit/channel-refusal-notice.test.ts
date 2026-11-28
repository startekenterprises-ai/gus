/**
 * v0.49.0 — channel-visible terminal refusals.
 *
 * Field (2026-11-28): a bridge build job was refused before running
 * — its context pack was blocked by the Shield gate because the
 * Shield scanner was unreachable ("fetch failed") and the policy is
 * fail-closed. The refusal existed only in the internal runtime
 * log; the Telegram group heard NOTHING, and the operator concluded
 * GUS was dead.
 *
 * Root cause, pinned here: the comm server settles a context-blocked
 * job failed-loudly inside the refusal itself, so when the runtime's
 * job_final arrives, ChannelHost.onJobFinal finds the job already
 * settled and delivers nothing. The sibling refusals never had the
 * gap (cap posts via onCapExceeded; provider errors ride
 * onJobFinal's refusal record; the kill switch is the host's own
 * broadcast). The fix is a dedicated hook — comm server →
 * HostHooks.onContextBlocked → ChannelHost.onContextBlocked — which
 * posts exactly ONE plain-words notice to the job's conversation.
 *
 * Pins:
 *  (a) a context-blocked channel job produces exactly one channel
 *      notice with the plain-words reason (scanner-unreachable and
 *      scan-finding wordings), and the runtime's job_final that
 *      follows produces no second message;
 *  (b) a normally-completing channel job produces no extra notice —
 *      the reply is the only delivery;
 *  (c) a job that already received a terminal delivery gets no
 *      second notice from the hook, however it is invoked;
 *  (d) panel-chat jobs are skipped — the panel already shows job
 *      state, and their behavior is unchanged.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createConnection, type Socket } from "node:net";
import type {
  ChannelAdapter,
  ChannelEvent,
  ControlMessage,
  OutboundMessage,
  RuntimeRequest,
} from "../../packages/shared/src/index.js";
import { LocalReceiptIssuer } from "../../packages/gate/src/index.js";
import { Governor } from "../../packages/control-plane/src/governor.js";
import { JobRunner } from "../../packages/control-plane/src/jobs.js";
import { PolicyStore, DEFAULT_POLICY } from "../../packages/control-plane/src/policy.js";
import { ApprovalEngine } from "../../packages/control-plane/src/approvals.js";
import { CommServer, type HostHooks } from "../../packages/control-plane/src/comm-server.js";
import { ChannelHost } from "../../packages/control-plane/src/channel-host.js";
import {
  ContextAssembler,
  ContextPackStore,
  type ContextPackGate,
} from "../../packages/control-plane/src/context-pack.js";
import { PANEL_CHAT_CONVERSATION } from "../../packages/control-plane/src/panel-chat.js";
import type { Provider } from "../../packages/control-plane/src/providers.js";

const CONV = "-5105648906"; // the bridge group's shape
const REPLY = "All done — the thing is built.";
/** The refusal detail the REAL gate composes when the scanner is
 *  unreachable (shield-gate.ts, fail-closed): the incident's words. */
const UNAVAILABLE_DETAIL =
  "Agent-Shield unavailable (scan request failed: fetch failed) — " +
  "blocked under the operator's fail-closed policy for context-pack; no scan happened";

class RecordingAdapter implements ChannelAdapter {
  readonly name = "telegram";
  handler?: (ev: ChannelEvent) => void;
  sent: OutboundMessage[] = [];
  async start(onEvent: (ev: ChannelEvent) => void): Promise<void> {
    this.handler = onEvent;
  }
  async stop(): Promise<void> {}
  async send(msg: OutboundMessage): Promise<void> {
    this.sent.push(msg);
  }
}

/** The context-pack gate fake, in three moods. The host's own
 *  ingress gate is left unwired in this rig (no scan on the way in);
 *  only the pack assembly's gate decides the job's fate. */
function assemblerGate(mode: "allow" | "unavailable" | "finding"): ContextPackGate {
  return {
    scanSurface: async (_surface: string, _jobId: string, _content: string) => {
      if (mode === "allow") {
        return {
          action: "allow" as const,
          scanned: true,
          verdict: "clean",
          receipt: { receiptId: "rcpt_fake_1" } as never,
          detail: "fake gate allow",
        };
      }
      if (mode === "unavailable") {
        return {
          action: "block" as const,
          scanned: false,
          verdict: "unavailable",
          receipt: undefined as never,
          detail: UNAVAILABLE_DETAIL,
        };
      }
      return {
        action: "block" as const,
        scanned: true,
        verdict: "block",
        receipt: { receiptId: "rcpt_block_fake" } as never,
        detail: "fake gate block: a known injection pattern in the section text",
      };
    },
  };
}

/** A minimal runtime: speaks the comm protocol exactly like
 *  packages/runtime/src/main.ts's refusal path — on a refused
 *  model_response it sends job_update ("model refused: …") and then
 *  job_final ("I couldn't complete that: <detail>"); on a text reply
 *  it sends job_final with the reply. */
class FakeRuntime {
  private sock?: Socket;
  private buf = "";
  private seq = 0;
  private waiters = new Map<string, (m: ControlMessage) => void>();

  constructor(private socketPath: string) {}

  async connect(): Promise<void> {
    this.sock = createConnection(this.socketPath);
    await new Promise<void>((resolve) => this.sock!.once("connect", resolve));
    this.sock.on("data", (chunk) => {
      this.buf += chunk.toString("utf8");
      let idx;
      while ((idx = this.buf.indexOf("\n")) >= 0) {
        const line = this.buf.slice(0, idx);
        this.buf = this.buf.slice(idx + 1);
        if (line.trim()) this.onMessage(JSON.parse(line) as ControlMessage);
      }
    });
    this.send({ t: "hello", runtimeVersion: "test" });
  }

  close(): void {
    this.sock?.destroy();
  }

  private send(req: RuntimeRequest): void {
    this.sock?.write(JSON.stringify(req) + "\n");
  }

  private onMessage(m: ControlMessage): void {
    for (const w of [...this.waiters.values()]) w(m);
    if (m.t === "user_message") void this.runTurn(m.jobId, m.text);
  }

  private async runTurn(jobId: string, text: string): Promise<void> {
    const reqId = `mr${++this.seq}`;
    const res = await new Promise<Extract<ControlMessage, { t: "model_response" }>>((resolve) => {
      const key = `w${++this.seq}`;
      this.waiters.set(key, (m) => {
        if (m.t === "model_response" && m.reqId === reqId) {
          this.waiters.delete(key);
          resolve(m);
        }
      });
      this.send({ t: "model_request", reqId, jobId, workClass: "primary", prompt: text });
    });
    if (!res.ok) {
      // The real runtime's refusal path, verbatim in shape
      // (packages/runtime/src/main.ts).
      this.send({
        t: "job_update",
        jobId,
        note: `model refused: ${res.reason ?? "error"} ${res.detail ?? ""}`,
      });
      this.send({
        t: "job_final",
        jobId,
        text: `I couldn't complete that: ${res.reason === "killed" ? "the kill switch is on" : res.detail ?? "provider error"}`,
      });
      return;
    }
    this.send({ t: "job_final", jobId, text: res.text ?? "" });
  }
}

interface Rig {
  host: ChannelHost;
  jobs: JobRunner;
  adapter: RecordingAdapter;
  providerCalls: string[];
  close(): Promise<void>;
  say(text: string): void;
  onlyJob(): { id: string; state: string };
}

async function rig(mode: "allow" | "unavailable" | "finding"): Promise<Rig> {
  const dir = mkdtempSync(join(tmpdir(), "gus-refusal-notice-"));
  writeFileSync(
    join(dir, "policy.json"),
    JSON.stringify({ ...DEFAULT_POLICY, mac: { workDirs: ["/work"], shellAllowlist: [] } }),
  );
  const governor = new Governor(dir, {
    maxTokensPerJob: 1_000_000,
    maxTokensPerDay: 10_000_000,
    defaultPriceUsdPer1k: 0.01,
  });
  const jobs = new JobRunner(dir, new LocalReceiptIssuer(join(dir, "receipt-stub.key")));
  const approvals = new ApprovalEngine(dir, () => 10 * 60 * 1000);
  const policy = new PolicyStore(join(dir, "policy.json"));
  const store = new ContextPackStore(dir);
  store.ensureSeeded();
  const assembler = new ContextAssembler(store, assemblerGate(mode));
  const providerCalls: string[] = [];
  const provider: Provider = {
    id: "openai",
    model: "scripted-fake",
    modelKey: "fake/scripted",
    maxTokensOut: 256,
    kind: "remote",
    complete: async (prompt: string) => {
      providerCalls.push(prompt);
      return { reply: { text: REPLY }, tokensIn: 120, tokensOut: 40 };
    },
  };
  const adapter = new RecordingAdapter();
  const host = new ChannelHost(dir, governor, jobs, [adapter], approvals);
  const hooks: HostHooks = {
    onRuntimeHello: () => host.onRuntimeHello(),
    onModelIssued: (jobId, text) => host.onModelIssued(jobId, text),
    onModelRefused: (jobId, detail) => host.onModelRefused(jobId, detail),
    noteAuthorizedWrite: (jobId, path, content) => host.noteAuthorizedWrite(jobId, path, content),
    onApprovalRequested: (req) => host.onApprovalRequested(req),
    noteApprovedExecution: (jobId, tool, args) => host.noteApprovedExecution(jobId, tool, args),
    onDenied: (jobId, tool, note) => host.onDenied(jobId, tool, note),
    onCapExceeded: (jobId, detail) => host.onCapExceeded(jobId, detail),
    onContextBlocked: (jobId, blocked) => host.onContextBlocked(jobId, blocked),
    onJobUpdate: (jobId, note) => host.onJobUpdate(jobId, note),
    onJobFinal: (jobId, text) => host.onJobFinal(jobId, text),
    logRuntime: () => {},
  };
  const socketPath = join(dir, "gus.sock");
  const comm = new CommServer(
    socketPath,
    governor,
    jobs,
    hooks,
    policy,
    approvals,
    undefined,
    undefined,
    () => provider,
    undefined,
    undefined,
    undefined,
    undefined,
    undefined,
    assembler,
  );
  host.attachComm(comm);
  await comm.start();
  const runtime = new FakeRuntime(socketPath);
  await runtime.connect();
  await host.start();
  return {
    host,
    jobs,
    adapter,
    providerCalls,
    async close() {
      runtime.close();
      await comm.close();
      approvals.stop();
    },
    say(text: string) {
      adapter.handler?.({
        type: "message",
        message: {
          conversationId: CONV,
          messageId: `m-${Math.random()}`,
          senderId: "7572793265",
          text,
          receivedAt: Date.now(),
        },
      });
    },
    onlyJob() {
      const all = jobs.list(10);
      assert.equal(all.length, 1, "exactly one job should exist");
      return all[0];
    },
  };
}

/** Wait for the conversation to receive n messages, then a settle
 *  beat — a wrongly-eager second delivery would land inside it. */
async function awaitDeliveries(r: Rig, n: number): Promise<void> {
  const deadline = Date.now() + 8_000;
  while (Date.now() < deadline && r.adapter.sent.length < n) {
    await new Promise((res) => setTimeout(res, 10));
  }
  await new Promise((res) => setTimeout(res, 200));
}

test("refusal notice (a): Shield unreachable — exactly one plain-words notice, job_final adds none", async () => {
  const r = await rig("unavailable");
  try {
    r.say("build the thing");
    await awaitDeliveries(r, 1);
    const job = r.onlyJob();
    assert.equal(job.state, "failed-loudly", "the job still settles failed-loudly, as before");
    assert.equal(r.providerCalls.length, 0, "the model was never called");
    assert.equal(
      r.adapter.sent.length,
      1,
      "exactly one channel message: the notice — the runtime's job_final must not add a second",
    );
    const text = r.adapter.sent[0].text;
    assert.equal(r.adapter.sent[0].conversationId, CONV, "the notice goes to the job's own conversation");
    assert.ok(text.includes("stopped before it ran"), "the notice says the job never ran");
    assert.ok(
      text.includes("the Agent Shield scanner could not be reached"),
      "the plain-words reason: the scanner could not be reached",
    );
    assert.ok(text.includes("Nothing was spent"), "the notice says nothing was spent");
    assert.ok(!text.includes("soul"), "no context-pack internals (section names) leak into the notice");
    assert.ok(!text.includes("context pack"), "no internal vocabulary leaks into the notice");
    assert.ok(!text.includes(job.id), "no job id leaks into the notice");
    assert.ok(!text.includes("fetch failed"), "no raw transport detail leaks into the notice");
  } finally {
    await r.close();
  }
});

test("refusal notice (a'): scan finding — the notice names the scan block in plain words", async () => {
  const r = await rig("finding");
  try {
    r.say("build the thing");
    await awaitDeliveries(r, 1);
    const job = r.onlyJob();
    assert.equal(job.state, "failed-loudly");
    assert.equal(r.adapter.sent.length, 1, "exactly one channel message");
    const text = r.adapter.sent[0].text;
    assert.ok(text.includes("stopped before it ran"));
    assert.ok(
      text.includes("the safety scan blocked part of the job's background context"),
      "the plain-words reason: the scan blocked part of the context",
    );
    assert.ok(text.includes("Nothing was spent"));
    assert.ok(!text.includes("injection pattern"), "the scan's raw finding detail does not leak");
    assert.ok(!text.includes(job.id), "no job id leaks into the notice");
  } finally {
    await r.close();
  }
});

test("refusal notice (b): a normally-completing job's reply is the ONLY delivery", async () => {
  const r = await rig("allow");
  try {
    r.say("build the thing");
    await awaitDeliveries(r, 1);
    const job = r.onlyJob();
    assert.equal(job.state, "verified-done");
    assert.equal(r.adapter.sent.length, 1, "no extra notice rides along with a normal completion");
    assert.equal(r.adapter.sent[0].text, REPLY, "the one delivery is the job's reply itself");
  } finally {
    await r.close();
  }
});

test("refusal notice (c): a job that already delivered gets no second notice from the hook", async () => {
  const r = await rig("allow");
  try {
    r.say("build the thing");
    await awaitDeliveries(r, 1);
    const job = r.onlyJob();
    assert.equal(job.state, "verified-done");
    assert.equal(r.adapter.sent.length, 1);
    // The refusal hook firing late (or twice) for a job whose reply
    // already posted must not produce a second message.
    r.host.onContextBlocked(job.id, `the "soul" section of the context pack was blocked (${UNAVAILABLE_DETAIL})`);
    r.host.onContextBlocked(job.id, `the "soul" section of the context pack was blocked (${UNAVAILABLE_DETAIL})`);
    await new Promise((res) => setTimeout(res, 100));
    assert.equal(r.adapter.sent.length, 1, "no second notice after a delivered reply");
  } finally {
    await r.close();
  }
});

test("refusal notice (c'): the hook itself posts exactly once for an undelivered job", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-refusal-direct-"));
  const governor = new Governor(dir, { maxTokensPerJob: 100, maxTokensPerDay: 10_000 });
  const jobs = new JobRunner(dir, new LocalReceiptIssuer(join(dir, "receipt-stub.key")));
  const adapter = new RecordingAdapter();
  const host = new ChannelHost(dir, governor, jobs, [adapter]);
  await host.start();
  const job = jobs.create("chat", CONV, "build the thing");
  jobs.transition(job.id, "running");
  const blocked = `the "soul" section of the context pack was blocked by the Agent-Shield gate (${UNAVAILABLE_DETAIL})`;
  host.onContextBlocked(job.id, blocked);
  host.onContextBlocked(job.id, blocked);
  await new Promise((res) => setTimeout(res, 100));
  assert.equal(adapter.sent.length, 1, "two hook invocations, one notice");
  assert.ok(adapter.sent[0].text.includes("the Agent Shield scanner could not be reached"));
});

test("refusal notice (d): panel-chat jobs are skipped — the panel shows job state itself", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-refusal-panel-"));
  const governor = new Governor(dir, { maxTokensPerJob: 100, maxTokensPerDay: 10_000 });
  const jobs = new JobRunner(dir, new LocalReceiptIssuer(join(dir, "receipt-stub.key")));
  const adapter = new RecordingAdapter();
  const host = new ChannelHost(dir, governor, jobs, [adapter]);
  await host.start();
  const job = jobs.create("chat", PANEL_CHAT_CONVERSATION, "build the thing");
  jobs.transition(job.id, "running");
  host.onContextBlocked(job.id, `the "soul" section of the context pack was blocked (${UNAVAILABLE_DETAIL})`);
  await new Promise((res) => setTimeout(res, 100));
  assert.equal(adapter.sent.length, 0, "no channel notice for a panel-originated job");
});
