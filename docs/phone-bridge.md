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

## What the caller experiences (v0.90.0)

The shipped receptionist is a deterministic script: greeting,
name, what they need, preferred day/time, callback number, a
read-back, goodbye. If the caller says something the script
cannot place, it takes a message instead of guessing. It never
quotes a price, promises a slot, or takes an action — a human
confirms from the receipt. Barge-in works: talking over GUS
cuts the speech and listens.

Honest limits of this first version:

- The brain is the script, behind a seam (`PhoneBrain`) a
  model-backed receptionist can later fill without touching the
  call machinery. Until then, booking *requests* are captured;
  nothing is booked into a calendar.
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
