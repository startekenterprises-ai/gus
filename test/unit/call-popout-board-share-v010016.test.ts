/**
 * v0.100.21 (Glenn): see the Endeavor board during a
 * voice call on Mac + iPhone — movable/dockable/
 * hideable call popout (any side), board snapshot in
 * the call context with Refresh, screen share so GUS
 * sees the board/other apps (Mac new, iPhone ReplayKit
 * existing + guided screenshot path on-device), and a
 * phone-controls guided setup (open apps / Shortcuts,
 * approval + receipts, Shield lockdown, honest
 * sideload limits).
 * NOTE: pin tests pin source text — they do not
 * typecheck Swift. Glenn's archive is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");
const macPop = () => read("hosts/mac-app/Sources/GusApp/CallPopout.swift");
const macModel = () => read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");
const macRoot = () => read("hosts/mac-app/Sources/GusApp/RootView.swift");
const macChat = () => read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const iosMini = () => read("apps/ios/App/CallMiniBar.swift");
const iosRoot = () => read("apps/ios/App/RootView.swift");
const iosCall = () => read("apps/ios/App/CallView.swift");
const iosSession = () => read("apps/ios/Shared/CallSession.swift");
const iosPhone = () => read("apps/ios/App/PhoneControlsView.swift");

test("version 0.100.21 build 93 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.49"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.49"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.49;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 126;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.49"').length - 1, 2);
});

test("Mac popout: mini over board, dock/hide any side, expand back", () => {
  const pop = macPop();
  for (const marker of [
    "enum CallPopoutMode", "case full, mini, edge",
    "case topLeading, top, topTrailing",
    "case leading, trailing",
    "case bottomLeading, bottom, bottomTrailing",
    "struct MacCallMiniPanel", "struct MacCallEdgeTab",
    "DragGesture()",
    "model.toggleVoiceMute()", "model.endVoiceCall()",
    "model.setCallPopoutMode(.full)",
    "model.setCallPopoutMode(.edge)",
    "model.setCallPopoutMode(.mini)",
    "gus.call.popoutEdge",
  ]) assert.ok(pop.includes(marker) || macModel().includes(marker), marker);
  // overlay over any section, top-bar door both ways
  assert.ok(macRoot().includes("MacCallMiniPanel(model: model)"));
  assert.ok(macRoot().includes("MacCallEdgeTab(model: model)"));
  assert.ok(macRoot().includes('"Board + call"'));
  assert.ok(macRoot().includes("setCallPopoutMode(.mini, openBoard: true)"));
  // chat stage only in full mode — no duplicate controls
  assert.ok(macChat().includes(
    "model.voiceInCall && model.callPopoutMode == .full"));
  // teardown resets mode, stops share
  const teardown = macModel().slice(
    macModel().indexOf("private func teardownVoice"));
  assert.ok(teardown.includes("stopScreenShare()"));
  assert.ok(teardown.includes("callPopoutMode = .full"));
});

test("board snapshot in call context, labeled, bounded, refresh", () => {
  for (const s of [macPop(), iosMini()]) {
    for (const marker of [
      "Endeavor board snapshot",
      "It is a snapshot, not a live feed",
      "Blockers / decisions waiting",
      "Top open rows by priority",
      "prefix(8)",
      "3_000",
      "snapshot truncated",
    ]) assert.ok(s.includes(marker), marker);
    // token never enters the snapshot builders
    assert.ok(!s.includes("Bearer"));
  }
  // Mac: rides persona context with the 16 KB guard, syncs live
  assert.ok(macModel().includes("func refreshBoardCallContext()"));
  assert.ok(macModel().includes("combined.utf8.count <= 15_000"));
  assert.ok(macModel().includes("syncVoiceSessionPersonaContext()"));
  assert.ok(macModel().includes("MacBoardClient().allRows()"));
  // iOS: Core persona context + local once-per-revision
  assert.ok(iosSession().includes("BoardCallContextStore.shared.snapshotText"));
  assert.ok(iosSession().includes("withBoard.utf8.count <= 15_000"));
  assert.ok(iosSession().includes("boardContextSentRevision"));
  assert.ok(iosSession().includes("func boardContextRefreshed()"));
  assert.ok(iosMini().includes("BoardClient().allRows()"));
  // refresh doors on both mini surfaces + full call bars
  assert.ok(macPop().includes("model.refreshBoardCallContext()"));
  assert.ok(iosMini().includes("board.refresh()"));
  assert.ok(iosCall().includes("boardContext.refresh()"));
});

test("Mac screen share: consent, indicator, stop, bounded frames", () => {
  const m = macModel();
  for (const marker of [
    "import ScreenCaptureKit",
    "func startScreenShare()", "func stopScreenShare()",
    "CGPreflightScreenCaptureAccess()",
    "CGRequestScreenCaptureAccess()",
    "Privacy_ScreenCapture",
    "SCShareableContent",
    "excludingDesktopWindows(false, onScreenWindowsOnly: true)",
    "SCContentFilter(display: display",
    "SCStreamConfiguration()",
    "SCScreenshotManager",
    "captureImage(contentFilter: filter",
    "1280", "900_000", "screenFrameInFlight",
    'camera: "screen"',
    "voiceSessionScreenShare(sessionId: id, on: true)",
    "voiceSessionScreenShare(sessionId: id, on: false)",
    "withTimeInterval: 5",
  ]) assert.ok(m.includes(marker), marker);
  const panel = read("hosts/mac-app/Sources/GusApp/PanelClient.swift");
  assert.ok(panel.includes('"/api/voice/session/screen-share"'));
  // visible indicator + stop on the panel
  assert.ok(macPop().includes('"Sharing screen"'));
  assert.ok(macPop().includes('"Stop sharing"'));
  assert.ok(macPop().includes("model.screenSharing"));
});

test("iOS mini bar: shared session, movable, dock/hide, hit-safe", () => {
  assert.ok(iosSession().includes("static let shared = CallSession()"));
  assert.ok(iosCall().includes(
    "@ObservedObject private var call = CallSession.shared"));
  const mini = iosMini();
  for (const marker of [
    "struct CallMiniBar",
    "DragGesture(minimumDistance: 6)",
    "call.setMuted(!call.isMuted)",
    "call.endCall()",
    "onExpand()",
    "gus.call.miniEdge",
    "case topLeading, top, topTrailing",
    "edgeTab",
  ]) assert.ok(mini.includes(marker), marker);
  // overlay placement, no full-screen hit region
  assert.ok(iosRoot().includes(".overlay("));
  assert.ok(iosRoot().includes("CallMiniBar {"));
  assert.ok(iosRoot().includes("showExpandedCall = true"));
  assert.ok(!mini.includes("maxWidth: .infinity, maxHeight: .infinity"));
  // see-board minimize lands on the board tab
  assert.ok(iosCall().includes('"See board — call keeps going"'));
  assert.ok(iosCall().includes("gusShowBoardTab"));
  assert.ok(iosRoot().includes("selectedTab = .board"));
});

test("iOS screen share: ReplayKit kept, guided photo path stated", () => {
  const c = iosCall();
  assert.ok(c.includes("BroadcastPickerHost()"));
  assert.ok(c.includes("screenShareSection"));
  assert.ok(c.includes("screenshot the app (Side + Volume Up)"));
  assert.ok(c.includes("Analyze Photo"));
  assert.ok(c.includes("red indicator"));
  // mini bar carries the sharing indicator
  assert.ok(iosMini().includes("sharing your screen"));
});

test("phone controls: guided setup, safe actions, receipts, Shield", () => {
  const p = iosPhone();
  for (const marker of [
    "struct PhoneControlsView",
    "Works now — open apps",
    "shortcuts://run-shortcut?name=",
    "confirmationDialog(",
    "Run it",
    "gus.phoneControls.receipts",
    "Receipts",
    "UIApplication.shared.open(action.url)",
    "sideloaded GUS signed with private entitlements",
    "supervised iPhone under MDM",
    "it does not tap",
    "Shield lockdown",
    "ShieldSettings.posture = posture",
    'scheme != "file", scheme != "javascript"',
  ]) assert.ok(p.includes(marker), marker);
  // doors: Settings → Protection and the call controls
  assert.ok(read("apps/ios/App/SettingsView.swift")
    .includes('NavigationLink("Phone controls")'));
  assert.ok(iosCall().includes("PhoneControlsView()"));
  assert.ok(iosCall().includes('"Phone controls"'));
});

test("help registry names the new surfaces", () => {
  const help = read("packages/panel/src/help.ts");
  assert.ok(help.includes("Board + call pops the call"));
  assert.ok(help.includes("See board minimizes the call"));
  assert.ok(help.includes("Phone controls (iPhone Settings"));
});
