/**
 * The phone bridge server (v0.90.0) — one loopback HTTP server
 * with two doors, both reached only through the operator's
 * tunnel (docs/phone-bridge.md):
 *
 *   POST /twilio/voice    Twilio's call webhook. Signature
 *                         checked, caller allowlisted, config
 *                         complete — or the polite refusal TwiML.
 *                         An accepted call is remembered by its
 *                         CallSid and answered with <Connect>
 *                         <Stream> to the socket door.
 *   WS   /twilio/stream   The Media Streams socket. It must
 *                         present (in the start event's
 *                         parameters) a CallSid the webhook
 *                         accepted moments ago; anything else is
 *                         closed on sight. The tunnel hostname
 *                         is public — the webhook's signature
 *                         check is the lock, and this pending-
 *                         call binding is what keeps the socket
 *                         door from being a second, unlocked one.
 *
 * Config is re-read per call (phone.json + environment), the
 * voice.json pattern: fixing the setup lands on the next call.
 * The server binds loopback only; the tunnel is the sole way in,
 * and it dials out from this machine — no firewall holes.
 *
 * Receipts: every finished call appends one JSON line to
 * <stateDir>/phone-calls.jsonl (the record, verbatim) and hands
 * the composed report to onReceipt (the control plane delivers
 * it to the operator). Refused webhooks append to the same file
 * as refusal lines — a prober's attempts are part of the record,
 * with the reason kept on this side of the door.
 */
import { appendFileSync } from "node:fs";
import { createServer, type IncomingMessage, type Server, type ServerResponse } from "node:http";
import { join } from "node:path";
import type { Socket } from "node:net";
import {
  loadPhoneConfig,
  phoneAuthToken,
  phoneConfigProblem,
  type PhoneConfig,
} from "./config.js";
import { callerAllowed, connectStreamTwiml, refuseTwiml, validTwilioSignature } from "./twilio.js";
import { PhoneCall, composePhoneReceipt, type PhoneCallRecord, type PhoneSpeech } from "./call.js";
import { ReceptionistBrain, type PhoneBrain, type PhoneShield } from "./receptionist.js";
import { acceptWebSocket } from "./ws.js";

export const PHONE_WEBHOOK_PATH = "/twilio/voice";
export const PHONE_STREAM_PATH = "/twilio/stream";
/** How long an accepted webhook waits for its media socket. */
const PENDING_CALL_MS = 60_000;
const MAX_BODY_BYTES = 65_536;

export interface PhoneBridgeOptions {
  stateDir: string;
  speech: PhoneSpeech;
  shield: PhoneShield;
  /** Brain factory, one per call. Default: the scripted
   *  receptionist with the configured business name. */
  brainFor?: (config: PhoneConfig) => PhoneBrain;
  /** The composed end-of-call report, for operator delivery. */
  onReceipt?: (report: string, record: PhoneCallRecord) => void;
  onError?: (e: Error) => void;
  /** Test seam: fixed config / environment. */
  config?: PhoneConfig;
  env?: Record<string, string | undefined>;
  host?: string;
}

interface PendingCall {
  callId: string;
  from: string;
  to: string;
  expiresAt: number;
}

export class PhoneBridgeServer {
  private server?: Server;
  private boundPort?: number;
  private pending = new Map<string, PendingCall>();

  constructor(private opts: PhoneBridgeOptions) {}

  get port(): number | undefined {
    return this.boundPort;
  }

  private config(): PhoneConfig {
    return this.opts.config ?? loadPhoneConfig(this.opts.stateDir);
  }

  async start(): Promise<void> {
    if (this.server) return;
    const server = createServer((req, res) => {
      void this.handleHttp(req, res).catch((e) => {
        this.opts.onError?.(e instanceof Error ? e : new Error(String(e)));
        if (!res.headersSent) res.writeHead(500, { "content-type": "text/plain" });
        res.end("phone bridge error");
      });
    });
    server.on("upgrade", (req, socket) => {
      try {
        this.handleUpgrade(req, socket as Socket);
      } catch (e) {
        this.opts.onError?.(e instanceof Error ? e : new Error(String(e)));
        socket.destroy();
      }
    });
    this.server = server;
    const port = this.config().port;
    await new Promise<void>((resolve) => {
      server.once("error", (e) => {
        this.opts.onError?.(e);
        resolve();
      });
      server.listen(port, this.opts.host ?? "127.0.0.1", () => {
        const addr = server.address();
        this.boundPort = typeof addr === "object" && addr ? addr.port : undefined;
        resolve();
      });
    });
  }

  async stop(): Promise<void> {
    const server = this.server;
    this.server = undefined;
    this.boundPort = undefined;
    if (server) await new Promise<void>((resolve) => server.close(() => resolve()));
  }

  // ---------------------------------------------------------- webhook

