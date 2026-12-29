/**
 * v0.50.0: the call-screen + navigation cleanup pins
 * (Glenn's direction, 2026-11-28 — roadmap items 25–31).
 *
 * What is pinned here:
 *  - The call-state controls live at the TOP of the call
 *    screen: topControlsRow renders in callContent BEFORE
 *    the header (so the Live Vision header layout can
 *    never move Mute or End), and the old six-circle
 *    callControlsRow is gone.
 *  - Speaker is the ONE audio control: a Menu whose
 *    primary action toggles speaker ↔ earpiece through
 *    CallSession.setSpeaker, whose menu carries the
 *    Earpiece pick and the audio-devices sheet door; the
 *    separate Devices control no longer exists as a dock
 *    or row button. CallSession verifies the route after
 *    a tap (verifySelectedRoute) — the fix for Glenn's
 *    "tapping Speaker doesn't drop to earpiece" report.
 *  - The bottom dock is exactly two CallControlButtons:
 *    "Analyze Photo" and "Live Vision" (the plain-language
 *    renames of Camera and Watch — the old titles are
 *    gone from the call screen).
 *  - The tab bar is three roots — Chat, Shield (CENTER),
 *    Personas — and Activity lives in the Shield hub as
 *    ActivityFeedView behind the hub's section switch.
 *  - Chat's hamburger opens a slide-out drawer: New Chat,
 *    the conversation list, and the Settings cog BELOW
 *    the conversations (the Muse arrangement).
 *  - The mode switch is shallow: a segmented On-device /
 *    Core picker in Chat's header writing the one
 *    CallMode.preferred through ChatModel.setMode, and a
 *    mode menu on the call screen writing the same
 *    preference. No parallel mode state anywhere.
 *  - Settings is grouped under its five named headers;
 *    the old one-long-scroll headers are gone.
 *  - Item 26: a photo entry with no photo (a system
 *    notice) renders under "GUS", never "You"; a real
 *    photo entry keeps "You".
 *
 * v0.50.1 (field failure, 2026-11-28): the top row
 * rendered UNDER the status bar on the start-in-call
 * cold-launch path — End untappable, the "Call" nav title
 * colliding with the Mute label. CallView hides its
 * navigation bar outright (no title exists to collide),
 * the three controls live in ONE floating capsule
 * (material Capsule, first element of callContent), and
 * the pre-call Done toolbar item is a floating pill in
 * the same language. The topControlsRow slice below now
 * ends at donePillRow, which sits between it and
 * speakerControl.
 *
 * v0.52.1 (field failure, 2026-11-28, Glenn's
 * screenshot): the capsule STILL landed centered on the
 * status bar — v0.50.1 had trusted the container to
 * apply its safe-area inset to the content, and the
 * start-in-call cover never does. The capsule's top
 * spacing is now an owned clearance: body reads
 * proxy.safeAreaInsets.top in a GeometryReader, floors
 * it at 59, adds 8, and passes it down as topClearance;
 * the rows pad by exactly that. The owned-inset pins
 * live in ios-call-top-clearance.test.ts; the pin below
 * that asserted the old fixed .padding(.top, 8) now
 * asserts the clearance instead.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const callView = read("apps/ios/App/CallView.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const chatView = read("apps/ios/App/ChatView.swift");
const rootView = read("apps/ios/App/RootView.swift");
const hub = read("apps/ios/App/ShieldHubView.swift");
const activity = read("apps/ios/App/ActivityView.swift");
const settings = read("apps/ios/App/SettingsView.swift");

/** One named section of a Swift file, sliced from its
 * declaration to the next section's declaration. */
function section(src: string, startMarker: string, endMarker: string): string {
  const start = src.indexOf(startMarker);
  assert.ok(start >= 0, `${startMarker} not found`);
  const end = src.indexOf(endMarker, start);
  assert.ok(end > start, `${endMarker} not found after ${startMarker}`);
  return src.slice(start, end);
}

