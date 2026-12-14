/**
 * One phone call (v0.90.0) — the Media Streams session.
 *
 * Twilio opens a WebSocket and speaks JSON: connected, start
 * (with the call identity the webhook planted as parameters),
 * media (base64 μ-law frames, ~50/second), dtmf, mark (echo of
 * a mark we sent — playback reached that point), stop. This
 * class is that conversation's state machine, transport-agnostic
 * so tests drive it with scripted frames and no socket:
 *
 *   media in → μ-law→PCM16 → the voice package's utterance
 *   segmenter (energy VAD, trailing-silence close) → WAV →
 *   speech.transcribe → Shield scan (in) → brain.respond →
 *   Shield scan (out) → speech.synthesize → μ-law frames out,
 *   with a mark so barge-in knows what is still playing.
 *
 * Barge-in: caller speech energy while GUS is speaking sends
 * Twilio a `clear` (drops queued audio) and cancels the pending
 * reply generation — the same posture as the in-app call.
 *
 * Every turn, block, and failure lands in the call record; at
 * stop (or socket close, or the brain saying done) the record
 * becomes the end-of-call receipt via onReceipt, exactly once.
 * A failure mid-call is spoken plainly ("I am having trouble
 * hearing you") and recorded — never silent, never faked.
 */
import { UtteranceSegmenter, wrapPcm16AsWav } from "@gus/voice";
import {
  PHONE_SAMPLE_RATE,
  mulawFrames,
  mulawToPcm16,
  resamplePcm16,
} from "./audio.js";
import type { PhoneBrain, PhoneShield, PhoneTurn } from "./receptionist.js";

/** The ears/mouth seam. The control plane backs it with the
 *  operator's configured speech endpoints (voice.json); the
 *  bridge itself owns no speech service. synthesize returns
 *  μ-law 8 kHz bytes ready for the wire. */
export interface PhoneSpeech {
  transcribe(wav: Uint8Array): Promise<string>;
  synthesize(text: string): Promise<Uint8Array>;
}

export interface PhoneCallRecord {
  callId: string;
  from: string;
  to: string;
  startedAt: number;
  endedAt?: number;
  endReason?: string;
  turns: PhoneTurn[];
  captured?: Record<string, string>;
  shield: { direction: "in" | "out"; allowed: boolean; detail: string; receiptId?: string }[];
  failures: string[];
  dtmf: string;
}

export interface PhoneCallDeps {
  brain: PhoneBrain;
  speech: PhoneSpeech;
  shield: PhoneShield;
  /** Send one JSON text frame to Twilio. */
  send: (json: string) => void;
  /** Close the socket (after the brain's goodbye has played). */
  close: () => void;
  /** The end-of-call receipt, exactly once. */
  onReceipt: (record: PhoneCallRecord) => void;
  now?: () => number;
}

const BLOCKED_LINE = "Sorry, I cannot help with that. Please leave a message and someone will follow up.";
const TROUBLE_LINE = "Sorry, I am having trouble on this line. Please call back, or leave a message after I finish speaking.";

export class PhoneCall {
  readonly record: PhoneCallRecord;
  private segmenter = new UtteranceSegmenter({ sampleRate: PHONE_SAMPLE_RATE });
  private streamSid = "";
  private speaking = false;
  private generation = 0;
  private busy = false;
  private queuedUtterance: Uint8Array | null = null;
  private finished = false;
  private markSeq = 0;
  private now: () => number;

  constructor(
    identity: { callId: string; from: string; to: string },
    private deps: PhoneCallDeps,
  ) {
    this.now = deps.now ?? Date.now;
    this.record = {
      callId: identity.callId,
      from: identity.from,
      to: identity.to,
      startedAt: this.now(),
      turns: [],
      shield: [],
      failures: [],
      dtmf: "",
    };
  }

