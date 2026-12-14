/**
 * The phone brain seam + the shipped receptionist (v0.90.0).
 *
 * A phone caller is NOT the operator. Their words must never
 * enter the operator's channel pipeline — no /stop, no
 * approvals, no tools, no memory pack. So the bridge talks to a
 * narrow seam instead:
 *
 *   PhoneBrain.respond(turns) -> the next spoken line
 *
 * The control plane may later back this seam with a model call
 * (Shield-scanned both ways by the bridge around it), but what
 * ships in v0.90.0 is a deterministic receptionist script: greet,
 * ask who is calling, what they need, when suits, and a callback
 * number — then read the booking back and close. When a caller
 * says something the script cannot place, it takes a message
 * instead of guessing. That is the honest first rung of the
 * after-hours receptionist: it proves the line, the ears, the
 * voice, and the receipt end to end, and it can never promise a
 * price, a time slot, or an action it does not have.
 *
 * The script is a pure function of the turns so far, which makes
 * every path unit-testable without a phone.
 */

export interface PhoneTurn {
  /** "caller" = transcribed caller speech; "gus" = a line GUS
   *  spoke (or tried to speak — the receipt says which). */
  who: "caller" | "gus";
  text: string;
  ts: number;
}

export interface PhoneBrainResult {
  /** The next line to speak. Empty = say nothing this turn.
   *  A streaming brain (respondStream) speaks through the
   *  sentence callback instead and returns say empty. */
  say: string;
  /** True when the conversation is complete and GUS may hang up
   *  after speaking `say`. */
  done: boolean;
  /** What was captured, for the receipt — booking fields or a
   *  taken message. Absent until something is captured. */
  captured?: Record<string, string>;
  /** v0.92.17: a plain-words note for the receipt's failure
   *  list — e.g. the model brain handing over to the script.
   *  Never spoken; the spoken line says its own version. */
  note?: string;
  /** v0.92.17: the caller barged in mid-reply and the rest of
   *  the reply was dropped. The call continues; the queued
   *  caller utterance is answered next. */
  interrupted?: boolean;
}

export interface PhoneBrain {
  /** The opening line, spoken when the media stream starts. */
  greeting(): string;
  /** Answer one caller turn given the conversation so far
   *  (the new caller turn is the last entry). */
  respond(turns: PhoneTurn[]): Promise<PhoneBrainResult>;
  /** v0.92.17: streaming answer — each completed sentence is
   *  handed to onSentence as it is generated (the bridge
   *  Shield-scans and speaks it before the next exists, which
   *  is the latency win). onSentence resolves false when the
   *  caller barged in and the rest must be dropped. */
  respondStream?(
    turns: PhoneTurn[],
    onSentence: (sentence: string) => Promise<boolean>,
  ): Promise<PhoneBrainResult>;
}

/** The Shield seam: the bridge scans caller words before the
 *  brain hears them and GUS's words before they are spoken.
 *  The control plane backs this with the real Shield gate
 *  (fast mode, like voice); tests back it with a stub. A block
 *  means the words do not cross — the bridge answers with a
 *  neutral line and the receipt records the block. */
export interface PhoneShield {
  scan(direction: "in" | "out", text: string, callId: string): Promise<{
    allowed: boolean;
    detail: string;
    receiptId?: string;
  }>;
}

const STEPS = [
  {
    field: "name",
    ask: "May I have your name, please?",
  },
  {
    field: "need",
    ask: "Thanks. What do you need help with?",
  },
  {
    field: "when",
    ask: "Got it. What day and time works best for a visit or a callback?",
  },
  {
    field: "callback",
    ask: "And what is the best number to reach you?",
  },
] as const;

const UNSURE = /\b(i don'?t know|not sure|um+|uh+|whatever|never ?mind)\b/i;
const BYE = /\b(bye|goodbye|that'?s all|thank you,? bye|thanks,? bye)\b/i;

/** The deterministic after-hours receptionist. One instance per
 *  call (it holds the step state); the bridge constructs it via
 *  a factory so a model-backed brain can replace it later
 *  without touching the call machinery. */
export class ReceptionistBrain implements PhoneBrain {
  private step = 0;
  private captured: Record<string, string> = {};
  private messageMode = false;

  constructor(private businessName: string) {}

  greeting(): string {
    return (
      `Thanks for calling ${this.businessName}. ` +
      `You have reached our after-hours assistant. ` +
      STEPS[0].ask
    );
  }

  async respond(turns: PhoneTurn[]): Promise<PhoneBrainResult> {
    const last = [...turns].reverse().find((t) => t.who === "caller");
    const text = (last?.text ?? "").trim();

    if (this.messageMode) {
      if (text) this.captured.message = text;
      return {
        say: "Thank you. I have your message recorded, and someone will follow up. Goodbye.",
        done: true,
        captured: { ...this.captured },
      };
    }

    if (BYE.test(text) && this.step === 0) {
      return { say: "Thanks for calling. Goodbye.", done: true };
    }

    const current = STEPS[this.step];
    if (!current) {
      return { say: "Thanks for calling. Goodbye.", done: true, captured: { ...this.captured } };
    }

    if (!text || UNSURE.test(text)) {
      // The script cannot place this — take a message rather
      // than guessing at a booking.
      this.messageMode = true;
      return {
        say: "No problem. Please leave a short message after the tone of my voice, and someone will follow up.",
        done: false,
        captured: { ...this.captured },
      };
    }

    this.captured[current.field] = text.slice(0, 300);
    this.step += 1;
    const next = STEPS[this.step];
    if (next) {
      return { say: next.ask, done: false, captured: { ...this.captured } };
    }
    const c = this.captured;
    return {
      say:
        `Thank you, ${firstName(c.name)}. I have you down for ${c.need}, ` +
        `preferred time ${c.when}, callback ${spokenDigits(c.callback)}. ` +
        `Someone will confirm shortly. Goodbye.`,
      done: true,
      captured: { ...c },
    };
  }
}

function firstName(name: string | undefined): string {
  const first = (name ?? "").trim().split(/\s+/)[0];
  return first || "there";
}

/** Read a callback number back digit by digit so the caller can
 *  catch a mishear. Non-digits are dropped; a number with no
 *  digits reads back as captured. */
function spokenDigits(raw: string | undefined): string {
  const digits = (raw ?? "").replace(/\D/g, "");
  return digits ? digits.split("").join(" ") : (raw ?? "");
}
