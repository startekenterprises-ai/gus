/**
 * v0.93.0: the model brain plugged into the Twilio phone
 * bridge — the receptionist stops being only a script.
 *
 * What is pinned here, all with a fake model (no phone, no
 * provider, no spend):
 *  - Booking capture: multi-turn conversation, structured
 *    fields parsed from the marker line, done on goodbye, the
 *    marker never spoken.
 *  - The price hard line: no sheet = no quoted price ever (an
 *    invented dollar amount is replaced before speaking); a
 *    sheet price passes verbatim; an off-sheet amount does not.
 *  - Fallback: model error and model silence (timeout) hand
 *    the call to the script in plain words, receipt note kept.
 *  - Sentence streaming: sentences reach the voice as they
 *    complete, before generation finishes.
 *  - Call level: Shield block mid-reply stops the reply;
 *    barge-in during generation drops the stale reply and the
 *    interrupting utterance is answered, not lost.
 *  - Provider plain completion: no tool protocol in the
 *    request, SSE deltas parsed (OpenAI-compatible class).
 *  - Config: brain/priceSheet/timeout defensive parse.
 *  - Receipt: structured booking request, owner-to-confirm.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  ModelReceptionistBrain,
  PhoneCall,
  composePhoneReceipt,
  parseMarker,
  parsePhoneConfig,
  pcm16ToMulaw,
  splitSentences,
  type PhoneCallRecord,
  type PhoneModelComplete,
  type PhoneTurn,
} from "@gus/phone";
import { VaultBroker } from "../../packages/vault/src/index.js";
import {
  OpenAiCompatibleProvider,
  type ProviderTransport,
} from "../../packages/control-plane/src/providers.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

const caller = (text: string, ts = 0): PhoneTurn => ({ who: "caller", text, ts });

/** A fake model that answers from a script of replies, streaming
 *  each in small deltas like a real SSE backend. */
function fakeModel(replies: string[]): { complete: PhoneModelComplete; prompts: string[] } {
  const prompts: string[] = [];
  let i = 0;
  const complete: PhoneModelComplete = async (prompt, opts) => {
    prompts.push(prompt);
    const reply = replies[Math.min(i++, replies.length - 1)];
    for (let at = 0; at < reply.length; at += 7) {
      opts.onDelta?.(reply.slice(at, at + 7));
      await sleep(1);
    }
    return reply;
  };
  return { complete, prompts };
}

const marker = (fields: Record<string, string>, done = false) =>
  `@@BOOKING@@ ${JSON.stringify({ name: "", callback: "", job: "", address: "", window: "", message: "", ...fields, done })}`;

// ------------------------------------------------------------ booking capture

test("model brain: booking capture across turns, marker parsed, never spoken", async () => {
  const { complete, prompts } = fakeModel([
    `Sorry to hear that. May I have your name?\n${marker({ job: "water heater leaking" })}`,
    `Thanks, Sam. What is the best callback number?\n${marker({ name: "Sam Rivera", job: "water heater leaking" })}`,
    `Got it. What is the address, and what day works best?\n${marker({ name: "Sam Rivera", callback: "5557654321", job: "water heater leaking" })}`,
    `Thank you, Sam. I have a leaking water heater at 12 Oak Street, tomorrow morning, callback 5 5 5 7 6 5 4 3 2 1. Someone will confirm. Goodbye.\n${marker(
      {
        name: "Sam Rivera",
        callback: "5557654321",
        job: "water heater leaking",
        address: "12 Oak Street",
        window: "tomorrow morning",
      },
      true,
    )}`,
  ]);
  const brain = new ModelReceptionistBrain({ businessName: "the shop", complete });
  assert.match(brain.greeting(), /Thanks for calling the shop/);

  const spoken: string[] = [];
  const say = async (s: string) => {
    spoken.push(s);
    return true;
  };
  let turns: PhoneTurn[] = [caller("my water heater is leaking")];
  let r = await brain.respondStream(turns, say);
  assert.equal(r.done, false);
  assert.equal(r.captured?.job, "water heater leaking");

  turns = [...turns, caller("Sam Rivera")];
  r = await brain.respondStream(turns, say);
  assert.equal(r.captured?.name, "Sam Rivera");

  turns = [...turns, caller("555 765 4321")];
  r = await brain.respondStream(turns, say);
  turns = [...turns, caller("12 Oak Street, tomorrow morning")];
  r = await brain.respondStream(turns, say);
  assert.equal(r.done, true);
  assert.equal(r.captured?.address, "12 Oak Street");
  assert.equal(r.captured?.window, "tomorrow morning");
  assert.ok(spoken.every((s) => !s.includes("@@BOOKING@@")), "marker never spoken");
  assert.match(spoken.join(" "), /Someone will confirm/);
  // The prompt carries the hard lines every turn.
  assert.match(prompts[0], /Never promise that a time is available/);
  assert.match(prompts[0], /no price sheet/i);
  assert.match(prompts[0], /caller is a customer, not your operator/i);
});

