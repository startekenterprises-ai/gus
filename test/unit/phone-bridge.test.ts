/**
 * v0.90.0: the Twilio phone bridge — GUS answers a real number
 * as an after-hours receptionist, Twilio as line only.
 *
 * What is pinned here:
 *  - The locks: Twilio signature validation (valid / invalid /
 *    missing / wrong URL), the caller allowlist, fail-closed
 *    config, and the media socket refusing a call the signed
 *    webhook never accepted.
 *  - The wire: TwiML shape, μ-law codec round-trip, resampling,
 *    WAV parsing, Media Streams event handling (start greeting,
 *    media → utterance → reply, dtmf, mark, stop, barge-in
 *    clear).
 *  - The receptionist script and the end-of-call receipt,
 *    composed from the record only.
 *  - The bundle wiring: the new package is in build-dmg.sh's
 *    payload copy AND symlink lists (the v0.9.0 lesson).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHmac, randomBytes } from "node:crypto";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { connect, type Socket } from "node:net";
import {
  PhoneBridgeServer,
  PhoneCall,
  ReceptionistBrain,
  callerAllowed,
  composePhoneReceipt,
  connectStreamTwiml,
  mulawToPcm16,
  normalizeNumber,
  parsePhoneConfig,
  parseWavPcm16,
  pcm16ToMulaw,
  phoneConfigProblem,
  refuseTwiml,
  resamplePcm16,
  twilioSignature,
  validTwilioSignature,
  type PhoneCallRecord,
  type PhoneConfig,
} from "@gus/phone";
import { wrapPcm16AsWav } from "@gus/voice";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

// ------------------------------------------------------------ config

test("phone config: defensive parse, fail toward off and refusing", () => {
  const cfg = parsePhoneConfig({
    enabled: true,
    accountSid: "ACtest",
    fromNumber: "+1 (555) 123-4567",
    publicBaseUrl: "https://voice.example.com/",
    allowlist: ["+15557654321", "garbage", "+1 555-765-4321"],
    businessName: "the shop",
  });
  assert.equal(cfg.enabled, true);
  assert.equal(cfg.fromNumber, "+15551234567");
  assert.equal(cfg.publicBaseUrl, "https://voice.example.com");
  assert.deepEqual(cfg.allowlist, ["+15557654321"]);
  assert.equal(cfg.port, 8733);

  const off = parsePhoneConfig({ enabled: "yes" });
  assert.equal(off.enabled, false);
  assert.match(phoneConfigProblem(off, {})!, /switched off/);
  assert.match(phoneConfigProblem(cfg, {})!, /auth token is not set/);
  assert.equal(phoneConfigProblem(cfg, { GUS_TWILIO_AUTH_TOKEN: "secret" }), null);
  const nobody = { ...cfg, allowlist: [] };
  assert.match(
    phoneConfigProblem(nobody, { GUS_TWILIO_AUTH_TOKEN: "secret" })!,
    /allowlist is empty/,
  );
  assert.equal(normalizeNumber("5551234567"), "");
});

// ------------------------------------------------------------ signature

test("twilio signature: the documented HMAC-SHA1 algorithm, constant-time checked", () => {
  const token = "test-auth-token";
  const url = "https://voice.example.com/twilio/voice";
  const params = { CallSid: "CA123", From: "+15557654321", To: "+15551234567" };
  // Independently computed per Twilio's spec: URL + sorted name/value pairs.
  const expected = createHmac("sha1", token)
    .update(url + "CallSidCA123" + "From+15557654321" + "To+15551234567", "utf8")
    .digest("base64");
  assert.equal(twilioSignature(token, url, params), expected);
  assert.equal(validTwilioSignature(token, url, params, expected), true);
  assert.equal(validTwilioSignature(token, url, params, "bogus"), false);
  assert.equal(validTwilioSignature(token, url, params, undefined), false);
  assert.equal(validTwilioSignature("", url, params, expected), false);
  // A signature minted for a different URL (tunnel hostname drift) fails.
  assert.equal(
    validTwilioSignature(token, "https://other.example.com/twilio/voice", params, expected),
    false,
  );
  // Tampered params fail.
  assert.equal(
    validTwilioSignature(token, url, { ...params, From: "+15550000000" }, expected),
    false,
  );
});

test("allowlist: normalized E.164 match, malformed matches nothing", () => {
  assert.equal(callerAllowed(["+15557654321"], "+15557654321"), true);
  assert.equal(callerAllowed(["+15557654321"], "+1 (555) 765-4321"), true);
  assert.equal(callerAllowed(["+15557654321"], "+15550000000"), false);
  assert.equal(callerAllowed(["+15557654321"], ""), false);
  assert.equal(callerAllowed([], "+15557654321"), false);
});

// ------------------------------------------------------------ TwiML

test("TwiML: connect-stream shape with escaped parameters; refusal is uniform", () => {
  const twiml = connectStreamTwiml("wss://voice.example.com/twilio/stream", {
    callId: "CA123",
    from: "+15557654321",
  });
  assert.match(twiml, /<Response><Connect><Stream url="wss:\/\/voice\.example\.com\/twilio\/stream">/);
  assert.match(twiml, /<Parameter name="callId" value="CA123"\/>/);
  assert.match(connectStreamTwiml("wss://x/?a=1&b=2", {}), /a=1&amp;b=2/);
  assert.match(refuseTwiml(), /<Say>.*<\/Say><Hangup\/>/);
});

// ------------------------------------------------------------ audio

test("mulaw codec: round-trip stays within companding error; silence is silence", () => {
  const pcm = new Uint8Array(1600);
  const view = new DataView(pcm.buffer);
  for (let i = 0; i < 800; i++) {
    view.setInt16(i * 2, Math.round(12000 * Math.sin((i / 800) * Math.PI * 8)), true);
  }
  const back = mulawToPcm16(pcm16ToMulaw(pcm));
  const backView = new DataView(back.buffer);
  let maxErr = 0;
  for (let i = 0; i < 800; i++) {
    maxErr = Math.max(maxErr, Math.abs(backView.getInt16(i * 2, true) - view.getInt16(i * 2, true)));
  }
  assert.ok(maxErr < 400, `round-trip error ${maxErr} too large`);
  const silence = mulawToPcm16(pcm16ToMulaw(new Uint8Array(320)));
  assert.ok(silence.every((b) => b === 0));
});

test("resample + WAV parse: rates convert, containers parse, junk refuses", () => {
  const pcm8 = new Uint8Array(1600); // 800 samples @ 8k = 100ms
  assert.equal(resamplePcm16(pcm8, 8000, 16000).length, 3200);
  assert.equal(resamplePcm16(pcm8, 8000, 8000), pcm8);
  const wav = wrapPcm16AsWav(pcm8, 8000);
  const parsed = parseWavPcm16(wav);
  assert.equal(parsed?.sampleRate, 8000);
  assert.equal(parsed?.pcm.length, 1600);
  assert.equal(parseWavPcm16(new Uint8Array([1, 2, 3])), null);
});

// ------------------------------------------------------------ receptionist

test("receptionist: greeting, booking flow, read-back, message fallback", async () => {
  const brain = new ReceptionistBrain("the shop");
  assert.match(brain.greeting(), /Thanks for calling the shop/);
  assert.match(brain.greeting(), /your name/);
  const turns = (texts: string[]) =>
    texts.map((text, i) => ({ who: "caller" as const, text, ts: i }));
  let r = await brain.respond(turns(["Sam Rivera"]));
  assert.match(r.say, /What do you need/);
  r = await brain.respond(turns(["Sam Rivera", "the water heater is leaking"]));
  assert.match(r.say, /day and time/);
  r = await brain.respond(turns(["x", "y", "tomorrow morning"]));
  assert.match(r.say, /best number/);
  r = await brain.respond(turns(["x", "y", "z", "555 765 4321"]));
  assert.equal(r.done, true);
  assert.match(r.say, /Thank you, Sam/);
  assert.match(r.say, /5 5 5 7 6 5 4 3 2 1/);
  assert.equal(r.captured?.name, "Sam Rivera");

  const unsure = new ReceptionistBrain("the shop");
  const m = await unsure.respond(turns(["I don't know"]));
  assert.match(m.say, /leave a short message/);
  const done = await unsure.respond(turns(["I don't know", "call me about the invoice"]));
  assert.equal(done.done, true);
  assert.equal(done.captured?.message, "call me about the invoice");
});

// ------------------------------------------------------------ call session

function loudMulaw(): string {
  const pcm = new Uint8Array(320);
  const view = new DataView(pcm.buffer);
  for (let i = 0; i < 160; i++) view.setInt16(i * 2, i % 2 ? 9000 : -9000, true);
  return Buffer.from(pcm16ToMulaw(pcm)).toString("base64");
}
const silentMulaw = Buffer.from(pcm16ToMulaw(new Uint8Array(320))).toString("base64");

function makeCall(overrides?: {
  shieldAllow?: boolean;
  heard?: string[];
}) {
  const sent: Record<string, unknown>[] = [];
  const receipts: PhoneCallRecord[] = [];
  const heard = [...(overrides?.heard ?? ["Sam Rivera"])];
  const call = new PhoneCall(
    { callId: "CA123", from: "+15557654321", to: "+15551234567" },
    {
      brain: new ReceptionistBrain("the shop"),
      speech: {
        transcribe: async () => heard.shift() ?? "",
        synthesize: async () => pcm16ToMulaw(new Uint8Array(3200)),
      },
      shield: {
        scan: async () => ({
          allowed: overrides?.shieldAllow ?? true,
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

const frame = (obj: Record<string, unknown>) => JSON.stringify(obj);
const mediaFrame = (payload: string) =>
  frame({ event: "media", streamSid: "MZ1", media: { payload } });

test("call session: start greets, utterance answers, stop receipts exactly once", async () => {
  const { call, sent, receipts } = makeCall();
  await call.handleFrame(frame({ event: "connected" }));
  await call.handleFrame(
    frame({ event: "start", start: { streamSid: "MZ1", customParameters: { callId: "CA123" } } }),
  );
  assert.ok(sent.some((m) => m.event === "media"), "greeting audio sent");
  assert.ok(sent.some((m) => m.event === "mark"), "greeting mark sent");
  await call.handleFrame(frame({ event: "mark", mark: { name: "gus-1" } }));

  // ~1s of speech, then trailing silence closes the utterance.
  for (let i = 0; i < 50; i++) await call.handleFrame(mediaFrame(loudMulaw()));
  for (let i = 0; i < 50; i++) await call.handleFrame(mediaFrame(silentMulaw));
  assert.equal(call.record.turns[1]?.text, "Sam Rivera");
  assert.match(call.record.turns[2]?.text ?? "", /What do you need/);
  assert.equal(call.record.shield.length, 2); // in + out

  await call.handleFrame(frame({ event: "dtmf", dtmf: { digit: "5" } }));
  await call.handleFrame(frame({ event: "stop" }));
  call.socketClosed(); // second ending must not re-receipt
  assert.equal(receipts.length, 1);
  assert.equal(receipts[0].endReason, "caller-hung-up");
  assert.equal(receipts[0].dtmf, "5");
});

test("call session: barge-in clears queued playback; shield block never reaches the brain", async () => {
  const { call, sent } = makeCall();
  await call.handleFrame(
    frame({ event: "start", start: { streamSid: "MZ1", customParameters: {} } }),
  );
  // Greeting is "playing" (no mark echo yet); caller talks over it.
  await call.handleFrame(mediaFrame(loudMulaw()));
  assert.ok(sent.some((m) => m.event === "clear"), "barge-in clear sent");

  const blocked = makeCall({ shieldAllow: false });
  await blocked.call.handleFrame(
    frame({ event: "start", start: { streamSid: "MZ1", customParameters: {} } }),
  );
  await blocked.call.handleFrame(frame({ event: "mark", mark: { name: "gus-1" } }));
  for (let i = 0; i < 50; i++) await blocked.call.handleFrame(mediaFrame(loudMulaw()));
  for (let i = 0; i < 50; i++) await blocked.call.handleFrame(mediaFrame(silentMulaw));
  assert.equal(
    blocked.call.record.turns.some((t) => t.who === "caller"),
    false,
    "blocked words never become a caller turn",
  );
  assert.match(blocked.call.record.turns.at(-1)?.text ?? "", /cannot help with that/);
});

test("receipt: composed from the record only, failures and blocks stated", () => {
  const report = composePhoneReceipt({
    callId: "CA123",
    from: "+15557654321",
    to: "+15551234567",
    startedAt: 0,
    endedAt: 65_000,
    endReason: "completed",
    turns: [
      { who: "gus", text: "Thanks for calling the shop.", ts: 0 },
      { who: "caller", text: "Sam Rivera", ts: 1 },
    ],
    captured: { name: "Sam Rivera", need: "leaking water heater" },
    shield: [
      { direction: "in", allowed: true, detail: "ok", receiptId: "r1" },
      { direction: "out", allowed: false, detail: "blocked pattern" },
    ],
    failures: ["transcription failed: endpoint down"],
    dtmf: "",
  });
  assert.match(report, /Phone call from \+15557654321/);
  assert.match(report, /65s/);
  assert.match(report, /- Name: Sam Rivera/);
  assert.match(report, /1 BLOCKED \(out: blocked pattern\)/);
  assert.match(report, /transcription failed/);
});

// ------------------------------------------------------------ server integration

const TEST_CONFIG: PhoneConfig = {
  enabled: true,
  accountSid: "ACtest",
  authTokenEnv: "GUS_TWILIO_AUTH_TOKEN",
  fromNumber: "+15551234567",
  publicBaseUrl: "https://voice.example.com",
  allowlist: ["+15557654321"],
  businessName: "the shop",
  port: 0,
  brain: "script",
  priceSheet: [],
  brainTimeoutMs: 8_000,
};

async function postWebhook(
  port: number,
  params: Record<string, string>,
  signature?: string,
): Promise<string> {
  const res = await fetch(`http://127.0.0.1:${port}/twilio/voice`, {
    method: "POST",
    headers: {
      "content-type": "application/x-www-form-urlencoded",
      ...(signature ? { "x-twilio-signature": signature } : {}),
    },
    body: new URLSearchParams(params).toString(),
  });
  return res.text();
}

/** A raw RFC 6455 client just good enough to prove the socket
 *  door: handshake, one masked text frame, read what comes back. */
