/**
 * v0.92.2: the wrist communicator.
 *
 * Glenn saw Muse's updated watch app — full-screen
 * avatar, call/chat/mic buttons, dictation — and said
 * "as identical as possible and try to kick it up a
 * notch". The notch: the whole persona shelf on a swipe,
 * Shield receipts on every wrist exchange, and a display
 * board (name tag / message / captions) Muse doesn't
 * have. The Watch holds no brain: utterances ride
 * WatchConnectivity to the iPhone's Shield gate and
 * persona brain route; replies ride back to be shown
 * and spoken. No new cloud path.
 *
 * Swift is text-pinned (the local suite does not compile
 * Swift; Glenn's archive is that gate).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

/** PNG/JPEG size helpers for the portrait masters. */
function jpegSize(bytes: Buffer): { width: number; height: number } {
  let i = 2;
  while (i < bytes.length - 9) {
    assert.equal(bytes[i], 0xff, "JPEG marker");
    const marker = bytes[i + 1];
    const length = bytes.readUInt16BE(i + 2);
    if (marker === 0xc0 || marker === 0xc2) {
      return { height: bytes.readUInt16BE(i + 5), width: bytes.readUInt16BE(i + 7) };
    }
    i += 2 + length;
  }
  throw new Error("no JPEG SOF marker");
}

test("communicator home: full-screen avatar, Call/Chat/Mic, shelf swipe", () => {
  const view = read("apps/ios/Watch/WatchCommunicatorView.swift");
  // Muse-pattern buttons, GUS labels.
  assert.match(view, /systemName: "phone\.fill", tint: \.green, label: "Call"/);
  assert.match(view, /systemName: "bubble\.left\.fill", tint: \.blue, label: "Chat"/);
  assert.match(view, /model\.muted \? "mic\.slash\.fill" : "mic\.fill"/); // Mute toggle since v0.92.12
  assert.match(view, /systemName: "phone\.down\.fill", tint: \.red, label: "End call"/);
  // Avatar fills the screen; pulse while speaking.
  assert.match(view, /Image\(persona\.faceImageName\)/);
  assert.match(view, /aspectRatio\(contentMode: \.fill\)/); // centered fill since v0.92.11
  assert.match(view, /pulse \? 1\.04 : 1\.0/);
  // The notch: swipe switches personas along the shelf.
  assert.match(view, /model\.stepPersona\(by: 1, in: shelf, snapshot: snapshot\)/);
  assert.match(view, /model\.stepPersona\(by: -1, in: shelf, snapshot: snapshot\)/);
  // Dictation is the system's own text input sheet.
  assert.match(view, /TextField\("Say it…", text: \$draft\)/);
  assert.match(view, /Button\("Cancel"\)/);
  assert.match(view, /Button\("Send"\) \{ submitDraft\(\) \}/);
});