test("call screen: the call-state controls sit at the top, above the header", () => {
  const content = section(callView, "private func callContent", "private var headerSection");
  const topAt = content.indexOf("topControlsRow");
  // The bare view reference, not the word in callContent's
  // own comment ("outside headerSection").
  const headerAt = content.indexOf("\n            headerSection");
  assert.ok(topAt >= 0, "callContent renders the top controls");
  assert.ok(topAt < headerAt, "the top controls render BEFORE the header — Live Vision's header layout can't move them");
  assert.ok(content.includes("if inCall"), "the top row exists only while a call is live");

  const top = section(callView, "private func topControlsRow", "private func donePillRow");
  assert.ok(top.includes('title: call.isMuted ? "Muted" : "Mute"'), "Mute is in the top row");
  assert.ok(top.includes('title: "End"'), "End is in the top row");
  assert.ok(top.includes("{ call.endCall(); dismiss() }"), "End hangs up and dismisses, as before");
  assert.ok(!callView.includes("private var callControlsRow"),
    "the six-circle row is gone — no second home for these controls");
});

test("call screen: the top controls float in a capsule under an owned clearance, no nav bar (v0.50.1, v0.52.1)", () => {
  // The navigation bar is hidden and its title is gone —
  // there is nothing left to render over the controls or
  // collide with their labels.
  assert.ok(callView.includes(".toolbar(.hidden, for: .navigationBar)"),
    "CallView hides its navigation bar");
  assert.ok(!callView.includes('.navigationTitle("Call")'),
    "the inline Call title no longer exists");
  // v0.82.0: the pin-a-task sheet carries the file's
  // one cancellation item — its Cancel, not a Done.
  assert.equal(
    callView.split("ToolbarItem(placement: .cancellationAction)").length - 1, 1,
    "one cancellation toolbar item: the pin sheet's Cancel, never a pre-call Done");
  assert.ok(callView.includes('Button("Cancel") { showPinSheet = false }'));

  // The three controls share ONE capsule, as
  // callContent's first element, its top spacing the
  // owned topClearance body computed from the explicitly
  // read safe-area inset (v0.52.1) — the construction
  // that keeps them out from under the status bar on
  // every presentation path, the start-in-call cover
  // included.
  const top = section(callView, "private func topControlsRow", "private func donePillRow");
  assert.ok(top.includes("FloatingCapsuleBackground()"), "the row floats on the capsule surface");
  assert.ok(top.includes(".padding(.top, topClearance)"), "the capsule's top spacing is the owned clearance (v0.52.1)");
  assert.ok(callView.includes("Capsule()"), "the surface is a capsule");
  assert.ok(callView.includes(".fill(.ultraThinMaterial)"),
    "the capsule is a translucent material over the dark call screen");

  // Not in call: the same first slot holds the Done pill,
  // in the same capsule language, action unchanged.
  const content = section(callView, "private func callContent", "private var headerSection");
  assert.ok(content.includes("donePillRow"), "callContent renders the Done pill when no call is live");
  const pill = section(callView, "private func donePillRow", "private var speakerControl");
  assert.ok(pill.includes('Text("Done")'), "the pill is the Done affordance");
  assert.ok(pill.includes("dismiss()"), "the pill still just dismisses");
  assert.ok(pill.includes("FloatingCapsuleBackground()"), "the pill floats in the same capsule language");
});

test("call screen: Speaker is the one audio control, with the routes in its menu", () => {
  const speaker = section(callView, "private var speakerControl", "private var routeDevicesSheet");
  assert.ok(speaker.includes("Menu {"), "the Speaker control is a menu");
  assert.ok(speaker.includes("primaryAction: {"), "a tap is the toggle (the menu's primary action)");
  assert.ok(speaker.includes("call.setSpeaker(!call.outputRouteIsSpeaker)"),
    "the tap toggles off the ACTUAL route, as the old Speaker circle did");
  assert.ok(speaker.includes("call.setSpeaker(true)"), "the menu offers Speaker explicitly");
  assert.ok(speaker.includes("call.setSpeaker(false)"), "the menu offers the earpiece explicitly");
  assert.ok(speaker.includes('Label("Earpiece", systemImage: "ear.fill")'));
  assert.ok(speaker.includes("showRouteDevices = true"),
    "the menu opens the audio-devices sheet — the Devices control's folded-in home");
  assert.ok(callView.includes("CallRouteButton()"),
    "the system route picker survives, hosted on the devices sheet");
  assert.ok(!callView.includes('title: "Devices"'), "no separate Devices button remains");
});