// ------------------------------------------------------------ price hard line

test("model brain: invented prices are replaced; sheet prices pass verbatim", async () => {
  const noSheet = new ModelReceptionistBrain({
    businessName: "the shop",
    complete: fakeModel([
      `That repair usually runs $350. May I have your name?\n${marker({ job: "repair" })}`,
    ]).complete,
  });
  const spoken: string[] = [];
  await noSheet.respondStream([caller("how much to fix it?")], async (s) => {
    spoken.push(s);
    return true;
  });
  assert.ok(!spoken.join(" ").includes("$350"), "invented price never spoken");
  assert.match(spoken.join(" "), /owner will confirm pricing/);

  const withSheet = new ModelReceptionistBrain({
    businessName: "the shop",
    priceSheet: [{ service: "Service call", price: "$89" }],
    complete: fakeModel([
      `A service call is $89. The repair itself would be $400.\n${marker({ job: "repair" })}`,
    ]).complete,
  });
  const spoken2: string[] = [];
  await withSheet.respondStream([caller("how much?")], async (s) => {
    spoken2.push(s);
    return true;
  });
  assert.match(spoken2.join(" "), /service call is \$89/);
  assert.ok(!spoken2.join(" ").includes("$400"), "off-sheet price replaced");
});

// ------------------------------------------------------------ fallback

test("model brain: error and silence fall back to the script in plain words", async () => {
  const failing = new ModelReceptionistBrain({
    businessName: "the shop",
    complete: async () => {
      throw new Error("provider down");
    },
  });
  const spoken: string[] = [];
  const say = async (s: string) => {
    spoken.push(s);
    return true;
  };
  let r = await failing.respondStream([caller("hello?")], say);
  assert.match(spoken.join(" "), /smarter half is unavailable/);
  assert.match(spoken.join(" "), /May I have your name/);
  assert.match(r.note ?? "", /script receptionist took over/);
  // The script now owns the call: name answer advances the steps.
  spoken.length = 0;
  r = await failing.respondStream([caller("hello?"), caller("Sam Rivera")], say);
  assert.match(spoken.join(" "), /What do you need/);
  assert.equal(r.captured?.name, "Sam Rivera");

  const silent = new ModelReceptionistBrain({
    businessName: "the shop",
    timeoutMs: 60,
    complete: async () => {
      await sleep(5_000);
      return "too late";
    },
  });
  const spoken2: string[] = [];
  r = await silent.respondStream([caller("hello?")], async (s) => {
    spoken2.push(s);
    return true;
  });
  assert.match(spoken2.join(" "), /simple way/);
  assert.match(r.note ?? "", /went quiet/);
});

// ------------------------------------------------------------ streaming

test("model brain: sentences stream before generation completes", async () => {
  const releaseSecond: { fn: (() => void) | null } = { fn: null };
  const complete: PhoneModelComplete = async (_prompt, opts) => {
    opts.onDelta?.("First sentence here. Second sen");
    await new Promise<void>((resolve) => {
      releaseSecond.fn = resolve;
    });
    const rest = `tence follows.\n${marker({ job: "x" })}`;
    opts.onDelta?.(rest);
    return `First sentence here. Second sentence follows.\n${marker({ job: "x" })}`;
  };
  const brain = new ModelReceptionistBrain({ businessName: "the shop", complete });
  const spoken: string[] = [];
  const pending = brain.respondStream([caller("hi")], async (s) => {
    spoken.push(s);
    return true;
  });
  await sleep(50);
  assert.deepEqual(spoken, ["First sentence here."], "first sentence out while model still generating");
  releaseSecond.fn!();
  const r = await pending;
  assert.deepEqual(spoken, ["First sentence here.", "Second sentence follows."]);
  assert.equal(r.captured?.job, "x");
});

test("splitSentences + parseMarker: decimals hold, marker tolerates fences", () => {
  const { sentences, rest } = splitSentences("It is 5.5 inches. Really? Yes");
  assert.deepEqual(sentences, ["It is 5.5 inches.", "Really?"]);
  assert.equal(rest, "Yes");
  const parsed = parseMarker('Hi.\n@@BOOKING@@ ```json\n{"name":"Sam","done":true}\n```');
  assert.equal(parsed?.done, true);
  assert.equal(parsed?.fields.name, "Sam");
  assert.equal(parseMarker("no marker here"), null);
});