function wsClient(port: number): Promise<{
  sendText: (t: string) => void;
  received: () => string;
  close: () => void;
}> {
  return new Promise((resolve, reject) => {
    const socket: Socket = connect(port, "127.0.0.1", () => {
      const key = randomBytes(16).toString("base64");
      socket.write(
        "GET /twilio/stream HTTP/1.1\r\nHost: 127.0.0.1\r\nUpgrade: websocket\r\n" +
          `Connection: Upgrade\r\nSec-WebSocket-Key: ${key}\r\nSec-WebSocket-Version: 13\r\n\r\n`,
      );
    });
    let buf = Buffer.alloc(0);
    let handshook = false;
    socket.on("data", (chunk: Buffer) => {
      buf = Buffer.concat([buf, chunk]);
      if (!handshook && buf.includes("\r\n\r\n")) {
        handshook = true;
        buf = buf.subarray(buf.indexOf("\r\n\r\n") + 4);
        resolve({
          sendText: (t: string) => {
            const payload = Buffer.from(t, "utf8");
            const mask = randomBytes(4);
            const masked = Buffer.from(payload.map((b, i) => b ^ mask[i % 4]));
            const header =
              payload.length < 126
                ? Buffer.from([0x81, 0x80 | payload.length])
                : Buffer.from([0x81, 0xfe, payload.length >> 8, payload.length & 0xff]);
            socket.write(Buffer.concat([header, mask, masked]));
          },
          received: () => buf.toString("utf8"),
          close: () => socket.destroy(),
        });
      }
    });
    socket.on("error", reject);
  });
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

test("server: signed+allowlisted webhook connects; unsigned/unlisted refuse; socket needs the webhook", async () => {
  const stateDir = mkdtempSync(join(tmpdir(), "gus-phone-test-"));
  const reports: string[] = [];
  const server = new PhoneBridgeServer({
    stateDir,
    config: { ...TEST_CONFIG },
    env: { GUS_TWILIO_AUTH_TOKEN: "test-auth-token" },
    speech: {
      transcribe: async () => "Sam Rivera",
      synthesize: async () => pcm16ToMulaw(new Uint8Array(3200)),
    },
    shield: { scan: async () => ({ allowed: true, detail: "ok" }) },
    onReceipt: (report) => reports.push(report),
  });
  await server.start();
  try {
    const port = server.port!;
    assert.ok(port > 0);
    const params = {
      AccountSid: "ACtest",
      CallSid: "CA999",
      From: "+15557654321",
      To: "+15551234567",
    };
    const sig = twilioSignature(
      "test-auth-token",
      "https://voice.example.com/twilio/voice",
      params,
    );
    // Unsigned → refusal TwiML, no stream.
    assert.match(await postWebhook(port, params), /not available/);
    // Signed but not allowlisted → refusal.
    const stranger = { ...params, CallSid: "CA888", From: "+15550000000" };
    const strangerSig = twilioSignature(
      "test-auth-token",
      "https://voice.example.com/twilio/voice",
      stranger,
    );
    assert.match(await postWebhook(port, stranger, strangerSig), /not available/);
    // Signed + allowlisted → Connect/Stream with the call identity.
    const ok = await postWebhook(port, params, sig);
    assert.match(ok, /<Connect><Stream url="wss:\/\/voice\.example\.com\/twilio\/stream">/);
    assert.match(ok, /name="callId" value="CA999"/);

    // Socket without a webhook-accepted call: closed, no greeting.
    const rogue = await wsClient(port);
    rogue.sendText(
      frame({ event: "start", start: { streamSid: "MZx", customParameters: { callId: "CAnope" } } }),
    );
    await sleep(150);
    assert.equal(rogue.received().includes("media"), false);
    rogue.close();

    // Socket for the accepted call: greeting media flows, stop receipts.
    const ws = await wsClient(port);
    ws.sendText(frame({ event: "connected" }));
    ws.sendText(
      frame({
        event: "start",
        start: {
          streamSid: "MZ1",
          customParameters: { callId: "CA999", from: "+15557654321", to: "+15551234567" },
        },
      }),
    );
    await sleep(200);
    assert.match(ws.received(), /"event":"media"/);
    ws.sendText(frame({ event: "stop" }));
    await sleep(150);
    ws.close();
    assert.equal(reports.length, 1);
    assert.match(reports[0], /Phone call from \+15557654321/);

    const log = readFileSync(join(stateDir, "phone-calls.jsonl"), "utf8");
    assert.match(log, /"kind":"refused".*bad or missing Twilio signature/);
    assert.match(log, /"kind":"refused".*caller not on the allowlist/);
    assert.match(log, /"kind":"call"/);
  } finally {
    await server.stop();
  }
});

// ------------------------------------------------------------ bundle wiring

test("bundle: phone package rides build-dmg payload copy AND symlink lists", () => {
  const dmg = read("hosts/mac-app/build-dmg.sh");
  assert.match(dmg, /cp -R "\$REPO_DIR\/packages\/channels\/phone\/dist"/);
  assert.match(dmg, /ln -s "\.\.\/\.\.\/packages\/channels\/phone" "\$PAYLOAD\/node_modules\/@gus\/phone"/);
  const rootPkg = JSON.parse(read("package.json")) as {
    workspaces: string[];
    scripts: { build: string };
  };
  assert.ok(rootPkg.workspaces.includes("packages/channels/phone"));
  assert.match(rootPkg.scripts.build, /packages\/channels\/phone/);
});
