# GUS login / sync / cloud — sequencing plan (2026-12-24)

Panel-checked: Gemini + Spark, both **MODIFY→B**. Not built, not deployed.

## Verdict

**Cloud identity + sync spine first. Not login-against-Mac-only (A), not full
cloud brain (C).** Mac core becomes a sync peer + local executor; cloud brain
comes later, behind caps, after the spine proves seamlessness.

Why not A: Mac as identity provider = login dies when Mac sleeps / off-LAN,
Watch/browser can't log in, and the existing **Desktop** OAuth client cannot
serve web/iOS login anyway — A builds throwaway auth.
Why not C: cloud LLM execution before identity/isolation burns the $0 budget
and puts attorney/CPA pilot data in cloud before tenant walls exist.

## Ground truth in repo today

- Chat sync already exists and is the right model: append-only immutable
  records (UUID, deviceId, per-device seq, causal prevId, union merge,
  tombstones, reactions) — `packages/shared/src/chat-sync.ts`, Mac store
  `chat.jsonl` (`panel-chat.ts`), Swift mirror on iPhone, have/want exchange.
  **The cloud spine is a third peer for this log, not a new data model.**
- Identity seam exists: one identity, devices are credentials of it,
  google/apple are stubs (`identity.ts`, `devices.ts`). Login fills the stub.
- Gmail connected on Mac via Desktop OAuth client + PKCE loopback; refresh
  token in local vault. iOS "Set up on your Mac" is **hardcoded**
  (`SettingsView.swift` ConnectorsRoomView, connected:false) — it never asks
  the core. Fix separately/small: device-surface read of connector status
  (connected account label only, no secrets) so iOS shows Connected.
- Portal (board+intake) already runs Cloudflare Worker, multi-tenant, API
  keys. Reuse its tenant pattern; do not fork a second tenancy model.

## Smallest first build (the spine)

1. **Identity broker (Worker).** New Google **Web** OAuth client (redirect to
   Worker callback) + **iOS** client (ASWebAuthenticationSession + PKCE, no
   secret on phone). Desktop client stays Gmail-on-Mac only. Three client
   types, never mixed. Worker verifies Google ID token, maps
   (provider, sub) → user → tenant memberships, issues short-lived GUS JWT
   (tenant_id, user_id, device_id, role). Glenn = admin. D1 tables:
   users, identities, tenants, memberships, device_credentials (hashed,
   revocable — same discipline as devices.ts).
2. **Sync hub (one SQLite Durable Object per user/tenant).** Append-only
   event log reusing chat-sync record shape verbatim. Devices + Mac core
   connect by WebSocket (Hibernation API), exchange have/want deltas;
   DO broadcasts new records to other peers. Offline write + union merge
   unchanged. Per-device seq authority never re-sequenced; tombstones kept.
3. **Mac core as peer.** Mac uploads existing chat.jsonl history to its DO,
   then live-syncs both ways. Local execution unchanged: brains, Gmail,
   tools, vault stay on Mac. Cloud stores only a capability flag
   (e.g. gmail: connected, executor: mac-peer) — **never the refresh token**.
4. **Proof bar:** log in with Google on browser + iPhone + Mac, same
   identity; message created on one visible on others <2s; Mac offline →
   phone still logs in, reads history, queues; Mac returns → converges,
   no duplicates, no double-answers (history door never re-emits).

Explicitly NOT in first build: cloud brain/LLM, cloud Gmail execution,
cloud token vault, KV on hot path, open free signup.

## Data model / storage (free tier)

- **Event log is the spine** (chat first; later approvals, receipts,
  board/intake events as record types in same log). State = fold of log.
- **DO SQLite** = per-tenant log + checkpoints/snapshots. Free: 100k
  req/day (WS messages 20:1), 5M row-reads/day, 100k row-writes/day,
  5GB total. Hibernating sockets cost ~nothing idle.
- **D1** = identity/tenant index only (small, rarely written).
- **KV: off the hot path** (burn lesson: 1k writes/day free). Cache/aggregate
  only, never per-message.
- **R2** later for intake docs/attachments (free 10GB), signed URLs,
  tenant-prefixed keys.
- Caps in code: max record size, per-tenant daily write ceiling, batch
  have/want, no token-streaming into log (stream ephemeral, persist final
  message only), heartbeat via WS pings (free), no polling.

## Token custody

- Gmail refresh token: **Mac vault only** in spine phase. Cloud never holds
  it; phone never holds it. Tool calls needing Gmail route to Mac peer;
  Mac offline → UI says so plainly (executor-offline state), queue or refuse
  loudly, never silent hang.
- Cloud Gmail execution (for intake firms with no Mac) is a later, explicit
  decision: envelope-encrypted token vault in cloud, per-tenant keys,
  agreement/DPA first. Not assumed by spine design.
- GUS JWTs short-lived + device credential revocation = kill switch.

## Migration Mac → cloud core

Spine first means migration is additive: Mac peer → (later) cloud executor
peer joins same log, cheap models + hard token ceiling in code, receipts
name executor+model+cost. Local-only installs keep working with cloud sync
off (toggle; off = today's behavior). No data migration event, no flag day.

## Risks (panel, corroborated)

1. **Free-tier exhaustion** — polling/KV-per-message/streamed tokens kill
   100k/day in hours. Hibernating WS + batched deltas + caps or don't ship.
2. **OAuth client confusion / token exfiltration** — Desktop≠Web≠iOS;
   secret never in app binary; Gmail token never in cloud in this phase.
3. **Split-brain log fork** — re-sequencing or rewriting history on upload;
   preserve seq/prevId/tombstones exactly, Mac is replica not identity
   primary. Plus executor-offline UX (Gmail action while Mac asleep).

## Sequence after spine

Portal login via same broker → intake pilot on spine (Ed/Bruce, synthetic
→ real only with agreement/DPA/Shield) → cloud executor (capped cheap
models) → Watch cellular via cloud → white-label skins. Pricing/free tier
only after pilot proof; no open signup before caps proven under load.