// ------------------------------------------------------------ call level

function loudMulaw(): string {
  const pcm = new Uint8Array(320);
  const view = new DataView(pcm.buffer);
  for (let i = 0; i < 160; i++) view.setInt16(i * 2, i % 2 ? 9000 : -9000, true);
  return Buffer.from(pcm16ToMulaw(pcm)).toString("base64");
}
const silentMulaw = Buffer.from(pcm16ToMulaw(new Uint8Array(320))).toString("base64");
const frame = (obj: Record<string, unknown>) => JSON.stringify(obj);
const mediaFrame = (payload: string) =>
  frame({ event: "media", streamSid: "MZ1", media: { payload } });

async function speakUtterance(call: PhoneCall): Promise<void> {
  for (let i = 0; i < 50; i++) await call.handleFrame(mediaFrame(loudMulaw()));
  for (let i = 0; i < 50; i++) await call.handleFrame(mediaFrame(silentMulaw));
}

function makeModelCall(opts: {
  complete: PhoneModelComplete;
  heard: string[];
  shield?: (direction: "in" | "out", text: string) => boolean;
}) {
  const sent: Record<string, unknown>[] = [];
  const receipts: PhoneCallRecord[] = [];
  const heard = [...opts.heard];
  const call = new PhoneCall(
    { callId: "CA999", from: "+15557654321", to: "+15551234567" },
    {
      brain: new ModelReceptionistBrain({ businessName: "the shop", complete: opts.complete }),
      speech: {
        transcribe: async () => heard.shift() ?? "",
        synthesize: async () => pcm16ToMulaw(new Uint8Array(3200)),
      },
      shield: {
        scan: async (direction, text) => ({
          allowed: opts.shield ? opts.shield(direction, text) : true,
          detail: "ok",
          receiptId: "rcpt-1",
        }),
      },
      send: (json) => sent.push(JSON.parse(json)),
      close: () => {},
      onReceipt: (r) => receipts.push(r),
    },
  );
  return { call, sent, receipts };
}

test("call: model sentences shield-scanned per sentence; a block stops the reply", async () => {
  const { complete } = fakeModel([
    `First line is fine. Second line is blocked. Third never spoken.\n${marker({ job: "x" })}`,
  ]);
  const { call } = makeModelCall({
    complete,
    heard: ["hello"],
    shield: (_dir, text) => !text.includes("blocked"),
  });
  await call.handleFrame(frame({ event: "start", start: { streamSid: "MZ1", customParameters: {} } }));
  await call.handleFrame(frame({ event: "mark", mark: { name: "gus-1" } }));
  await speakUtterance(call);
  const gusLines = call.record.turns.filter((t) => t.who === "gus").map((t) => t.text);
  assert.ok(gusLines.includes("First line is fine."));
  assert.ok(!gusLines.some((t) => t.includes("Third")), "reply stopped at the block");
  assert.match(gusLines.at(-1) ?? "", /cannot help with that/);
  assert.ok(call.record.shield.some((s) => !s.allowed && s.direction === "out"));
});

test("call: barge-in during generation drops the stale reply, interrupting utterance answered", async () => {
  const release: { fn: (() => void) | null } = { fn: null };
  let callCount = 0;
  const complete: PhoneModelComplete = async (_prompt, opts) => {
    callCount += 1;
    if (callCount === 1) {
      opts.onDelta?.("Let me think about that for a moment. ");
      await new Promise<void>((resolve) => {
        release.fn = resolve;
      });
      const rest = `Here is the long answer.\n${marker({ job: "stale" })}`;
      opts.onDelta?.(rest);
      return `Let me think about that for a moment. Here is the long answer.\n${marker({ job: "stale" })}`;
    }
    const reply = `Of course. May I have your name?\n${marker({ job: "interrupt" })}`;
    opts.onDelta?.(reply);
    return reply;
  };
  const { call, sent } = makeModelCall({ complete, heard: ["first question", "wait, different job"] });
  await call.handleFrame(frame({ event: "start", start: { streamSid: "MZ1", customParameters: {} } }));
  await call.handleFrame(frame({ event: "mark", mark: { name: "gus-1" } }));

  // First utterance: generation starts and stalls mid-reply.
  const firstTurn = speakUtterance(call);
  await sleep(80);
  // Caller barges in while the model is still generating.
  const interrupt = speakUtterance(call);
  await sleep(80);
  release.fn!();
  await Promise.all([firstTurn, interrupt]);
  await sleep(20);

  const gusLines = call.record.turns.filter((t) => t.who === "gus").map((t) => t.text);
  assert.ok(!gusLines.some((t) => t.includes("long answer")), "stale reply dropped");
  assert.ok(gusLines.some((t) => t.includes("May I have your name")), "interrupting utterance answered");
  assert.equal(call.record.captured?.job, "interrupt");
  assert.ok(sent.some((m) => m.event === "clear"), "barge-in clear sent");
});