  /** Feed one raw JSON text frame from Twilio. Malformed frames
   *  are recorded and ignored — a garbled frame must not kill a
   *  call that is otherwise working. */
  async handleFrame(text: string): Promise<void> {
    let msg: Record<string, unknown>;
    try {
      msg = JSON.parse(text) as Record<string, unknown>;
    } catch {
      this.record.failures.push("unparseable media-stream frame ignored");
      return;
    }
    switch (msg.event) {
      case "connected":
        return;
      case "start": {
        const start = (msg.start ?? {}) as Record<string, unknown>;
        this.streamSid = typeof start.streamSid === "string" ? start.streamSid : "";
        await this.speak(this.deps.brain.greeting());
        return;
      }
      case "media": {
        const media = (msg.media ?? {}) as Record<string, unknown>;
        if (typeof media.payload !== "string") return;
        await this.onAudio(Buffer.from(media.payload, "base64"));
        return;
      }
      case "dtmf": {
        const dtmf = (msg.dtmf ?? {}) as Record<string, unknown>;
        if (typeof dtmf.digit === "string") this.record.dtmf += dtmf.digit;
        return;
      }
      case "mark":
        // Playback reached our mark: GUS is no longer speaking.
        this.speaking = false;
        if (this.pendingHangup) this.finish("completed");
        return;
      case "stop":
        this.finish("caller-hung-up");
        return;
      default:
        return;
    }
  }

  private pendingHangup = false;

  /** The socket died (tunnel drop, Twilio close). The receipt
   *  still writes — a dropped call is a fact, not a gap. */
  socketClosed(): void {
    this.finish("socket-closed");
  }

  private async onAudio(mulaw: Uint8Array): Promise<void> {
    if (this.finished) return;
    const pcm = mulawToPcm16(mulaw);
    const push = this.segmenter.push(pcm, this.now());
    if (push.speech && (this.speaking || this.busy)) {
      // Barge-in: drop queued playback, cancel the reply in
      // flight — speaking or still generating. The caller's
      // words are already segmenting and will be answered.
      this.generation += 1;
      this.speaking = false;
      this.sendJson({ event: "clear", streamSid: this.streamSid });
      this.pendingHangup = false;
    }
    if (!push.utterance) return;
    if (this.busy) {
      // The interrupting utterance queues (latest wins) instead
      // of being dropped on the floor.
      this.queuedUtterance = push.utterance;
      return;
    }
    this.busy = true;
    try {
      let utterance: Uint8Array | null = push.utterance;
      while (utterance && !this.finished) {
        await this.onUtterance(utterance);
        utterance = this.queuedUtterance;
        this.queuedUtterance = null;
      }
    } finally {
      this.busy = false;
    }
  }

  private async onUtterance(pcm8k: Uint8Array): Promise<void> {
    const generation = this.generation;
    let heard: string;
    try {
      const wav = wrapPcm16AsWav(resamplePcm16(pcm8k, PHONE_SAMPLE_RATE, 16_000), 16_000);
      heard = (await this.deps.speech.transcribe(wav)).trim();
    } catch (e) {
      this.record.failures.push(`transcription failed: ${errText(e)}`);
      await this.speak(TROUBLE_LINE);
      return;
    }
    if (!heard || generation !== this.generation) return;

    const inScan = await this.scan("in", heard);
    if (!inScan) {
      await this.speak(BLOCKED_LINE);
      return;
    }
    this.record.turns.push({ who: "caller", text: heard, ts: this.now() });

    let result;
    try {
      if (this.deps.brain.respondStream) {
        // Sentence streaming (v0.92.17): each completed sentence
        // is Shield-scanned and spoken before the next exists.
        // A blocked sentence stops the reply — the neutral line
        // replaces the rest, exactly as a whole-reply block did.
        let blocked = false;
        result = await this.deps.brain.respondStream(
          [...this.record.turns],
          async (sentence) => {
            if (blocked || generation !== this.generation || this.finished) return false;
            const outScan = await this.scan("out", sentence);
            if (generation !== this.generation || this.finished) return false;
            if (!outScan) {
              blocked = true;
              await this.speak(BLOCKED_LINE);
              return false;
            }
            await this.speak(sentence);
            return generation === this.generation && !this.finished;
          },
        );
      } else {
        result = await this.deps.brain.respond([...this.record.turns]);
        if (result.say) {
          const outScan = await this.scan("out", result.say);
          await this.speak(outScan ? result.say : BLOCKED_LINE);
        }
      }
    } catch (e) {
      this.record.failures.push(`brain failed: ${errText(e)}`);
      await this.speak(TROUBLE_LINE);
      return;
    }
    if (result.captured) this.record.captured = result.captured;
    if (result.note) this.record.failures.push(result.note);
    if (result.done) {
      // Hang up once the goodbye has actually played (the mark
      // echo), not while it is still queued at Twilio.
      if (this.speaking) this.pendingHangup = true;
      else this.finish("completed");
    }
  }

