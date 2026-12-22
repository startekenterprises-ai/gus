/**
 * v0.99.0 approval wiring — decideActionClass at the park site.
 *
 * v0.99.0 shipped the learned approval policy (Open/Balanced/
 * Locked, always/ask/never per action class) but nothing consulted
 * it where tool calls actually park. This pins the wiring:
 *  - ToolClass -> action class mapping, with destructive /
 *    external-send / pay landing on floor classes (delete/send/
 *    pay) that can never be learned "always" — in Balanced they
 *    ask every time, by construction.
 *  - decideActionClass outcomes the park site relies on: learned
 *    write-always proceeds, hand-edited floor-always still asks,
 *    never refuses, Locked ignores learned always.
 *  - The CommServer park site, behaviorally: enforcing + proceed
 *    executes stamped and unparked; ask parks as before; refuse
 *    denies loud with no park and no execution; permissive never
 *    consults the decision fn (its path is unchanged); an absent
 *    fn parks exactly as pre-v0.99 (the canary contract); and a
 *    floor class parks even when the preset file says Open while
 *    the Governor enforces.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createConnection, type Socket } from "node:net";
import type { ControlMessage } from "../../packages/shared/src/index.js";
import { LocalReceiptIssuer } from "../../packages/gate/src/index.js";
import { Governor } from "../../packages/control-plane/src/governor.js";
import { JobRunner } from "../../packages/control-plane/src/jobs.js";
import { PolicyStore, DEFAULT_POLICY } from "../../packages/control-plane/src/policy.js";
import { ApprovalEngine } from "../../packages/control-plane/src/approvals.js";
import {
  CommServer, actionClassForToolClass, type HostHooks,
} from "../../packages/control-plane/src/comm-server.js";
import {
  applyShieldPreset, decideActionClass, learnApprovalChoice,
  NEVER_ALWAYS_CLASSES, writeApprovalPolicy,
} from "../../packages/control-plane/src/approval-policy.js";
import {
  loadGovernorMode, writeGovernorMode,
} from "../../packages/control-plane/src/governor-mode.js";

const tempDir = (prefix: string) => mkdtempSync(join(tmpdir(), prefix));

// ---------------------------------------------------------- mapping + floors

test("mapping: destructive/external-send/pay land on floors; read/write keep their names", () => {
  assert.equal(actionClassForToolClass("destructive"), "delete");
  assert.equal(actionClassForToolClass("external-send"), "send");
  assert.equal(actionClassForToolClass("pay"), "pay");
  assert.equal(actionClassForToolClass("write"), "write");
  assert.equal(actionClassForToolClass("read"), "read");
  for (const floor of ["delete", "send", "pay"]) {
    assert.ok(NEVER_ALWAYS_CLASSES.has(floor), `${floor} is never always-eligible`);
  }
  assert.ok(!NEVER_ALWAYS_CLASSES.has("write"));
  assert.ok(!NEVER_ALWAYS_CLASSES.has("read"));
});

test("decide: write-always proceeds; floors never proceed; never refuses; Locked asks", () => {
  const dir = tempDir("gus-apprwire-decide-");
  // Balanced, nothing learned: ask.
  assert.equal(decideActionClass(dir, "write").decision, "ask");
  // Learned write-always: proceed (the Mac-click un-park).
  assert.equal(learnApprovalChoice(dir, "write", "always", "test").learned, true);
  assert.equal(decideActionClass(dir, "write").decision, "proceed");
  // Floors refuse to learn always — via the API and via a
  // hand-edited policy file alike.
  for (const floor of ["delete", "send", "pay"]) {
    assert.equal(learnApprovalChoice(dir, floor, "always", "test").learned, false);
    assert.equal(decideActionClass(dir, floor).decision, "ask", `${floor} asks in Balanced`);
  }
  writeApprovalPolicy(dir, {
    preset: "balanced",
    classes: { write: "always", delete: "always", send: "always", pay: "always" },
  }, "test");
  assert.equal(decideActionClass(dir, "write").decision, "proceed");
  for (const floor of ["delete", "send", "pay"]) {
    assert.equal(decideActionClass(dir, floor).decision, "ask",
      `hand-edited ${floor}:always is downgraded to ask`);
  }
  // Learned never refuses — floors included (never is always safe).
  learnApprovalChoice(dir, "write", "never", "test");
  assert.equal(decideActionClass(dir, "write").decision, "refuse");
  learnApprovalChoice(dir, "pay", "never", "test");
  assert.equal(decideActionClass(dir, "pay").decision, "refuse");
  // Locked ignores learned always.
  learnApprovalChoice(dir, "write", "always", "test");
  applyShieldPreset(dir, "locked", "test");
  assert.equal(decideActionClass(dir, "write").decision, "ask");
});

// ---------------------------------------------------------- comm park site

interface Stack {
  dir: string;
  jobs: JobRunner;
  approvals: ApprovalEngine;
  decisionCalls: string[];
  stamps: string[];
  denied: string[];
  macExecutions: () => number;
  close(): Promise<void>;
  makeJob(input: string): string;
  toolCall(
    jobId: string, tool: string,
    declaredClass: "read" | "write" | "destructive" | "external-send" | "pay",
    args: Record<string, unknown>,
  ): Promise<ToolResult>;
}

type ToolResult = Extract<ControlMessage, { t: "tool_result" }>;

async function startStack(opts: {
  mode?: "enforcing" | "permissive";
  wireDecision?: boolean;
} = {}): Promise<Stack> {
  const dir = tempDir("gus-apprwire-comm-");
  if (opts.mode === "permissive") writeGovernorMode(dir, "permissive", "test");
  writeFileSync(join(dir, "policy.json"), JSON.stringify({
    ...DEFAULT_POLICY,
    mac: { ...DEFAULT_POLICY.mac, workDirs: ["/work"] },
  }));

  const governor = new Governor(dir, { maxTokensPerJob: 1_000_000, maxTokensPerDay: 10_000_000 });
  const jobs = new JobRunner(dir, new LocalReceiptIssuer(join(dir, "receipt-stub.key")));
  const approvals = new ApprovalEngine(dir, () => 10 * 60 * 1000);
  const policy = new PolicyStore(join(dir, "policy.json"));
  const decisionCalls: string[] = [];
  const stamps: string[] = [];
  const denied: string[] = [];
  let macExecutions = 0;

  const hooks: HostHooks = {
    onRuntimeHello: () => {},
    onModelIssued: () => {},
    onModelRefused: () => {},
    noteAuthorizedWrite: () => {},
    onApprovalRequested: () => {},
    noteApprovedExecution: () => {},
    onDenied: (_jobId, _tool, note) => denied.push(note),
    onCapExceeded: () => {},
    onJobUpdate: () => {},
    onJobFinal: async () => {},
    onPermissiveAction: (_jobId, detail) => stamps.push(detail),
    logRuntime: () => {},
  };
  const socketPath = join(dir, "gus.sock");
  const comm = new CommServer(
    socketPath, governor, jobs, hooks, policy, approvals,
    undefined, // fetchGate
    undefined, // shieldGate
    undefined, // providerFactory
    undefined, // gmailGate
    { execute: async () => { macExecutions++; return { ok: true, summary: "mac action done" }; } },
    () => loadGovernorMode(dir),
    undefined, // approverFn
    undefined, // githubGate
    undefined, // contextPack
    undefined, // memoryGate
    undefined, // imessageGate
    undefined, // utilitiesGate
    opts.wireDecision === false
      ? undefined
      : (actionClass) => {
          decisionCalls.push(actionClass);
          return decideActionClass(dir, actionClass);
        },
  );
  await comm.start();
  const sock: Socket = createConnection(socketPath);
  await new Promise<void>((resolve) => sock.once("connect", resolve));
  const received: ControlMessage[] = [];
  let buf = "";
  sock.on("data", (chunk) => {
    buf += chunk.toString("utf8");
    let idx;
    while ((idx = buf.indexOf("\n")) >= 0) {
      const line = buf.slice(0, idx);
      buf = buf.slice(idx + 1);
      if (line.trim()) received.push(JSON.parse(line) as ControlMessage);
    }
  });
  sock.write(JSON.stringify({ t: "hello", runtimeVersion: "test" }) + "\n");

  let seq = 0;
  return {
    dir, jobs, approvals, decisionCalls, stamps, denied,
    macExecutions: () => macExecutions,
    async close() {
      sock.destroy();
      await comm.close();
      approvals.stop();
    },
    makeJob(input: string): string {
      const job = jobs.create("chat", "conv-1", input);
      jobs.transition(job.id, "running");
      return job.id;
    },
    async toolCall(jobId, tool, declaredClass, args) {
      const reqId = `req_${++seq}`;
      const before = received.length;
      sock.write(JSON.stringify({ t: "tool_call", reqId, jobId, tool, declaredClass, args }) + "\n");
      const deadline = Date.now() + 8000;
      while (Date.now() < deadline) {
        const hit = received
          .slice(before)
          .find((m) => m.t === "tool_result" && (m as { reqId?: string }).reqId === reqId);
        if (hit) return hit as ToolResult;
        await new Promise((r) => setTimeout(r, 10));
      }
      throw new Error(`no tool_result for ${reqId}`);
    },
  };
}

const CLICK = { x: 10, y: 20 };
const ESCAPE_WRITE = { path: "../escape.txt", content: "hello" };

test("comm enforcing: learned write-always executes unparked, stamped", async () => {
  const s = await startStack();
  try {
    learnApprovalChoice(s.dir, "write", "always", "test");
    const jobId = s.makeJob("click the button");
    const res = await s.toolCall(jobId, "mac.click", "write", CLICK);
    assert.equal(res.status, "authorized", "the learned-always call executes");
    assert.equal(s.macExecutions(), 1);
    assert.deepEqual(s.decisionCalls, ["write"], "consulted once, with the mapped class");
    assert.equal(s.approvals.pending().length, 0, "nothing parked");
    assert.equal(s.jobs.get(jobId)?.state, "running", "the job never parked");
    assert.ok(
      s.stamps.some((d) => d.includes('learned "always" for write')),
      "the let-through is stamped with its reason",
    );
  } finally {
    await s.close();
  }
});

test("comm enforcing: no learned rule asks — the park is unchanged", async () => {
  const s = await startStack();
  try {
    const jobId = s.makeJob("click the button");
    const res = await s.toolCall(jobId, "mac.click", "write", CLICK);
    assert.equal(res.status, "needs_approval");
    assert.deepEqual(s.decisionCalls, ["write"]);
    assert.ok(s.approvals.pendingForJob(jobId), "the park exists");
    assert.equal(s.jobs.get(jobId)?.state, "needs-approval");
    assert.equal(s.macExecutions(), 0, "nothing executed");
  } finally {
    await s.close();
  }
});

test("comm enforcing: learned never refuses loud — no park, no execution", async () => {
  const s = await startStack();
  try {
    learnApprovalChoice(s.dir, "write", "never", "test");
    const jobId = s.makeJob("click the button");
    const res = await s.toolCall(jobId, "mac.click", "write", CLICK);
    assert.equal(res.status, "denied");
    assert.ok(res.note?.includes("learned approval policy"), "the refusal names its source");
    assert.ok(res.note?.includes('learned "never" for write'), "and the rule");
    assert.equal(s.denied.length, 1, "onDenied fired");
    assert.equal(s.approvals.pending().length, 0, "nothing parked");
    assert.equal(s.macExecutions(), 0, "nothing executed");
    assert.equal(s.jobs.get(jobId)?.state, "failed-loudly");
  } finally {
    await s.close();
  }
});

test("comm enforcing: floor classes park despite hand-edited always", async () => {
  const s = await startStack();
  try {
    writeApprovalPolicy(s.dir, {
      preset: "balanced",
      classes: { write: "always", delete: "always", send: "always", pay: "always" },
    }, "test");
    // workspace_write escaping the jail classifies destructive -> delete.
    const delJob = s.makeJob("write outside");
    const del = await s.toolCall(delJob, "workspace_write", "write", ESCAPE_WRITE);
    assert.equal(del.status, "needs_approval", "destructive parks in Balanced, always");
    // A pay-class call maps to the pay floor.
    const payJob = s.makeJob("pay the invoice");
    const pay = await s.toolCall(payJob, "pay_invoice", "pay", { amount: 5 });
    assert.equal(pay.status, "needs_approval", "pay parks in Balanced, always");
    assert.deepEqual(s.decisionCalls, ["delete", "pay"], "mapped to the floor classes");
    assert.ok(s.approvals.pendingForJob(delJob));
    assert.ok(s.approvals.pendingForJob(payJob));
  } finally {
    await s.close();
  }
});

test("comm enforcing: Open preset with Governor flipped back still parks floors", async () => {
  const s = await startStack();
  try {
    // Open writes permissive; flipping the Governor back to
    // enforcing on its own leaves preset=open + enforcing, where
    // decideActionClass says proceed for everything. Non-floors
    // may proceed; floors must still ask.
    applyShieldPreset(s.dir, "open", "test");
    writeGovernorMode(s.dir, "enforcing", "test");
    const clickJob = s.makeJob("click the button");
    const click = await s.toolCall(clickJob, "mac.click", "write", CLICK);
    assert.equal(click.status, "authorized", "non-floor proceeds under Open");
    const delJob = s.makeJob("write outside");
    const del = await s.toolCall(delJob, "workspace_write", "write", ESCAPE_WRITE);
    assert.equal(del.status, "needs_approval", "the floor guard parks it anyway");
    assert.ok(s.approvals.pendingForJob(delJob));
  } finally {
    await s.close();
  }
});

test("comm permissive: decision fn is never consulted — path unchanged", async () => {
  const s = await startStack({ mode: "permissive" });
  try {
    // Even a learned never must not bite in permissive: the mode's
    // let-through (with approver routing) owns this path.
    learnApprovalChoice(s.dir, "write", "never", "test");
    const jobId = s.makeJob("click the button");
    const res = await s.toolCall(jobId, "mac.click", "write", CLICK);
    assert.equal(res.status, "authorized");
    assert.deepEqual(s.decisionCalls, [], "not consulted in permissive");
    assert.ok(s.stamps.some((d) => d.includes("PERMISSIVE")), "the v0.4 stamp, unchanged");
    assert.equal(s.approvals.pending().length, 0);
  } finally {
    await s.close();
  }
});

test("comm enforcing without the fn: parks exactly as before (canary contract)", async () => {
  const s = await startStack({ wireDecision: false });
  try {
    learnApprovalChoice(s.dir, "write", "always", "test");
    const jobId = s.makeJob("click the button");
    const res = await s.toolCall(jobId, "mac.click", "write", CLICK);
    assert.equal(res.status, "needs_approval", "absent fn = park, learned rules unread");
    assert.ok(s.approvals.pendingForJob(jobId));
    assert.equal(s.macExecutions(), 0);
  } finally {
    await s.close();
  }
});

test("main wires decideActionClass into the CommServer", () => {
  const main = readFileSync(
    join(process.cwd(), "packages/control-plane/src/main.ts"), "utf8");
  assert.ok(main.includes("decideActionClass"), "imported in main.ts");
  assert.ok(
    main.includes("(actionClass) => decideActionClass(stateDir, actionClass)"),
    "passed as the approval decision fn",
  );
});