test("communicator model: utterance message, speech, haptics, call loop", () => {
  const model = read("apps/ios/Watch/WatchCommunicatorModel.swift");
  // Honest phase labels.
  for (const label of ["Listening…", "Thinking…", "Speaking…"]) {
    assert.ok(model.includes(label), label);
  }
  // Live message to the phone under the shared key.
  assert.match(model, /WatchLink\.utteranceKey: \["text": text, "personaID": persona\.id,/);
  assert.match(model, /session\.sendMessage\(message, replyHandler:/);
  // Plain-words unreachable error, no silent queue.
  assert.match(model, /iPhone unreachable — open GUS on iPhone\./);
  // Reply spoken on the wrist, haptic on arrival.
  assert.match(model, /AVSpeechSynthesizer\(\)/);
  assert.match(model, /synthesizer\.speak\(utterance\)/);
  assert.match(model, /WKInterfaceDevice\.current\(\)\.play\(\.success\)/);
  // Call loop: speech ending resumes listening
  // (streaming since v0.92.4, dictation fallback).
  assert.match(model, /beginListening\(\)/);
  // Kept state persists in the app group.
  assert.match(model, /UserDefaults\(suiteName: WatchLink\.appGroup\)/);
  assert.match(model, /WatchLink\.turnsDefaultsKey/);
  assert.match(model, /WatchLink\.displayBoardDefaultsKey/);
  assert.match(model, /WatchLink\.personaPickDefaultsKey/);
});

test("chat page and display board: turns, name tag, message, captions", () => {
  const view = read("apps/ios/Watch/WatchCommunicatorView.swift");
  assert.match(view, /struct WatchChatView: View/);
  assert.match(view, /No wrist chats yet/);
  assert.match(view, /struct WatchDisplayBoardView: View/);
  for (const mode of ['case nameTag = "Name"', 'case message = "Message"', 'case captions = "Captions"']) {
    assert.ok(view.includes(mode), mode);
  }
  // Captions are the last reply, big.
  assert.match(view, /model\.turns\.last\?\.replyText \?\? "Captions appear after a reply"/);
  // Board edits dictate on the wrist too.
  assert.match(view, /model\.setBoard\(nameTag: text\)/);
  assert.match(view, /model\.setBoard\(message: text\)/);
});

test("root pages and complication deep link land ready to talk", () => {
  const app = read("apps/ios/Watch/GUSWatchApp.swift");
  assert.match(app, /WatchCommunicatorView\(/);
  assert.match(app, /WatchChatView\(model: communicator\)/);
  assert.match(app, /WatchDisplayBoardView\(\s*\n\s*model: communicator,/); // board tap-to-talk since v0.92.12
  assert.match(app, /WatchRootView\(model: snapshotModel, communicator: communicator\)/);
  assert.match(app, /\.tabViewStyle\(\.verticalPage\)/);
  // Talk to Gus opens dictation; status lands on status.
  assert.match(app, /case "talk":\n                    page = 0/); assert.ok(!app.includes("communicator.needsDictation = true"));
  assert.match(app, /case "status":\n                    page = 3/);
  // Approvals/status page survives as the last page.
  const status = read("apps/ios/Watch/WatchRootView.swift");
  assert.match(status, /Approvals —/);
  assert.match(status, /@ObservedObject var model: WatchSnapshotModel/);
});

test("shared vocabulary: utterance key, persona, turn, board, snapshot shelf", () => {
  const shared = read("apps/ios/WatchShared/WatchCommunicator.swift");
  assert.match(shared, /static let utteranceKey = "gusWatchUtterance"/);
  assert.match(shared, /struct WatchPersona: Codable, Identifiable, Sendable/);
  assert.match(shared, /struct WatchTurn: Codable, Identifiable, Sendable/);
  assert.match(shared, /struct WatchDisplayBoard: Codable, Sendable/);
  assert.match(shared, /static let fallbackShelf/);
  const snapshot = read("apps/ios/WatchShared/WatchSnapshot.swift");
  assert.match(snapshot, /let personas: \[WatchPersona\]/);
  assert.match(snapshot, /let activePersonaID: String\?/);
  assert.match(snapshot, /let boardName: String/);
  assert.match(snapshot, /let boardMessage: String/);
  // Older snapshots still decode (tolerant fields).
  assert.match(snapshot, /personas = try c\.decodeIfPresent\(\[WatchPersona\]\.self, forKey: \.personas\) \?\? \[\]/);
  // The builder publishes the arranged shelf + board words.
  const builder = read("apps/ios/App/WatchSnapshotBuilder.swift");
  assert.match(builder, /PersonaShelf\.shared\.visibleShelf\.map/);
  assert.match(builder, /activePersonaID: LocalBrain\.activeStarter\?\.id/);
  assert.match(builder, /forKey: "gus\.watch\.boardName"/);
  assert.match(builder, /forKey: "gus\.watch\.boardMessage"/);
});

test("iPhone handler: Shield in/out with receipts, persona brain route, no cloud", () => {
  const handler = read("apps/ios/App/WatchCommunicatorHandler.swift");
  // Shield gate before dispatch, receipt either way.
  assert.match(handler, /ShieldScanner\.scan\(trimmed, posture: ShieldSettings\.posture\)/);
  assert.match(handler, /record\(scan, direction: \.user, incognito: incognito\)/);
  assert.match(handler, /Shield stopped that — it matched/);
  assert.match(handler, /Shield held that for your OK/);
  // Shield out before the wrist hears it.
  assert.match(handler, /ShieldScanner\.scan\(reply, posture: ShieldSettings\.posture\)/);
  assert.match(handler, /record\(scan, direction: \.assistant, incognito: incognito\)/);
  assert.match(handler, /I stopped part of that reply/);
  // Persona picked on the wrist, composed without moving
  // the phone's pick; brain resolved for that persona.
  assert.match(handler, /LocalBrain\.starter\(id: personaID\)/);
  assert.match(handler, /LocalBrain\.composedPrompt\(\$0\.effectivePrompt, personaID: \$0\.id\)/);
  assert.match(handler, /loadWithFallback\(/); // v0.100.39: fallback loader, no resolved gate
  // Mode picker decides on-device vs Core; incognito
  // stays on-device and unrecorded, ephemeral receipts.
  assert.match(handler, /CallMode\.preferred == \.core, !incognito/);
  assert.match(handler, /recordEphemeral\(scan, direction: direction\)/);
  // History joins the one conversation; Core replies are
  // not double-recorded.
  assert.match(handler, /store\.appendLocal\(direction: "in", text: trimmed\)/);
  assert.match(handler, /replyAlreadyRecorded/);
  // Core transport cap honored in the chat's own words.
  assert.match(handler, /PersonaContextTransport\.maxBytes/);
  // Bridge routes utterances beside approvals.
  const bridge = read("apps/ios/App/WatchBridge.swift");
  assert.match(bridge, /message\[WatchLink\.utteranceKey\]/);
  assert.match(bridge, /message\[WatchLink\.resolutionKey\]/);
});

test("watch portraits: downscaled masters in the Watch catalog, decoded at build", () => {
  const faces = [
    "Avatar", "AvatarGirl", "AvatarSanta", "AvatarShield", "AvatarDoctor",
    "AvatarTherapist", "AvatarPriest", "AvatarDebbie", "AvatarNicole", "AvatarDevil",
  ];
  for (const face of faces) {
    const dir = `apps/ios/Watch/Assets.xcassets/${face}.imageset`;
    assert.ok(existsSync(join(root, `${dir}/Contents.json`)), dir);
    const b64 = `${dir}/${face}.jpg.b64`;
    assert.ok(existsSync(join(root, b64)), b64);
    const size = jpegSize(Buffer.from(read(b64), "base64"));
    assert.equal(size.width, 416, `${face}: wrist-sized`);
    assert.equal(size.height, 416, `${face}: square`);
  }
  assert.match(
    read("hosts/ios-app/build-ipa.sh"),
    /Watch\/Assets\.xcassets\/Avatar\*\.imageset\/\*\.jpg\.b64/,
  );
  assert.match(read(".gitignore"), /apps\/ios\/Watch\/Assets\.xcassets\/Avatar\*\.imageset\/\*\.jpg/);
});

test("copy: Settings board fields, footer, help entry, Mac parity", () => {
  const section = read("apps/ios/App/WatchFaceView.swift");
  assert.match(section, /@AppStorage\("gus\.watch\.boardName"\)/);
  assert.match(section, /@AppStorage\("gus\.watch\.boardMessage"\)/);
  assert.match(section, /Display board — name tag/);
  assert.match(section, /The communicator: open GUS on the Watch/);
  assert.match(section, /pass the Shield gate with a receipt/);
  const entry = HELP_ENTRIES.find((e) => e.id === "watch-communicator");
  assert.ok(entry, "watch-communicator help entry");
  assert.match(entry!.body, /Swipe left or right on the avatar to switch personas/);
  assert.match(entry!.body, /display board/);
  assert.match(entry!.body, /Nothing goes to a cloud/);
  const mac = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
  assert.match(mac, /GUS is now a communicator: full-screen persona, Call \/ Chat \/ Mic/);
});

test("version 0.100.21 in every spot (bumped)", () => {
  assert.match(read("package.json"), /"version": "0\.100\.59"/);
  assert.equal((read("site-facts.json").match(/0\.100\.59/g) ?? []).length, 2);
  assert.match(read("packages/shared/src/version.ts"), /GUS_VERSION = "0\.100\.59"/);
  const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal((pbxproj.match(/MARKETING_VERSION = 0\.100\.59;/g) ?? []).length, 8);
  assert.doesNotMatch(pbxproj, /MARKETING_VERSION = 0\.92\.2;/);
});
