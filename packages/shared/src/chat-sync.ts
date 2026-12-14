/**
 * Chat-history sync (v0.26.0) — the merge core for the ONE
 * conversation that lives on every device (design: 2026-11-20,
 * gus-ios-ux-feedback Addendum 17).
 *
 * The design, settled before a line was built:
 *  - Messages are APPEND-ONLY and immutable. Each is born with
 *    a globally unique ID (UUID), the creating device's ID, and
 *    a per-device sequence number. Nothing is ever edited in
 *    place, so there is almost nothing to conflict.
 *  - Merge = UNION, never overwrite. Devices exchange only the
 *    IDs the other lacks; a message seen twice is recognized by
 *    ID and skipped — sync is idempotent and duplicates are
 *    structurally impossible.
 *  - Ordering does NOT trust wall-clock timestamps (device
 *    clocks drift): each message carries a causal pointer —
 *    `prevId`, the last message its creator had seen. `ts` is
 *    display-only. Simultaneous offline chats on two devices
 *    interleave by causal order; both are preserved.
 *
 * This module is the pure core: identity validation, the
 * canonical causal order, the union merge, and the
 * have/want arithmetic of one sync exchange. It is shared by
 * the core (control-plane's panel-chat store) and mirrored
 * function-for-function in Swift (apps/ios/App/ChatHistoryStore
 * .swift) for the phone's store — the rules are identical, so
 * both sides converge to the same set in the same order from
 * the same inputs.
 *
 * Conflicts: the same ID with different content cannot arise
 * from honest use (IDs are minted once, records never change).
 * If it ever appears — corruption, tampering — the merge NEVER
 * silently drops a copy: the winner is chosen deterministically
 * (field-by-field comparison, no serialization involved, so
 * every implementation picks the same winner), and the loser
 * is reported in `conflicts` so the caller can archive and log
 * it. The winner rule compares (deviceId, seq, ts, direction,
 * text, prevId) in that order.
 *
 * v0.34.0: deletion joins the model as the TOMBSTONE (below):
 * an immutable record naming the message it kills. A delete
 * that only hid a message locally would be fake privacy —
 * the other device's copy would sync it back — so the
 * tombstone syncs like any record and wins over its target
 * whenever the target arrives.
 */

export interface SyncedChatMessage {
  /** Globally unique message ID (UUID), minted at birth. */
  id: string;
  /** The device that created the message. */
  deviceId: string;
  /** Per-device sequence number on the creating device. */
  seq: number;
  /** Causal pointer: the last message the creator had seen
   *  (the conversation head at creation), or null for the
   *  first message a device ever created into an empty view. */
  prevId: string | null;
  /** Creation time, milliseconds — DISPLAY ONLY. Ordering
   *  never reads this. */
  ts: number;
  /** "in" = the operator's words; "out" = what GUS delivered. */
  direction: "in" | "out";
  text: string;
  /** Photos sent with the message — the count only; image
   *  data is never part of a synced record. */
  photos?: number;
}

export interface ChatSyncConflict {
  id: string;
  /** The copy that won the deterministic comparison. */
  kept: SyncedChatMessage;
  /** The copy that lost — preserved by the caller, never
   *  silently dropped. */
  dropped: SyncedChatMessage;
}

const MAX_TEXT_CHARS = 8_000;

/** Strict shape check for a synced record arriving from
 *  another device (or read back from a store file). Anything
 *  malformed is refused — a bad record never enters a store. */
export function validateSyncedChatMessage(raw: unknown): SyncedChatMessage | undefined {
  if (!raw || typeof raw !== "object") return undefined;
  const r = raw as Record<string, unknown>;
  if (typeof r.id !== "string" || r.id.length === 0 || r.id.length > 128) return undefined;
  if (typeof r.deviceId !== "string" || r.deviceId.length === 0 || r.deviceId.length > 128) return undefined;
  if (typeof r.seq !== "number" || !Number.isInteger(r.seq) || r.seq < 0) return undefined;
  // prevId may be absent (Swift's Codable omits nil optionals)
  // — absent means null, the genesis pointer.
  if (r.prevId !== undefined && r.prevId !== null && typeof r.prevId !== "string") return undefined;
  if (typeof r.prevId === "string" && (r.prevId.length === 0 || r.prevId.length > 128)) return undefined;
  if (typeof r.ts !== "number" || !Number.isFinite(r.ts) || r.ts < 0) return undefined;
  if (r.direction !== "in" && r.direction !== "out") return undefined;
  if (typeof r.text !== "string" || r.text.length > MAX_TEXT_CHARS) return undefined;
  const msg: SyncedChatMessage = {
    id: r.id,
    deviceId: r.deviceId,
    seq: r.seq,
    prevId: (r.prevId ?? null) as string | null,
    ts: r.ts,
    direction: r.direction,
    text: r.text,
  };
  if (r.photos !== undefined) {
    if (typeof r.photos !== "number" || !Number.isInteger(r.photos) || r.photos < 0 || r.photos > 64) {
      return undefined;
    }
    if (r.photos > 0) msg.photos = r.photos;
  }
  return msg;
}

