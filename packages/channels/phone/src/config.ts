/**
 * Phone channel configuration (v0.90.0) — the Twilio bridge's
 * settings, in the operator's state dir, never in code.
 *
 * Twilio is the phone line only: it carries the call and streams
 * raw audio to this core (Media Streams); GUS keeps its own ears,
 * voice, and brain, and the Shield scans both directions. The
 * config therefore holds exactly what the line needs and nothing
 * else:
 *
 *   <stateDir>/phone.json
 *   {
 *     "enabled": true,
 *     "accountSid": "AC…",            // Twilio account identifier
 *     "authTokenEnv": "GUS_TWILIO_AUTH_TOKEN",
 *     "fromNumber": "+15551234567",   // the Twilio number callers dial
 *     "publicBaseUrl": "https://voice.example.com",
 *     "allowlist": ["+15557654321"],  // who may reach GUS at all
 *     "businessName": "the shop",     // spoken in the greeting
 *     "port": 8733,
 *     "brain": "model",               // or "script" (v0.92.17)
 *     "priceSheet": [                 // the only prices quotable
 *       { "service": "Service call", "price": "$89" }
 *     ],
 *     "brainTimeoutMs": 8000          // model silence deadline
 *   }
 *
 * The auth token itself is NEVER in this file: `authTokenEnv`
 * names an environment variable the operator sets where the core
 * runs (the same posture as every other credential here — vault
 * or environment, never a settings file, never committed). A
 * missing token, a missing public URL, or an empty allowlist
 * means the bridge refuses calls: fail closed, loudly logged,
 * never half-configured. The allowlist is not optional garnish —
 * a public phone number that answers for anyone is a public
 * microphone into the agent, so day one it answers only for
 * numbers the operator named.
 *
 * `publicBaseUrl` is the tunnel hostname (docs/phone-bridge.md):
 * Twilio must reach the webhook and the media WebSocket from the
 * internet, and the tunnel is outbound-only from this machine —
 * no firewall holes. The webhook signature is computed over the
 * PUBLIC url, so this value must match what Twilio was told,
 * exactly, or every signature check fails (which is the safe
 * direction, but a confusing one — the docs call it out).
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { PhonePriceSheetEntry } from "./model-brain.js";

export interface PhoneConfig {
  /** The master switch. Off = the bridge does not listen at all. */
  enabled: boolean;
  /** Twilio account SID (an identifier, not a secret). */
  accountSid: string;
  /** Name of the environment variable holding the Twilio auth
   *  token. The token is read from the environment at call time
   *  and never persisted by GUS. */
  authTokenEnv: string;
  /** The Twilio number this bridge answers, E.164. */
  fromNumber: string;
  /** Public https origin Twilio reaches (the tunnel hostname),
   *  no trailing slash, no path. */
  publicBaseUrl: string;
  /** Caller numbers allowed through, E.164. Empty = nobody. */
  allowlist: string[];
  /** Spoken in the greeting: "Thanks for calling <businessName>". */
  businessName: string;
  /** Loopback port the bridge listens on (the tunnel forwards
   *  here). Panel is 8731, Front Door 8732, phone is 8733. */
  port: number;
  /** v0.92.17: who answers. "model" (default) is the
   *  model-backed receptionist over the operator's configured
   *  provider, falling back to the script when the model is
   *  unavailable; "script" pins the deterministic receptionist. */
  brain: "model" | "script";
  /** v0.92.17: the fixed price sheet — the ONLY prices the
   *  model receptionist may quote. Empty = it never quotes;
   *  pricing is always "the owner will confirm". */
  priceSheet: PhonePriceSheetEntry[];
  /** v0.92.17: how long the model may go quiet mid-turn before
   *  the script takes over the call. */
  brainTimeoutMs: number;
}

export const DEFAULT_PHONE_CONFIG: PhoneConfig = {
  enabled: false,
  accountSid: "",
  authTokenEnv: "GUS_TWILIO_AUTH_TOKEN",
  fromNumber: "",
  publicBaseUrl: "",
  allowlist: [],
  businessName: "the shop",
  port: 8733,
  brain: "model",
  priceSheet: [],
  brainTimeoutMs: 8_000,
};

const CONFIG_FILE = "phone.json";
const E164 = /^\+[1-9]\d{6,14}$/;

function textOr(raw: unknown, fallback: string, max = 200): string {
  if (typeof raw !== "string") return fallback;
  const trimmed = raw.trim();
  return trimmed ? trimmed.slice(0, max) : fallback;
}

/** Normalize a phone number toward E.164 for comparison: strip
 *  spacing/punctuation, keep a leading +. Returns "" when what
 *  remains cannot be a number — a malformed entry matches
 *  nothing, which is the safe direction for an allowlist. */
export function normalizeNumber(raw: unknown): string {
  if (typeof raw !== "string") return "";
  const cleaned = raw.replace(/[\s().-]/g, "");
  return E164.test(cleaned) ? cleaned : "";
}