test("call session: a speaker tap is verified against the actual route", () => {
  const setSpeaker = section(callSession, "func setSpeaker(_ on: Bool)", "private var routeVerifyTask");
  assert.ok(setSpeaker.includes("verifySelectedRoute()"),
    "setSpeaker schedules the verification pass");
  const verify = section(callSession, "private func verifySelectedRoute()", "func sendTypedMessage");
  assert.ok(verify.includes("outputRouteIsSpeaker != self.isSpeakerOn"),
    "the pass compares the ACTUAL route against the selection");
  assert.ok(verify.includes("self.applySelectedRoute()"),
    "a route that didn't land is re-applied through the one route owner");
  assert.ok(verify.includes("hasExternalOutput"),
    "an external output (Bluetooth, the car) outranks the toggle — the pass never fights it");
});

test("call screen: the dock is exactly two targets, plainly named", () => {
  const dock = section(callView, "private var callDockRow", "private var startCallButton");
  const buttons = [...dock.matchAll(/CallControlButton\(/g)].length;
  // v0.100.29: caretaker-locked dock is the single Vision
  // on/off option; the ordinary dock stays exactly two.
  assert.equal(buttons, 3, "two ordinary controls + caretaker Vision toggle");
  assert.ok(dock.includes("caretakerLocked"), "locked dock branch present");
  assert.ok(dock.includes('title: "Analyze Photo"'), "the photo action says what it does");
  assert.ok(dock.includes('title: call.watchOn ? "Watching" : "Vision"'),
    "the live camera mode says what it does — plain Vision since v0.80.0");
  assert.ok(!callView.includes('title: "Camera"'), "the old Camera title is gone");
  assert.ok(!callView.includes('title: call.watchOn ? "Watching" : "Watch"'),
    "the old Watch title is gone");
});

test("call screen: Live Vision keeps Flip and Torch inside its own view", () => {
  const row = section(callView, "private var watchControlsRow: some View", "private func watchMiniButton");
  assert.ok(row.includes('title: "Flip"'), "flip camera lives in the vision view");
  assert.ok(row.includes('title: "Torch"'), "the flashlight lives in the vision view");
  assert.ok(!row.includes("End") && !row.includes("Mute"),
    "the call-state controls do NOT move into the vision view");
});

test("tabs: three roots — Chat, Endeavor board center, Shield right (v0.100.21)", () => {
  const chatAt = rootView.indexOf('Label("Chat", systemImage: "message")');
  const boardAt = rootView.indexOf('Label("Endeavor board"');
  const shieldAt = rootView.indexOf('Label("Shield", systemImage: "shield")');
  assert.ok(chatAt >= 0 && boardAt > chatAt && shieldAt > boardAt,
    "the tab order is Chat / Endeavor board / Shield");
  assert.ok(!rootView.includes('Label("Personas"'), "Personas left the bar");
  assert.ok(!rootView.includes("ActivityView()"), "Activity is no longer a tab");
  assert.ok(!rootView.includes('Label("Activity"'), "no Activity tab item remains");
});

test("shield hub: Activity folds in beside the log, under the protection header", () => {
  assert.ok(activity.includes("struct ActivityFeedView: View"),
    "the feed is embeddable — no navigation furniture of its own");
  assert.ok(activity.includes("struct ActivityView: View"),
    "the standalone wrapper remains for any future host");
  assert.ok(hub.includes("ActivityFeedView()"), "the hub hosts the feed");
  assert.ok(hub.includes('Picker("Shield hub section", selection: $hubSection)'),
    "the hub switches between Activity and the Shield log");
  assert.ok(hub.includes('case log = "Shield log"'));
  const headerAt = hub.indexOf("hubHeader");
  const feedAt = hub.indexOf("ActivityFeedView()");
  assert.ok(headerAt >= 0 && feedAt > headerAt,
    "the protection header renders above the folded-in feed");
});

test("chat: the hamburger opens a drawer — conversations, cog at the bottom", () => {
  assert.ok(chatView.includes("private var chatDrawer: some View"), "the drawer exists");
  assert.ok(chatView.includes("showDrawer = true"), "the hamburger opens it");
  const drawer = section(chatView, "private var chatDrawer", "// MARK: - Header avatar");
  const newChatAt = drawer.indexOf('Label("New chat", systemImage: "square.and.pencil")');
  const conversationsAt = drawer.indexOf('Text("Conversations")');
  const settingsAt = drawer.indexOf('Label("Settings", systemImage: "gearshape")');
  assert.ok(newChatAt >= 0, "New Chat is in the drawer");
  assert.ok(conversationsAt > newChatAt, "the conversation list sits under New Chat");
  assert.ok(settingsAt > conversationsAt,
    "the Settings cog is at the BOTTOM of the drawer, below the conversations");
  assert.ok(!drawer.includes('Label("About", systemImage: "info.circle")'),
    "v0.58.1: About no longer rides with the cog — it lives at the bottom of Settings");
  assert.ok(drawer.includes("conversationEntries"), "the drawer lists the conversation entries");
  assert.ok(drawer.includes("drawerScrollTarget = entry.firstMessageID"),
    "tapping an entry jumps the one history to that exchange");
});

test("mode switch: shallow in Chat's header and on the call screen, one state", () => {
  // Chat: the segmented control, bound through the model.
  assert.ok(chatView.includes('Picker("Brain", selection: Binding('), "Chat's header carries the switch");
  assert.ok(chatView.includes("set: { model.setMode($0) }"), "the switch applies through ChatModel.setMode");
  assert.ok(chatView.includes('Text("On-device").tag(CallMode.onDevice)'));
  assert.ok(chatView.includes('Text("Core").tag(CallMode.core)'));
  assert.ok(chatView.includes(".pickerStyle(.segmented)"));
  // The model writes the ONE preference — the same state
  // Settings' picker and the call screen write.
  const setMode = section(chatView, "func setMode(_ newMode: CallMode)", "func receipts(for exchangeID: UUID)");
  assert.ok(setMode.includes("CallMode.preferred = newMode"), "setMode writes CallMode.preferred");
  assert.ok(setMode.includes("mode = newMode"), "and applies it to the model in the same beat");
  // The call screen: the mode line is a menu writing the
  // same preference (a call reads it once, at start).
  assert.ok(callView.includes("CallMode.preferred = mode"),
    "the call screen's mode menu writes the same preference");
});

test("settings: five named groups — the one-long-scroll headers are gone", () => {
  for (const header of [
    'shelfHeader("Communications — connection & mode"',
    // v0.91.2: the Voice group is titled for what it
    // holds — the default (main GUS) voice.
    'shelfHeader("Voice"',
    'shelfHeader("Brain & Models"',
    'shelfHeader("Protection"',
    'shelfHeader("General — persona starters"',
  ]) {
    assert.ok(settings.includes(header), `Settings carries the ${header} group`);
  }
  for (const gone of [
    'Text("Your GUS core")',
    'Text("Call mode")',
    'Text("Call voice")',
    'Text("Avatar")',
    'Text("On-device models")',
    'Text("Security")',
    'Text("Privacy")',
  ]) {
    assert.ok(!settings.includes(gone), `the old ${gone} header is gone`);
  }
  // The absorbed sections' words survived the merges.
  assert.ok(settings.includes("The Mac's Tailscale address is the reliable route"),
    "the connection footer rides inside Connection & Mode");
  assert.ok(settings.includes('Picker("Stock avatar", selection: $stockAvatar)'),
    "the avatar pick rides inside Voice");
  assert.ok(settings.includes("Delete chat history"),
    "the privacy delete rides inside Protection");
});

test("transcript: a system photo entry is GUS's words, not the operator's", () => {
  const row = section(callView, "private func photoEntryRow", "private func openCamera()");
  assert.ok(
    row.includes('Text(entry.imageData == nil ? "GUS" : "You")'),
    "a notice-only entry (no photo) renders under GUS; a real photo keeps You",
  );
});