/** Field-by-field identity: two copies of a message are the
 *  same record iff every field matches. */
export function sameChatMessage(a: SyncedChatMessage, b: SyncedChatMessage): boolean {
  return (
    a.id === b.id &&
    a.deviceId === b.deviceId &&
    a.seq === b.seq &&
    a.prevId === b.prevId &&
    a.ts === b.ts &&
    a.direction === b.direction &&
    a.text === b.text &&
    (a.photos ?? 0) === (b.photos ?? 0)
  );
}

/** The conflict comparison: negative when `a` wins over `b`.
 *  Pure value comparison — no serialization, no hashing — so
 *  every implementation of these rules picks the same winner
 *  from the same pair. */
export function compareChatMessageCopies(a: SyncedChatMessage, b: SyncedChatMessage): number {
  if (a.deviceId !== b.deviceId) return a.deviceId < b.deviceId ? -1 : 1;
  if (a.seq !== b.seq) return a.seq - b.seq;
  if (a.ts !== b.ts) return a.ts - b.ts;
  if (a.direction !== b.direction) return a.direction < b.direction ? -1 : 1;
  if (a.text !== b.text) return a.text < b.text ? -1 : 1;
  const ap = a.prevId ?? "";
  const bp = b.prevId ?? "";
  if (ap !== bp) return ap < bp ? -1 : 1;
  return (a.photos ?? 0) - (b.photos ?? 0);
}

/** The deterministic sibling order: messages that share a
 *  predecessor (concurrent branches — two devices writing
 *  offline from the same head) interleave by (deviceId, seq,
 *  id), identically on every device, with no clock involved. */
function compareSiblings(a: SyncedChatMessage, b: SyncedChatMessage): number {
  if (a.deviceId !== b.deviceId) return a.deviceId < b.deviceId ? -1 : 1;
  if (a.seq !== b.seq) return a.seq - b.seq;
  if (a.id !== b.id) return a.id < b.id ? -1 : 1;
  return 0;
}

/**
 * The canonical causal order over a set of messages: a
 * topological order following prevId links (a message always
 * sorts after the message it saw), with concurrent siblings
 * ordered by compareSiblings. A prevId pointing outside the
 * set (a partial view) makes the message a root. A cycle —
 * impossible from honest prev assignment — is broken
 * deterministically rather than looping or dropping: the
 * remaining messages append in sibling order. The output
 * depends only on the set, never on input order, so two
 * devices holding the same set render the same history.
 */
export function orderChatMessages(messages: readonly SyncedChatMessage[]): SyncedChatMessage[] {
  const byId = new Map<string, SyncedChatMessage>();
  for (const m of messages) byId.set(m.id, m);
  const children = new Map<string, SyncedChatMessage[]>();
  const roots: SyncedChatMessage[] = [];
  for (const m of byId.values()) {
    if (m.prevId !== null && byId.has(m.prevId) && m.prevId !== m.id) {
      const list = children.get(m.prevId);
      if (list) list.push(m);
      else children.set(m.prevId, [m]);
    } else {
      roots.push(m);
    }
  }
  roots.sort(compareSiblings);
  for (const list of children.values()) list.sort(compareSiblings);

  // Kahn's walk with a sibling-sorted frontier: always emit
  // the smallest available message whose predecessor is out.
  const out: SyncedChatMessage[] = [];
  const emitted = new Set<string>();
  const frontier: SyncedChatMessage[] = [...roots];
  const insertFrontier = (m: SyncedChatMessage): void => {
    let i = frontier.length;
    while (i > 0 && compareSiblings(frontier[i - 1], m) > 0) i--;
    frontier.splice(i, 0, m);
  };
  while (frontier.length > 0) {
    const next = frontier.shift()!;
    if (emitted.has(next.id)) continue;
    emitted.add(next.id);
    out.push(next);
    for (const child of children.get(next.id) ?? []) insertFrontier(child);
  }
  if (out.length < byId.size) {
    // A cycle among the leftovers (corrupt prev links): emit
    // them in sibling order — deterministic, nothing dropped.
    const rest = [...byId.values()].filter((m) => !emitted.has(m.id)).sort(compareSiblings);
    out.push(...rest);
  }
  return out;
}