/** Parse defensively, the voice.json shape: only a literal `true`
 *  enables, every field falls back rather than half-applying, and
 *  a typo fails toward OFF and toward refusing calls. */
export function parsePhoneConfig(raw: unknown): PhoneConfig {
  if (!raw || typeof raw !== "object") return { ...DEFAULT_PHONE_CONFIG, allowlist: [] };
  const r = raw as Partial<PhoneConfig>;
  const publicBaseUrl = textOr(r.publicBaseUrl, "").replace(/\/+$/, "");
  const port =
    typeof r.port === "number" && Number.isInteger(r.port) && r.port > 0 && r.port < 65536
      ? r.port
      : DEFAULT_PHONE_CONFIG.port;
  return {
    enabled: r.enabled === true,
    accountSid: textOr(r.accountSid, "", 64),
    authTokenEnv: /^[A-Z][A-Z0-9_]*$/.test(textOr(r.authTokenEnv, ""))
      ? textOr(r.authTokenEnv, DEFAULT_PHONE_CONFIG.authTokenEnv)
      : DEFAULT_PHONE_CONFIG.authTokenEnv,
    fromNumber: normalizeNumber(r.fromNumber),
    publicBaseUrl: /^https:\/\/\S+$/.test(publicBaseUrl) ? publicBaseUrl : "",
    allowlist: Array.isArray(r.allowlist)
      ? [...new Set(r.allowlist.map(normalizeNumber).filter(Boolean))]
      : [],
    businessName: textOr(r.businessName, DEFAULT_PHONE_CONFIG.businessName, 80),
    port,
    brain: r.brain === "script" ? "script" : "model",
    priceSheet: parsePriceSheet(r.priceSheet),
    brainTimeoutMs:
      typeof r.brainTimeoutMs === "number" && Number.isFinite(r.brainTimeoutMs)
        ? Math.min(30_000, Math.max(1_000, Math.round(r.brainTimeoutMs)))
        : DEFAULT_PHONE_CONFIG.brainTimeoutMs,
  };
}

/** The price sheet, defensively: entries need both a service
 *  and a price as non-empty strings; anything else is dropped
 *  (a half-entry must never become a quotable price). Capped
 *  so a runaway file cannot bloat every prompt. */
function parsePriceSheet(raw: unknown): PhonePriceSheetEntry[] {
  if (!Array.isArray(raw)) return [];
  const entries: PhonePriceSheetEntry[] = [];
  for (const item of raw.slice(0, 50)) {
    if (!item || typeof item !== "object") continue;
    const e = item as Partial<PhonePriceSheetEntry>;
    const service = textOr(e.service, "", 80);
    const price = textOr(e.price, "", 40);
    if (service && price) entries.push({ service, price });
  }
  return entries;
}

/** v0.90.6: the settings surface's write — the voice.json
 *  pattern (writeVoiceConfig): the value is re-parsed
 *  defensively before it lands, so what is on file is always a
 *  config the bridge itself would read back, and a stray field
 *  (an auth token pasted into the wrong place, say) is dropped
 *  by the parse rather than persisted. The token still never
 *  lives in this file: only the NAME of its environment
 *  variable does. */
export function writePhoneConfig(stateDir: string, config: PhoneConfig, setBy: string): void {
  writeFileSync(
    join(stateDir, CONFIG_FILE),
    JSON.stringify({ ...parsePhoneConfig(config), setBy, ts: Date.now() }, null, 2) + "\n",
  );
}

export function loadPhoneConfig(stateDir: string): PhoneConfig {
  try {
    return parsePhoneConfig(JSON.parse(readFileSync(join(stateDir, CONFIG_FILE), "utf8")));
  } catch {
    return { ...DEFAULT_PHONE_CONFIG, allowlist: [] };
  }
}

/** Why the bridge cannot answer right now, in words, or null when
 *  it can. Checked per call (config and environment are re-read
 *  live), so fixing the setup lands on the next call with no
 *  restart. Every missing piece refuses — there is no degraded
 *  mode where an unsigned or unlisted call gets through. */
export function phoneConfigProblem(
  config: PhoneConfig,
  env: Record<string, string | undefined> = process.env,
): string | null {
  if (!config.enabled) return "the phone bridge is switched off (phone.json enabled is not true)";
  if (!config.accountSid) return "no Twilio account SID in phone.json";
  if (!env[config.authTokenEnv]) {
    return `the Twilio auth token is not set (environment variable ${config.authTokenEnv} is empty)`;
  }
  if (!config.fromNumber) return "no Twilio number (fromNumber) in phone.json";
  if (!config.publicBaseUrl) return "no public tunnel URL (publicBaseUrl) in phone.json";
  if (config.allowlist.length === 0) {
    return "the caller allowlist is empty — the bridge answers for nobody until a number is named";
  }
  return null;
}

/** The auth token, from the environment only. Empty when unset —
 *  callers must treat empty as refuse (phoneConfigProblem does). */
export function phoneAuthToken(
  config: PhoneConfig,
  env: Record<string, string | undefined> = process.env,
): string {
  return env[config.authTokenEnv] ?? "";
}
