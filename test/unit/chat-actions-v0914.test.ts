/**
 * v0.91.4: chat jump-to-bottom + message actions/reactions.
 *
 * A long main chat gets a floating arrow back to the latest
 * (badged with what arrived while reading history; arrivals
 * no longer yank the scroll), and every message gets the
 * actions a chat owes it: Reply (quoted over the composer,
 * into the sent text), Copy, Share, and React — thumbs
 * up/down, heart, laugh, wow, one per message, tap again to
 * clear. Selecting part of a message was already real on
 * both platforms (selectable bubble text), so no menu row
 * pretends to it.
 *
 * A reaction is FEEDBACK IN THE HISTORY, not app-local
 * state: a third synced record kind beside messages and
 * tombstones (closed vocabulary, "" = cleared, latest
 * record per target wins), so a grade on the phone wears on
 * the Mac and the reverse. Incognito mints none — nothing
 * is recorded there at all.
 *
 * Behavior-tested here: the shared reaction rules
 * (validate / merge / current), the core store (mint,
 * history attachment, clear, refusals, sync both ways,
 * backward compatibility with a pre-reaction file).
 * Swift is text-pinned (the local suite does not compile
 * Swift; the app build/archive is that gate).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { randomUUID } from "node:crypto";
import type { SyncedChatReaction } from "../../packages/shared/src/index.js";
import {
  CHAT_REACTIONS,
  currentChatReactions,
  mergeChatReactions,
  validateSyncedChatReaction,
} from "../../packages/shared/src/index.js";
import {
  PANEL_CHAT_CONVERSATION,
  PanelChatAdapter,
} from "../../packages/control-plane/src/panel-chat.js";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const iosChat = read("apps/ios/App/ChatView.swift");
const iosStore = read("apps/ios/App/ChatHistoryStore.swift");
const iosClient = read("apps/ios/Shared/GUSClient.swift");
const iosCall = read("apps/ios/App/CallView.swift");
const macChat = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const macModel = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");
const macClient = read("hosts/mac-app/Sources/GusApp/PanelClient.swift");

function freshDir(): string {
  return mkdtempSync(join(tmpdir(), "gus-chatactions-"));
}

async function startedAdapter(dir: string): Promise<PanelChatAdapter> {
  const adapter = new PanelChatAdapter(dir);
  await adapter.start(() => {});
  return adapter;
}

function reaction(over: Partial<SyncedChatReaction> = {}): SyncedChatReaction {
  return {
    kind: "reaction",
    id: randomUUID(),
    deviceId: "phone-device",
    seq: 1,
    prevId: null,
    ts: 1000,
    targetId: "target-1",
    reaction: "👍",
    ...over,
  };
}

// ------------------------------------------------------------ shared rules

test("reactions: the vocabulary is closed — arbitrary text never validates", () => {
  assert.deepEqual([...CHAT_REACTIONS], ["👍", "👎", "❤️", "😂", "😮"]);
  for (const emote of CHAT_REACTIONS) {
    assert.ok(validateSyncedChatReaction(reaction({ reaction: emote })), emote);
  }
  // "" is the cleared state, a real record.
  assert.ok(validateSyncedChatReaction(reaction({ reaction: "" })));
  assert.equal(validateSyncedChatReaction(reaction({ reaction: "🔥" })), undefined);
  assert.equal(validateSyncedChatReaction(reaction({ reaction: "great job" })), undefined);
  assert.equal(
    validateSyncedChatReaction({ ...reaction(), kind: "tombstone" }),
    undefined,
  );
  const self = reaction();
  assert.equal(
    validateSyncedChatReaction({ ...self, targetId: self.id }),
    undefined,
  );
});

test("reactions: latest record per target wins; cleared leaves no entry", () => {
  const older = reaction({ ts: 1000, reaction: "👍" });
  const newer = reaction({ ts: 2000, reaction: "❤️", seq: 2 });
  assert.equal(currentChatReactions([older, newer]).get("target-1"), "❤️");
  assert.equal(currentChatReactions([newer, older]).get("target-1"), "❤️");
  const cleared = reaction({ ts: 3000, reaction: "", seq: 3 });
  assert.equal(currentChatReactions([older, newer, cleared]).has("target-1"), false);
  // Same-millisecond tie: (deviceId, seq, id) decides, the
  // same on every device holding the same set.
  const a = reaction({ ts: 1000, deviceId: "aaa", seq: 9, reaction: "👍" });
  const b = reaction({ ts: 1000, deviceId: "bbb", seq: 1, reaction: "👎" });
  assert.equal(currentChatReactions([a, b]).get("target-1"), "👎");
  assert.equal(currentChatReactions([b, a]).get("target-1"), "👎");
});

test("reactions: union merge dedupes by ID and reports divergent copies", () => {
  const one = reaction();
  const merged = mergeChatReactions([one], [{ ...one }]);
  assert.equal(merged.reactions.length, 1);
  assert.equal(merged.conflicts.length, 0);
  const divergent = { ...one, reaction: "👎" };
  const conflicted = mergeChatReactions([one], [divergent]);
  assert.equal(conflicted.reactions.length, 1);
  assert.equal(conflicted.conflicts.length, 1);
  assert.equal(conflicted.conflicts[0].id, one.id);
});

// ------------------------------------------------------------ core store

test("core: reactToMessage mints a synced record; history wears it; clear removes it", async () => {
  const dir = freshDir();
  const adapter = await startedAdapter(dir);
  adapter.submit("how was that?");
  await adapter.send({
    conversationId: PANEL_CHAT_CONVERSATION,
    text: "the answer",
  } as never);
  const answer = adapter.syncMessages()[1];

  const set = adapter.reactToMessage(answer.id, "👍");
  assert.equal(set.ok, true);
  const history = adapter.history();
  assert.equal(history[1].reaction, "👍");
  assert.equal(history[0].reaction, undefined);
  // The record is in the file, content-free, kind-tagged.
  const lines = readFileSync(join(dir, "chat.jsonl"), "utf8")
    .split("\n")
    .filter((l) => l.trim())
    .map((l) => JSON.parse(l) as Record<string, unknown>);
  const filed = lines.filter((l) => l.kind === "reaction");
  assert.equal(filed.length, 1);
  assert.equal(filed[0].targetId, answer.id);
  assert.equal(filed[0].deviceId, adapter.syncDeviceId());

  // Changing your mind is a new record; latest wins.
  assert.equal(adapter.reactToMessage(answer.id, "😂").ok, true);
  assert.equal(adapter.history()[1].reaction, "😂");
  // Clearing is a record too, so the clear syncs.
  assert.equal(adapter.reactToMessage(answer.id, "").ok, true);
  assert.equal(adapter.history()[1].reaction, undefined);
  assert.equal(adapter.syncReactions().length, 3);
});

test("core: refusals — unknown emote and unknown/deleted target record nothing", async () => {
  const dir = freshDir();
  const adapter = await startedAdapter(dir);
  adapter.submit("words");
  const target = adapter.syncMessages()[0];
  assert.equal(adapter.reactToMessage(target.id, "🔥").ok, false);
  assert.equal(adapter.reactToMessage(randomUUID(), "👍").ok, false);
  assert.equal(adapter.reactToMessage("", "👍").ok, false);
  adapter.deleteMessage(target.id);
  assert.equal(adapter.reactToMessage(target.id, "👍").ok, false);
  assert.equal(adapter.syncReactions().length, 0);
});

test("core: reactions sync both ways through the exchange", async () => {
  const dir = freshDir();
  const adapter = await startedAdapter(dir);
  adapter.submit("grade me");
  const target = adapter.syncMessages()[0];

  // Phone pushes a grade; the core files it and history wears it.
  const phoneGrade = reaction({ targetId: target.id, reaction: "❤️" });
  const first = adapter.syncExchange({
    deviceId: "phone-device",
    haveIds: [target.id, phoneGrade.id],
    reactions: [phoneGrade],
  });
  assert.equal(adapter.history()[0].reaction, "❤️");
  assert.equal(first.missingReactions.length, 0);

  // A peer without it is offered it; wantIds asks for the
  // peer's own reaction records the core lacks.
  const peerGrade = reaction({ targetId: target.id, reaction: "👎", ts: 5000 });
  const second = adapter.syncExchange({
    deviceId: "phone-device",
    haveIds: [target.id, peerGrade.id],
  });
  assert.deepEqual(
    second.missingReactions.map((r) => r.id),
    [phoneGrade.id],
  );
  assert.ok(second.wantIds.includes(peerGrade.id));

  // The pushed newer grade wins on the core too.
  adapter.syncExchange({
    deviceId: "phone-device",
    haveIds: [target.id, phoneGrade.id, peerGrade.id],
    reactions: [peerGrade],
  });
  assert.equal(adapter.history()[0].reaction, "👎");
});

test("core: a pre-reaction history file reads exactly as before (backward compatible)", async () => {
  const dir = freshDir();
  const legacy = [
    { conversationId: PANEL_CHAT_CONVERSATION, ts: 1000, direction: "in", text: "old words" },
    { conversationId: PANEL_CHAT_CONVERSATION, ts: 1001, direction: "out", text: "old answer" },
  ];
  writeFileSync(
    join(dir, "chat.jsonl"),
    legacy.map((l) => JSON.stringify(l)).join("\n") + "\n",
  );
  const adapter = await startedAdapter(dir);
  const history = adapter.history();
  assert.equal(history.length, 2);
  assert.equal(history[0].reaction, undefined);
  // And a reaction line beside messages never renders as one.
  assert.equal(adapter.reactToMessage(history[1].id!, "👍").ok, true);
  assert.equal(adapter.history().length, 2);
  assert.equal(adapter.syncMessages().length, 2);
  // A fresh adapter over the same file (restart) keeps the grade.
  const restarted = await startedAdapter(dir);
  assert.equal(restarted.history()[1].reaction, "👍");
});

// ------------------------------------------------------------ iPhone pins

test("iPhone: jump arrow appears scrolled up, badges arrivals, own send still lands", () => {
  assert.match(iosChat, /ChatBottomFrameKey/);
  assert.match(iosChat, /chatAtBottom/);
  assert.match(iosChat, /chatUnseenCount \+= newCount - oldCount/);
  assert.match(iosChat, /last\.role == \.user/);
  assert.match(iosChat, /Jump to the latest message/);
  assert.match(iosChat, /\.id\("chat-bottom"\)/);
});

test("iPhone: long-press menu — Reply, React, Copy, Share, pin and delete kept", () => {
  assert.match(iosChat, /Label\("Reply", systemImage: "arrowshape\.turn\.up\.left"\)/);
  assert.match(iosChat, /Label\("React", systemImage: "face\.smiling"\)/);
  assert.match(iosChat, /SyncedChatReaction\.vocabulary/);
  assert.match(iosChat, /Label\("Copy", systemImage: "doc\.on\.doc"\)/);
  assert.match(iosChat, /Label\("Share", systemImage: "square\.and\.arrow\.up"\)/);
  assert.match(iosChat, /Label\("Pin this task", systemImage: "pin\.fill"\)/);
  // Selectable text was already the select-part path.
  assert.match(iosChat, /\.textSelection\(\.enabled\)/);
  // Reaction badge on the bubble.
  assert.match(iosChat, /Your reaction:/);
});

test("iPhone: reactions are store records — incognito and session turns never mint one", () => {
  assert.match(iosStore, /struct SyncedChatReaction/);
  assert.match(iosStore, /static let vocabulary = \["👍", "👎", "❤️", "😂", "😮"\]/);
  assert.match(iosStore, /func reactLocal/);
  assert.match(iosStore, /currentReactions/);
  // The menu gate and the model gate both refuse incognito.
  assert.match(iosChat, /isRecordBacked\(message\), !incognitoMode\.isOn/);
  assert.match(iosChat, /guard !incognito, isRecordBacked\(message\) else \{ return \}/);
  // Toggle: same emote again clears.
  assert.match(iosChat, /reactions\[message\.id\] == emote \? "" : emote/);
  // Sync carries them both ways.
  assert.match(iosClient, /struct ChatSyncReaction/);
  assert.match(iosClient, /missingReactions/);
  assert.match(iosChat, /wantedReactions/);
});

test("iPhone: reply quotes over the composer and into the sent text", () => {
  assert.match(iosChat, /func beginReply/);
  assert.match(iosChat, /↩ Replying to:/);
  assert.match(iosChat, /Cancel reply/);
});

// ------------------------------------------------------------ Mac pins

test("Mac: jump arrow, badge, own-send force-scroll", () => {
  assert.match(macChat, /ChatBottomFrameKey/);
  assert.match(macChat, /chatUnseenCount \+= newCount - oldCount/);
  assert.match(macChat, /chatForceScroll/);
  assert.match(macChat, /Jump to the latest message/);
});

test("Mac: context menu — Reply, React, Copy, Share, pin kept; badge on bubble", () => {
  assert.match(macChat, /Label\("Reply", systemImage: "arrowshape\.turn\.up\.left"\)/);
  assert.match(macChat, /Label\("React", systemImage: "face\.smiling"\)/);
  assert.match(macChat, /DesktopModel\.chatReactions/);
  assert.match(macChat, /Label\("Copy", systemImage: "doc\.on\.doc"\)/);
  assert.match(macChat, /Label\("Share", systemImage: "square\.and\.arrow\.up"\)/);
  assert.match(macChat, /Label\("Pin to a watch task", systemImage: "pin\.fill"\)/);
  assert.match(macChat, /\.textSelection\(\.enabled\)/);
  assert.match(macChat, /Your reaction:/);
  // The wire carries identity + standing reaction, optional
  // so an older core still decodes.
  assert.match(macClient, /var id: String\?/);
  assert.match(macClient, /var reaction: String\?/);
});

test("Mac: react posts to the core (toggle clears), copy/share use platform paths", () => {
  assert.match(macModel, /static let chatReactions = \["👍", "👎", "❤️", "😂", "😮"\]/);
  assert.match(macModel, /message\.reaction == emote \? "" : emote/);
  assert.match(macModel, /"\/api\/chat\/react"/);
  assert.match(macModel, /NSPasteboard\.general/);
  assert.match(macModel, /NSSharingServicePicker\(items: items\)/);
  assert.match(macModel, /↩ Replying to:/);
  assert.match(macChat, /Cancel reply/);
});

test("the call transcript's long-press pin is untouched", () => {
  assert.match(iosCall, /Label\("Pin to a watch task", systemImage: "pin\.fill"\)/);
  assert.match(iosCall, /call\.pinVisionTask\(text, transcript: nil\)/);
});

test("help registry explains the arrow, actions, reactions, and select-part path", () => {
  const chat = HELP_ENTRIES.find((e) => e.id === "panel-chat");
  assert.ok(chat);
  assert.match(chat.body, /v0\.91\.4/);
  assert.match(chat.body, /floating arrow/);
  assert.match(chat.body, /Reply/);
  assert.match(chat.body, /React — thumbs up, thumbs down, heart, laugh, or wow/);
  assert.match(chat.body, /select the words directly/);
  assert.match(chat.body, /never recorded in incognito/);
});