/**
 * Union merge: the union of both sets by ID, in canonical
 * causal order. Divergent copies of one ID resolve by
 * compareChatMessageCopies and are reported as conflicts —
 * the caller archives the loser; it is never silently
 * dropped here either (it travels back in `conflicts`).
 */
export function mergeChatMessages(
  local: readonly SyncedChatMessage[],
  remote: readonly SyncedChatMessage[],
): { messages: SyncedChatMessage[]; conflicts: ChatSyncConflict[] } {
  const byId = new Map<string, SyncedChatMessage>();
  const conflicts: ChatSyncConflict[] = [];
  const fold = (m: SyncedChatMessage): void => {
    const held = byId.get(m.id);
    if (!held) {
      byId.set(m.id, m);
      return;
    }
    if (sameChatMessage(held, m)) return;
    const winner = compareChatMessageCopies(held, m) <= 0 ? held : m;
    const loser = winner === held ? m : held;
    byId.set(m.id, winner);
    conflicts.push({ id: m.id, kept: winner, dropped: loser });
  };
  for (const m of local) fold(m);
  for (const m of remote) fold(m);
  return { messages: orderChatMessages([...byId.values()]), conflicts };
}

/** What `mine` holds that a peer listing `theirIds` lacks —
 *  the messages one sync push should carry. */
export function chatMessagesMissingFrom(
  mine: readonly SyncedChatMessage[],
  theirIds: ReadonlySet<string>,
): SyncedChatMessage[] {
  return mine.filter((m) => !theirIds.has(m.id));
}

/** Which of the peer's IDs `mine` lacks — the want list of a
 *  sync exchange. */
export function chatIdsLacking(
  mine: readonly SyncedChatMessage[],
  theirIds: readonly string[],
): string[] {
  const held = new Set(mine.map((m) => m.id));
  return theirIds.filter((id) => !held.has(id));
}

// ------------------------------------------------------------
// v0.34.0: tombstones — deletion as a synced fact.
//
// Append-only union merge has no honest way to say "this
// message is gone": a delete that only hides a message on
// one device is fake privacy, because the other device's
// copy syncs it straight back. So deletion is itself a
// record. A TOMBSTONE is an immutable synced record with
// the same identity discipline as a message — its own ID,
// the deleting device's ID, a sequence number from the
// SAME per-device counter its messages draw from, a causal
// pointer, a display-only timestamp — plus the one field
// that is its whole purpose: `targetId`, the message it
// kills. A tombstone carries no content.
//
// The rule is set-shaped, not order-shaped: a tombstone
// wins over ANY copy of its target, whenever the copy
// arrives — before the tombstone, with it, or long after
// (a device that was offline when the deletion happened
// still holds the message, and its late push must not
// resurrect it). Stores therefore keep the tombstone set
// as first-class state: the canonical message view is the
// union merge MINUS every tombstoned target, the physical
// stores remove the target's content, and the have/want
// arithmetic never asks for a tombstoned ID again.
// A tombstoned message is NOT a conflict: no copy of it is
// archived anywhere — archiving deleted content would
// defeat the deletion.

export interface SyncedChatTombstone {
  /** Discriminant — the wire and store lines carry it. */
  kind: "tombstone";
  /** The tombstone's own globally unique ID (UUID). */
  id: string;
  /** The device that performed the deletion. */
  deviceId: string;
  /** Per-device sequence number on the deleting device —
   *  the same counter that device's messages draw from, so
   *  (deviceId, seq) stays unique across both record kinds. */
  seq: number;
  /** Causal pointer: the last record the deleter had seen,
   *  or null when its view was empty. */
  prevId: string | null;
  /** Creation time, milliseconds — DISPLAY ONLY. */
  ts: number;
  /** The message this tombstone deletes. */
  targetId: string;
}

export interface ChatTombstoneConflict {
  id: string;
  kept: SyncedChatTombstone;
  dropped: SyncedChatTombstone;
}

/** Strict shape check for a tombstone arriving from another
 *  device (or read back from a store file) — same discipline
 *  as validateSyncedChatMessage. */