  private async handleHttp(req: IncomingMessage, res: ServerResponse): Promise<void> {
    const path = (req.url ?? "").split("?")[0];
    if (req.method !== "POST" || path !== PHONE_WEBHOOK_PATH) {
      res.writeHead(404, { "content-type": "text/plain" });
      res.end("not found");
      return;
    }
    const params = await readFormBody(req);
    const config = this.config();
    const env = this.opts.env ?? process.env;
    const from = params.From ?? "";
    const to = params.To ?? "";
    const callId = params.CallSid ?? "";

    const refuse = (reason: string) => {
      this.logLine({ kind: "refused", ts: Date.now(), from, to, callId, reason });
      res.writeHead(200, { "content-type": "text/xml" });
      res.end(refuseTwiml());
    };

    const problem = phoneConfigProblem(config, env);
    if (problem) return refuse(`unconfigured: ${problem}`);
    // The signature is over the PUBLIC url Twilio was configured
    // with — reconstructed from config, never from request
    // headers a prober controls.
    const publicUrl = `${config.publicBaseUrl}${PHONE_WEBHOOK_PATH}`;
    const presented = req.headers["x-twilio-signature"];
    if (
      !validTwilioSignature(
        phoneAuthToken(config, env),
        publicUrl,
        params,
        typeof presented === "string" ? presented : undefined,
      )
    ) {
      return refuse("bad or missing Twilio signature");
    }
    if (params.AccountSid && params.AccountSid !== config.accountSid) {
      return refuse("account SID mismatch");
    }
    if (!callerAllowed(config.allowlist, from)) {
      return refuse("caller not on the allowlist");
    }
    if (!callId) return refuse("webhook carried no CallSid");

    this.sweepPending();
    this.pending.set(callId, { callId, from, to, expiresAt: Date.now() + PENDING_CALL_MS });
    const streamUrl = `${config.publicBaseUrl.replace(/^https:/, "wss:")}${PHONE_STREAM_PATH}`;
    res.writeHead(200, { "content-type": "text/xml" });
    res.end(connectStreamTwiml(streamUrl, { callId, from, to }));
  }

  // ---------------------------------------------------------- media socket

  private handleUpgrade(req: IncomingMessage, socket: Socket): void {
    const path = (req.url ?? "").split("?")[0];
    if (path !== PHONE_STREAM_PATH) {
      socket.destroy();
      return;
    }
    const ws = acceptWebSocket(req, socket);
    if (!ws) return;

    // The call object exists only after the start event proves
    // this socket belongs to a webhook-accepted call. Frames
    // before start (Twilio's "connected" hello) are held, then
    // replayed into the bound call in order.
    let call: PhoneCall | null = null;
    const held: string[] = [];
    ws.onText = (text) => {
      void (async () => {
        if (!call) {
          let event = "";
          try {
            event = String((JSON.parse(text) as Record<string, unknown>).event ?? "");
          } catch { /* unparseable: bindCall refuses it below */ }
          if (event === "connected") {
            held.push(text);
            return;
          }
          call = this.bindCall(text, ws);
          if (!call) {
            ws.close();
            return;
          }
          for (const frame of held.splice(0)) await call.handleFrame(frame);
        }
        await call.handleFrame(text);
      })().catch((e) => this.opts.onError?.(e instanceof Error ? e : new Error(String(e))));
    };
    ws.onClose = () => call?.socketClosed();
  }

  private bindCall(firstFrame: string, ws: { sendText(t: string): void; close(): void }): PhoneCall | null {
    let msg: Record<string, unknown>;
    try {
      msg = JSON.parse(firstFrame) as Record<string, unknown>;
    } catch {
      return null;
    }
    if (msg.event !== "start") return null;
    const start = (msg.start ?? {}) as Record<string, unknown>;
    const params = (start.customParameters ?? {}) as Record<string, unknown>;
    const callId = typeof params.callId === "string" ? params.callId : "";
    this.sweepPending();
    const pending = this.pending.get(callId);
    if (!pending) {
      this.logLine({
        kind: "refused",
        ts: Date.now(),
        callId,
        reason: "media socket without a webhook-accepted call",
      });
      return null;
    }
    this.pending.delete(callId);
    const config = this.config();
    const brain = this.opts.brainFor?.(config) ?? new ReceptionistBrain(config.businessName);
    return new PhoneCall(pending, {
      brain,
      speech: this.opts.speech,
      shield: this.opts.shield,
      send: (json) => ws.sendText(json),
      close: () => ws.close(),
      onReceipt: (record) => {
        this.logLine({ kind: "call", ...record });
        this.opts.onReceipt?.(composePhoneReceipt(record), record);
      },
    });
  }

  private sweepPending(): void {
    const now = Date.now();
    for (const [id, p] of this.pending) {
      if (p.expiresAt < now) this.pending.delete(id);
    }
  }

  private logLine(obj: Record<string, unknown>): void {
    try {
      appendFileSync(join(this.opts.stateDir, "phone-calls.jsonl"), JSON.stringify(obj) + "\n");
    } catch {
      /* the receipt file is local; a logging failure must never
         turn a refusal into an accept or crash a live call */
    }
  }
}

async function readFormBody(req: IncomingMessage): Promise<Record<string, string>> {
  const chunks: Buffer[] = [];
  let total = 0;
  for await (const chunk of req) {
    const buf = chunk as Buffer;
    total += buf.length;
    if (total > MAX_BODY_BYTES) break;
    chunks.push(buf);
  }
  const params: Record<string, string> = {};
  for (const [k, v] of new URLSearchParams(Buffer.concat(chunks).toString("utf8"))) {
    params[k] = v;
  }
  return params;
}
