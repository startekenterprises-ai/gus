/**
 * Twilio's side of the bridge (v0.90.0) — webhook signature
 * validation and the TwiML that hands a call to Media Streams.
 *
 * Signature: Twilio signs every webhook with HMAC-SHA1 keyed by
 * the account auth token, over the full public URL followed by
 * each POST parameter's name+value concatenated in alphabetical
 * name order, base64-encoded, sent as X-Twilio-Signature. The
 * check here is that algorithm verbatim, compared in constant
 * time. It is the lock that proves a webhook really came from
 * Twilio and not from whoever found the tunnel hostname — so a
 * missing header, a missing token, or any mismatch refuses.
 * There is no "skip in dev" switch: an unsigned call is not a
 * call this bridge answers, ever.
 *
 * TwiML: an accepted call gets <Connect><Stream> pointing at the
 * bridge's wss URL, with the call's identity riding as <Parameter>
 * values (Twilio echoes them in the stream's start event, which
 * is how the WebSocket side knows whose call it is without
 * trusting anything the socket itself claims). A refused call
 * gets a polite <Say> + <Hangup/> — the caller hears a closed
 * door, not silence, and learns nothing about why.
 */
import { createHmac, timingSafeEqual } from "node:crypto";
import { normalizeNumber } from "./config.js";

/** Compute Twilio's expected signature for a webhook. Exported
 *  for tests (and for operators debugging a tunnel URL mismatch:
 *  the URL here must be byte-identical to the one configured on
 *  the Twilio number, scheme and path included). */
export function twilioSignature(
  authToken: string,
  url: string,
  params: Record<string, string>,
): string {
  let data = url;
  for (const key of Object.keys(params).sort()) {
    data += key + params[key];
  }
  return createHmac("sha1", authToken).update(data, "utf8").digest("base64");
}

export function validTwilioSignature(
  authToken: string,
  url: string,
  params: Record<string, string>,
  presented: string | undefined,
): boolean {
  if (!authToken || !presented) return false;
  const expected = Buffer.from(twilioSignature(authToken, url, params), "utf8");
  const given = Buffer.from(presented.trim(), "utf8");
  if (expected.length !== given.length) return false;
  return timingSafeEqual(expected, given);
}

/** Is this caller on the operator's allowlist? Both sides are
 *  normalized to E.164 first; a malformed caller number matches
 *  nothing. */
export function callerAllowed(allowlist: string[], from: string): boolean {
  const caller = normalizeNumber(from);
  if (!caller) return false;
  return allowlist.some((n) => normalizeNumber(n) === caller);
}

function xmlEscape(s: string): string {
  return s
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

/** The accept answer: connect the call's audio to the bridge.
 *  `streamUrl` is the public wss:// URL of the media socket;
 *  parameters carry the call identity into the start event. */
export function connectStreamTwiml(
  streamUrl: string,
  parameters: Record<string, string>,
): string {
  const params = Object.entries(parameters)
    .map(([k, v]) => `<Parameter name="${xmlEscape(k)}" value="${xmlEscape(v)}"/>`)
    .join("");
  return (
    `<?xml version="1.0" encoding="UTF-8"?>` +
    `<Response><Connect><Stream url="${xmlEscape(streamUrl)}">${params}</Stream></Connect></Response>`
  );
}

/** The refuse answer: a closed door in words, then hang up. The
 *  same words for every refusal reason — unsigned, unlisted, or
 *  unconfigured — so the response never teaches a prober which
 *  lock they hit. */
export function refuseTwiml(): string {
  return (
    `<?xml version="1.0" encoding="UTF-8"?>` +
    `<Response><Say>Sorry, this line is not available right now. Please try again later.</Say><Hangup/></Response>`
  );
}