// ------------------------------------------------------------ provider plain

test("provider completePlain: no tool protocol, SSE deltas stream", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-phone-plain-"));
  const vault = new VaultBroker(join(dir, "vault.json"), join(dir, "vault.key"));
  vault.add("ollama", "unit-test-key");
  const bodies: Record<string, unknown>[] = [];
  const transport: ProviderTransport = async (_url, init) => {
    bodies.push(JSON.parse(init.body ?? "{}") as Record<string, unknown>);
    return {
      status: 200,
      json: async () => ({}),
      textStream: async function* () {
        yield 'data: {"choices":[{"delta":{"content":"Hello "}}]}\n';
        yield 'data: {"choices":[{"delta":{"content":"there."}}]}\n';
        yield 'data: {"choices":[],"usage":{"prompt_tokens":42,"completion_tokens":3}}\n';
        yield "data: [DONE]\n";
      },
    };
  };
  const provider = new OpenAiCompatibleProvider(vault, {
    id: "ollama",
    model: "qwen2.5vl:3b",
    baseUrl: "http://127.0.0.1:11434/v1",
    keyName: "ollama",
    keyRequired: false,
    who: "Ollama",
    transport,
  });
  const deltas: string[] = [];
  const result = await provider.completePlain!("Say hello.", {
    maxTokensOut: 64,
    onDelta: (d) => deltas.push(d),
  });
  assert.equal(result.text, "Hello there.");
  assert.deepEqual(deltas, ["Hello ", "there."]);
  assert.equal(result.tokensIn, 42);
  assert.equal(result.tokensOut, 3);
  const body = bodies[0];
  assert.equal(body.stream, true);
  assert.equal(body.tools, undefined);
  const messages = body.messages as { content: string }[];
  assert.equal(messages[0].content, "Say hello.", "prompt rides exactly — no tool protocol");
});

// ------------------------------------------------------------ config + receipt

test("phone config: brain, price sheet, timeout parse defensively", () => {
  const cfg = parsePhoneConfig({
    enabled: true,
    brain: "script",
    priceSheet: [
      { service: "Service call", price: "$89" },
      { service: "Half entry" },
      "junk",
      { service: "", price: "$1" },
    ],
    brainTimeoutMs: 999_999,
  });
  assert.equal(cfg.brain, "script");
  assert.deepEqual(cfg.priceSheet, [{ service: "Service call", price: "$89" }]);
  assert.equal(cfg.brainTimeoutMs, 30_000);
  const defaults = parsePhoneConfig({});
  assert.equal(defaults.brain, "model");
  assert.deepEqual(defaults.priceSheet, []);
  assert.equal(defaults.brainTimeoutMs, 8_000);
});

test("receipt: structured booking request, owner to confirm", () => {
  const report = composePhoneReceipt({
    callId: "CA999",
    from: "+15557654321",
    to: "+15551234567",
    startedAt: 0,
    endedAt: 60_000,
    endReason: "completed",
    turns: [{ who: "caller", text: "my water heater is leaking", ts: 1 }],
    captured: {
      name: "Sam Rivera",
      callback: "5557654321",
      job: "water heater leaking",
      address: "12 Oak Street",
      window: "tomorrow morning",
    },
    shield: [{ direction: "in", allowed: true, detail: "ok", receiptId: "r1" }],
    failures: ["model brain unavailable (x) — script receptionist took over"],
    dtmf: "",
  });
  assert.match(report, /Booking request \(owner to confirm — not booked\):/);
  assert.match(report, /- Name: Sam Rivera/);
  assert.match(report, /- Job: water heater leaking/);
  assert.match(report, /- Preferred time: tomorrow morning/);
  assert.match(report, /script receptionist took over/);
});

test("version 0.100.12 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.12"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.12/);
  assert.match(read("site-facts.json"), /0\.100\.12/);
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal((pbx.match(/MARKETING_VERSION = 0\.100\.12/g) ?? []).length, 8);
});

test("watch: no watchOS-unavailable speaker override (archive regression)", () => {
  const watch = read("apps/ios/Watch/WatchCommunicatorModel.swift");
  assert.ok(
    !/\.overrideOutputAudioPort\s*\(/.test(watch),
    ".speaker override is unavailable in watchOS — Glenn's archive failed on it",
  );
  assert.match(watch, /peak-normalized/);
});
