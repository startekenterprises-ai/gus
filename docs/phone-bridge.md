# Phone bridge — GUS answers a real phone number

GUS can answer a Twilio phone number as an after-hours booking
receptionist. Twilio is the phone line only: it carries the call
and streams the raw audio to this core (**Media Streams**), and
GUS keeps its own ears, voice, and brain. Every caller turn is
Shield-scanned before the receptionist hears it, and every line
GUS speaks is scanned before it is spoken. A caller is never the
operator: nothing from a phone call enters the channel pipeline
— no commands, no approvals, no tools, no memory. When the call
ends, a receipt (who called, what was captured, the transcript,
the Shield's verdicts) lands in the chat and in
`<state>/phone-calls.jsonl`.

This is deliberately not Twilio's ConversationRelay: that product
transcribes and speaks with Twilio's vendors, which would move
the caller's voice into someone else's cloud. Media Streams
keeps the audio path inside this machine, at a fraction of the
per-minute cost.

## What you need

1. A Twilio account and a voice-capable phone number.
2. A tunnel hostname Twilio can reach (below).
3. Speech endpoints GUS can use for phone audio: a
   speech-to-text endpoint (Settings → Voice, endpoint engine —
   the Mac app's built-in recognizer cannot hear phone calls),
   and for the mouth either the bundled Kokoro voice or a
   speech endpoint. Both are the same services the in-app call
   uses; nothing phone-specific to run.

## The tunnel (Cloudflare Tunnel)

Twilio must reach two URLs on this core from the internet:

- `POST https://<hostname>/twilio/voice` — the call webhook
- `wss://<hostname>/twilio/stream` — the media socket

The bridge itself listens on loopback only (port 8733 by
default). A Cloudflare Tunnel dials **out** from this machine to
Cloudflare, so no firewall ports open and the home router is
never touched:

```sh
brew install cloudflared
cloudflared tunnel login
cloudflared tunnel create gus-voice
cloudflared tunnel route dns gus-voice voice.example.com
```

`~/.cloudflared/config.yml`:

```yaml
tunnel: gus-voice
credentials-file: /Users/you/.cloudflared/<tunnel-id>.json
ingress:
  - hostname: voice.example.com
    service: http://127.0.0.1:8733
  - service: http_status:404
```

```sh
cloudflared tunnel run gus-voice
```

(Run it under a LaunchAgent so it survives reboots; any tunnel
that forwards HTTPS + WebSocket to loopback works the same way.)

Two locks guard the public hostname: Twilio **signs** every
webhook (HMAC-SHA1 with your auth token) and the bridge refuses
anything unsigned or mis-signed; and the media socket only
accepts a call the signed webhook accepted moments earlier. On
top of both, the **caller allowlist** decides who gets through
at all — start with only your own number on it.

## Configuration

In the Mac app: **Settings → Phone line (Twilio)** (v0.90.6) —
or type "twilio" in the search box at the top of Settings. The
pane holds every field below, shows whether the line is ready
or what is still missing, and saving starts or stops the
bridge on the spot. The auth token itself is the one piece
with no field: it stays in an environment variable, and the
pane names the variable and shows whether it is set.

The pane writes `<state>/phone.json` (the state dir is
`~/.gus/state` on a Mac install), which remains the file the
bridge reads — hand-editing it still works exactly as before:

```json
{
  "enabled": true,
  "accountSid": "ACxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx",
  "authTokenEnv": "GUS_TWILIO_AUTH_TOKEN",
  "fromNumber": "+15551234567",
  "publicBaseUrl": "https://voice.example.com",
  "allowlist": ["+15557654321"],
  "businessName": "the shop",
  "port": 8733
}
```

- `accountSid` — from the Twilio Console (an identifier, not a
  secret).
- `authTokenEnv` — the **name** of an environment variable
  holding the Twilio auth token. The token itself never goes in
  this file or in the repo. Set it where the core runs, e.g.
  `GUS_TWILIO_AUTH_TOKEN=…` in the app's launch environment.
- `fromNumber` — the Twilio number callers dial, E.164.
- `publicBaseUrl` — the tunnel origin, exactly as Twilio will
  call it. The webhook signature is computed over this URL; if
  it differs by even a trailing slash from the URL configured
  on the Twilio number, every signature check fails and every
  call is refused (safely, but confusingly — `phone-calls.jsonl`
  records the reason).
- `allowlist` — caller numbers allowed through, E.164. Empty
  means the bridge answers for nobody. Widen it deliberately;
  anyone on it can talk to the receptionist.
- `businessName` — spoken in the greeting.
- `brain` (v0.92.17) — `"model"` (default) answers with the
  model-backed receptionist over your configured provider
  (Settings → Provider & model: a local Ollama/MLX model, Muse
  Spark, …), Governor-metered like every other model call, and
  falls back to the script mid-call if the model is unavailable
  or goes quiet. `"script"` pins the deterministic receptionist.
- `priceSheet` (v0.92.17) — the fixed prices the receptionist
  may quote, verbatim: `[{ "service": "Service call",
  "price": "$89" }]`. Anything not on the sheet is "the owner
  will confirm pricing" — a spoken dollar amount that is not
  on the sheet is replaced before it is spoken, whatever the
  model generated. Empty (the default) means it never quotes.
  Edited in this file for now; a Settings pane save preserves it.
- `brainTimeoutMs` (v0.92.17) — how long the model may go
  quiet mid-turn before the script takes over (default 8000).

Config is re-read per call: edits land on the next call with no
restart. Anything missing (token, URL, allowlist) refuses calls
with a polite "not available" and logs the reason — the bridge
never runs half-configured.

## Twilio number setup

In the Twilio Console, on the number's Voice configuration:

- **A call comes in:** Webhook
- **URL:** `https://voice.example.com/twilio/voice`
- **HTTP method:** POST

That is all. The bridge answers with the TwiML that connects
the call's audio to `wss://voice.example.com/twilio/stream`.

## What the caller experiences (v0.92.17)

The receptionist is a model now: it greets, identifies the
need, and captures a booking request — name, callback number,
job, address, preferred time window — asking one question at
a time and reading the details back before goodbye. Sentences
are spoken as they are generated, and barge-in works even
while a reply is still generating: talking over GUS drops the
stale reply and the interrupting words are answered. It never
promises a slot, and it quotes only the fixed `priceSheet`
(above); everything else is "the owner will confirm". If the
model is unavailable or goes quiet, the deterministic script
receptionist takes over the call in plain words — greeting,
name, need, preferred time, callback, read-back — and the
receipt records the handover. Either way the end-of-call
receipt carries the structured booking request for a human to
confirm.

Honest limits:

- Booking *requests* are captured; nothing is booked into a
  calendar (the core has no calendar write route yet).
- Transcription needs the endpoint ears (above). Without them
  the greeting still speaks, but caller turns fail loudly and
  the receipt says why.
- One call at a time is the tested shape; concurrent calls each
  get their own session, but they share the speech endpoints.

## Later: GUS joins meetings like a person (idea, 2026-12-13)

Roadmap note, not built: give GUS its own email address so it can
be invited to a meeting like a person, join and participate with
its avatar on camera, introduced by the owner as their assistant.
Circle back after the phone bridge is proven on real calls — the
three-way / dial-in routes are the near-term way in.