export function validateSyncedChatTombstone(raw: unknown): SyncedChatTombstone | undefined {
  if (!raw || typeof raw !== "object") return undefined;
  const r = raw as Record<string, unknown>;
  if (r.kind !== "tombstone") return undefined;
  if (typeof r.id !== "string" || r.id.length === 0 || r.id.length > 128) return undefined;
  if (typeof r.deviceId !== "string" || r.deviceId.length === 0 || r.deviceId.length > 128) {
    return undefined;
  }
  if (typeof r.seq !== "number" || !Number.isInteger(r.seq) || r.seq < 0) return undefined;
  if (r.prevId !== undefined && r.prevId !== null && typeof r.prevId !== "string") return undefined;
  if (typeof r.prevId === "string" && (r.prevId.length === 0 || r.prevId.length > 128)) {
    return undefined;
  }
  if (typeof r.ts !== "number" || !Number.isFinite(r.ts) || r.ts < 0) return undefined;
  if (typeof r.targetId !== "string" || r.targetId.length === 0 || r.targetId.length > 128) {
    return undefined;
  }
  // A tombstone never targets itself.
  if (r.targetId === r.id) return undefined;
  return {
    kind: "tombstone",
    id: r.id,
    deviceId: r.deviceId,
    seq: r.seq,
    prevId: (r.prevId ?? null) as string | null,
    ts: r.ts,
    targetId: r.targetId,
  };
}

/** Field-by-field identity for tombstone copies. */
export function sameChatTombstone(a: SyncedChatTombstone, b: SyncedChatTombstone): boolean {
  return (
    a.id === b.id &&
    a.deviceId === b.deviceId &&
    a.seq === b.seq &&
    a.prevId === b.prevId &&
    a.ts === b.ts &&
    a.targetId === b.targetId
  );
}

/** The tombstone conflict comparison: negative when `a`
 *  wins. The same field order discipline as messages —
 *  (deviceId, seq, ts, then the payload: targetId, prevId) —
 *  pure value comparison, so every implementation picks the
 *  same winner from the same pair. */
export function compareChatTombstoneCopies(a: SyncedChatTombstone, b: SyncedChatTombstone): number {
  if (a.deviceId !== b.deviceId) return a.deviceId < b.deviceId ? -1 : 1;
  if (a.seq !== b.seq) return a.seq - b.seq;
  if (a.ts !== b.ts) return a.ts - b.ts;
  if (a.targetId !== b.targetId) return a.targetId < b.targetId ? -1 : 1;
  const ap = a.prevId ?? "";
  const bp = b.prevId ?? "";
  if (ap !== bp) return ap < bp ? -1 : 1;
  return 0;
}

/** Deterministic tombstone order: (deviceId, seq, id) —
 *  the sibling order of the message rules, so a store's
 *  tombstone list reads identically on every device. */
function compareTombstones(a: SyncedChatTombstone, b: SyncedChatTombstone): number {
  if (a.deviceId !== b.deviceId) return a.deviceId < b.deviceId ? -1 : 1;
  if (a.seq !== b.seq) return a.seq - b.seq;
  if (a.id !== b.id) return a.id < b.id ? -1 : 1;
  return 0;
}

/**
 * Union merge for tombstones: the union of both sets by ID,
 * in deterministic order. Divergent copies of one tombstone
 * ID resolve by compareChatTombstoneCopies and are reported
 * as conflicts (the caller archives the loser — a tombstone
 * carries no content, so archiving one leaks nothing).
 */
export function mergeChatTombstones(
  local: readonly SyncedChatTombstone[],
  remote: readonly SyncedChatTombstone[],
): { tombstones: SyncedChatTombstone[]; conflicts: ChatTombstoneConflict[] } {
  const byId = new Map<string, SyncedChatTombstone>();
  const conflicts: ChatTombstoneConflict[] = [];
  const fold = (t: SyncedChatTombstone): void => {
    const held = byId.get(t.id);
    if (!held) {
      byId.set(t.id, t);
      return;
    }
    if (sameChatTombstone(held, t)) return;
    const winner = compareChatTombstoneCopies(held, t) <= 0 ? held : t;
    const loser = winner === held ? t : held;
    byId.set(t.id, winner);
    conflicts.push({ id: t.id, kept: winner, dropped: loser });
  };
  for (const t of local) fold(t);
  for (const t of remote) fold(t);
  return { tombstones: [...byId.values()].sort(compareTombstones), conflicts };
}