  private async scan(direction: "in" | "out", text: string): Promise<boolean> {
    try {
      const verdict = await this.deps.shield.scan(direction, text, this.record.callId);
      this.record.shield.push({ direction, ...verdict });
      return verdict.allowed;
    } catch (e) {
      // A scanner that cannot answer does not get to wave words
      // through: fail closed, record why.
      this.record.shield.push({
        direction,
        allowed: false,
        detail: `shield scan failed: ${errText(e)}`,
      });
      return false;
    }
  }

  private async speak(text: string): Promise<void> {
    const generation = this.generation;
    let mulaw: Uint8Array;
    try {
      mulaw = await this.deps.speech.synthesize(text);
    } catch (e) {
      this.record.failures.push(`speech synthesis failed: ${errText(e)}`);
      this.record.turns.push({ who: "gus", text: `(not spoken: ${text})`, ts: this.now() });
      return;
    }
    if (generation !== this.generation || this.finished) return;
    this.record.turns.push({ who: "gus", text, ts: this.now() });
    this.speaking = true;
    for (const frame of mulawFrames(mulaw)) {
      this.sendJson({
        event: "media",
        streamSid: this.streamSid,
        media: { payload: Buffer.from(frame).toString("base64") },
      });
    }
    this.sendJson({
      event: "mark",
      streamSid: this.streamSid,
      mark: { name: `gus-${++this.markSeq}` },
    });
  }

  private sendJson(obj: Record<string, unknown>): void {
    this.deps.send(JSON.stringify(obj));
  }

  private finish(reason: string): void {
    if (this.finished) return;
    this.finished = true;
    this.record.endedAt = this.now();
    this.record.endReason = reason;
    this.deps.onReceipt(this.record);
    this.deps.close();
  }
}

function errText(e: unknown): string {
  return e instanceof Error ? e.message : String(e);
}

/** The receipt as the operator reads it — the Dog Companion
 *  report's phone sibling: who called, what was captured, the
 *  transcript, the Shield's word on each crossing, and every
 *  failure stated plainly. Composed from the record only. */
export function composePhoneReceipt(record: PhoneCallRecord): string {
  const when = new Date(record.startedAt).toLocaleString();
  const seconds =
    record.endedAt !== undefined
      ? Math.max(0, Math.round((record.endedAt - record.startedAt) / 1000))
      : 0;
  const lines: string[] = [
    `📞 Phone call from ${record.from || "unknown number"} — ${when}, ${seconds}s, ended: ${record.endReason ?? "unknown"}.`,
  ];
  const captured = record.captured ?? {};
  const fields = Object.entries(captured).filter(([, v]) => v);
  if (fields.length) {
    // v0.92.17: the structured booking request, named as what
    // it is — a request the owner confirms, never a booking
    // the receptionist promised. (No calendar write exists in
    // the core; this receipt is the handoff.)
    const labels: Record<string, string> = {
      name: "Name",
      callback: "Callback",
      job: "Job",
      need: "Job",
      address: "Address",
      window: "Preferred time",
      when: "Preferred time",
      message: "Message",
    };
    lines.push("Booking request (owner to confirm — not booked):");
    for (const [k, v] of fields) lines.push(`- ${labels[k] ?? k}: ${v}`);
  } else {
    lines.push("Nothing was captured (no booking, no message).");
  }
  if (record.turns.length) {
    lines.push("Transcript:");
    for (const t of record.turns) {
      lines.push(`- ${t.who === "caller" ? "Caller" : "GUS"}: ${t.text}`);
    }
  }
  const blocked = record.shield.filter((s) => !s.allowed);
  const scanned = record.shield.filter((s) => s.allowed).length;
  lines.push(
    `Shield: ${scanned} crossing(s) allowed` +
      (blocked.length
        ? `, ${blocked.length} BLOCKED (${blocked.map((b) => `${b.direction}: ${b.detail}`).join("; ")})`
        : "") +
      ".",
  );
  if (record.dtmf) lines.push(`Keypad digits pressed: ${record.dtmf}`);
  for (const f of record.failures) lines.push(`⚠️ ${f}`);
  return lines.join("\n");
}