/** The set of message IDs a tombstone set deletes. */
export function chatTombstoneTargets(
  tombstones: readonly SyncedChatTombstone[],
): Set<string> {
  return new Set(tombstones.map((t) => t.targetId));
}

/**
 * The canonical view with deletion applied: every message
 * whose ID any tombstone names is removed, whatever order
 * the copies arrived in. This is the tombstone-first rule —
 * a target that syncs in AFTER its tombstone is suppressed
 * by the same filter, because the filter reads the set, not
 * the arrival order.
 */
export function applyChatTombstones(
  messages: readonly SyncedChatMessage[],
  tombstones: readonly SyncedChatTombstone[],
): SyncedChatMessage[] {
  if (tombstones.length === 0) return [...messages];
  const targets = chatTombstoneTargets(tombstones);
  return messages.filter((m) => !targets.has(m.id));
}

/** What `mine` holds that a peer listing `theirIds` lacks —
 *  the tombstones one sync push should carry. */
export function chatTombstonesMissingFrom(
  mine: readonly SyncedChatTombstone[],
  theirIds: ReadonlySet<string>,
): SyncedChatTombstone[] {
  return mine.filter((t) => !theirIds.has(t.id));
}

// ------------------------------------------------------------
// v0.91.4: reactions — feedback as a synced fact.
//
// A thumbs-up on a reply is the operator grading the answer;
// it belongs WITH the history, on every device, not in one
// app's local defaults. So a reaction is a third record kind
// under the same identity discipline (own ID, creating
// device, the SAME per-device sequence counter, causal
// pointer, timestamp) plus `targetId` and the `reaction`
// itself. One reaction per message: the current reaction is
// the LATEST reaction record naming the target — latest by
// (ts, deviceId, seq, id), a total order every device
// computes identically from the same set — and an empty
// reaction string is the cleared state (tapping the same
// emote again), recorded rather than deleted so the clear
// syncs like the set did. The vocabulary is a closed list:
// a reaction record can never smuggle arbitrary text into
// the history. Incognito never mints one (nothing is
// recorded there at all), and a reaction on a deleted
// message is inert — its target is gone and nothing renders
// it; the record carries no content to leak.

/** The closed reaction vocabulary, in menu order. */
export const CHAT_REACTIONS = ["👍", "👎", "❤️", "😂", "😮"] as const;

export interface SyncedChatReaction {
  /** Discriminant — the wire and store lines carry it. */
  kind: "reaction";
  /** The reaction record's own globally unique ID (UUID). */
  id: string;
  /** The device where the operator reacted. */
  deviceId: string;
  /** Per-device sequence number — the same counter that
   *  device's messages and tombstones draw from. */
  seq: number;
  /** Causal pointer: the last record the reactor had seen. */
  prevId: string | null;
  /** Creation time, milliseconds. Unlike messages, reaction
   *  ORDER reads this: "latest wins" is the whole rule, and
   *  the (deviceId, seq, id) tail keeps it deterministic
   *  when two clocks agree to the millisecond. */
  ts: number;
  /** The message being reacted to. */
  targetId: string;
  /** One of CHAT_REACTIONS, or "" — the cleared state. */
  reaction: string;
}

export interface ChatReactionConflict {
  id: string;
  kept: SyncedChatReaction;
  dropped: SyncedChatReaction;
}

/** Strict shape check for a reaction arriving from another
 *  device (or read back from a store file) — same discipline
 *  as the other kinds, plus the closed vocabulary. */
export function validateSyncedChatReaction(raw: unknown): SyncedChatReaction | undefined {
  if (!raw || typeof raw !== "object") return undefined;
  const r = raw as Record<string, unknown>;
  if (r.kind !== "reaction") return undefined;
  if (typeof r.id !== "string" || r.id.length === 0 || r.id.length > 128) return undefined;
  if (typeof r.deviceId !== "string" || r.deviceId.length === 0 || r.deviceId.length > 128) {
    return undefined;
  }
  if (typeof r.seq !== "number" || !Number.isInteger(r.seq) || r.seq < 0) return undefined;
  if (r.prevId !== undefined && r.prevId !== null && typeof r.prevId !== "string") return undefined;
  if (typeof r.prevId === "string" && (r.prevId.length === 0 || r.prevId.length > 128)) {
    return undefined;
  }
  if (typeof r.ts !== "number" || !Number.isFinite(r.ts) || r.ts < 0) return undefined;
  if (typeof r.targetId !== "string" || r.targetId.length === 0 || r.targetId.length > 128) {
    return undefined;
  }
  if (r.targetId === r.id) return undefined;
  if (typeof r.reaction !== "string") return undefined;
  if (r.reaction !== "" && !(CHAT_REACTIONS as readonly string[]).includes(r.reaction)) {
    return undefined;
  }
  return {
    kind: "reaction",
    id: r.id,
    deviceId: r.deviceId,
    seq: r.seq,
    prevId: (r.prevId ?? null) as string | null,
    ts: r.ts,
    targetId: r.targetId,
    reaction: r.reaction,
  };
}

/** Field-by-field identity for reaction copies. */
export function sameChatReaction(a: SyncedChatReaction, b: SyncedChatReaction): boolean {
  return (
    a.id === b.id &&
    a.deviceId === b.deviceId &&
    a.seq === b.seq &&
    a.prevId === b.prevId &&
    a.ts === b.ts &&
    a.targetId === b.targetId &&
    a.reaction === b.reaction
  );
}

/** The reaction conflict comparison: negative when `a` wins
 *  — (deviceId, seq, ts, targetId, reaction, prevId), the
 *  tombstone rule's field order with the payload in place. */
export function compareChatReactionCopies(a: SyncedChatReaction, b: SyncedChatReaction): number {
  if (a.deviceId !== b.deviceId) return a.deviceId < b.deviceId ? -1 : 1;
  if (a.seq !== b.seq) return a.seq - b.seq;
  if (a.ts !== b.ts) return a.ts - b.ts;
  if (a.targetId !== b.targetId) return a.targetId < b.targetId ? -1 : 1;
  if (a.reaction !== b.reaction) return a.reaction < b.reaction ? -1 : 1;
  const ap = a.prevId ?? "";
  const bp = b.prevId ?? "";
  if (ap !== bp) return ap < bp ? -1 : 1;
  return 0;
}

/** Deterministic reaction order: (deviceId, seq, id). */
function compareReactions(a: SyncedChatReaction, b: SyncedChatReaction): number {
  if (a.deviceId !== b.deviceId) return a.deviceId < b.deviceId ? -1 : 1;
  if (a.seq !== b.seq) return a.seq - b.seq;
  if (a.id !== b.id) return a.id < b.id ? -1 : 1;
  return 0;
}

/** Union merge for reactions: by ID, deterministic order,
 *  divergent copies resolved and reported like tombstones. */
export function mergeChatReactions(
  local: readonly SyncedChatReaction[],
  remote: readonly SyncedChatReaction[],
): { reactions: SyncedChatReaction[]; conflicts: ChatReactionConflict[] } {
  const byId = new Map<string, SyncedChatReaction>();
  const conflicts: ChatReactionConflict[] = [];
  const fold = (r: SyncedChatReaction): void => {
    const held = byId.get(r.id);
    if (!held) {
      byId.set(r.id, r);
      return;
    }
    if (sameChatReaction(held, r)) return;
    const winner = compareChatReactionCopies(held, r) <= 0 ? held : r;
    const loser = winner === held ? r : held;
    byId.set(r.id, winner);
    conflicts.push({ id: r.id, kept: winner, dropped: loser });
  };
  for (const r of local) fold(r);
  for (const r of remote) fold(r);
  return { reactions: [...byId.values()].sort(compareReactions), conflicts };
}

/** The standing reaction per message: the latest record
 *  naming each target, latest by (ts, deviceId, seq, id).
 *  A cleared latest ("") leaves no entry — the message
 *  simply wears no reaction. */
export function currentChatReactions(
  reactions: readonly SyncedChatReaction[],
): Map<string, string> {
  const latest = new Map<string, SyncedChatReaction>();
  for (const r of reactions) {
    const held = latest.get(r.targetId);
    if (
      !held ||
      r.ts > held.ts ||
      (r.ts === held.ts &&
        (r.deviceId > held.deviceId ||
          (r.deviceId === held.deviceId &&
            (r.seq > held.seq || (r.seq === held.seq && r.id > held.id)))))
    ) {
      latest.set(r.targetId, r);
    }
  }
  const out = new Map<string, string>();
  for (const [targetId, r] of latest) {
    if (r.reaction !== "") out.set(targetId, r.reaction);
  }
  return out;
}

/** What `mine` holds that a peer listing `theirIds` lacks. */
export function chatReactionsMissingFrom(
  mine: readonly SyncedChatReaction[],
  theirIds: ReadonlySet<string>,
): SyncedChatReaction[] {
  return mine.filter((r) => !theirIds.has(r.id));
}
