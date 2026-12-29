/**
 * v0.100.21 "findable" (Glenn 2026-12-24): Watch avatar-first
 * no-text screen, mic push-to-talk (mute preserved in-call),
 * phone-call captions auto-show on wrist, Watch version
 * footer, Keep-showing text wraps; Mac app permissions in
 * Connectors (folders-only File system access); iPhone
 * auto-start call + Watching one Settings home.
 * NOTE: pin tests pin source text — they do not typecheck
 * Swift. Glenn's archive is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.21 in every spot, build 87", () => {
  assert.ok(read("package.json").includes('"version": "0.100.27"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.27;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 104;").length - 1, 8);
});

test("watch first screen: avatar + 3 buttons, no idle text", () => {
  const view = read("apps/ios/Watch/WatchCommunicatorView.swift");
  assert.ok(view.includes("model.callActive || model.errorLine != nil"));
  assert.ok(view.includes('label: "Push to talk"'));
  assert.ok(view.includes("openDictation()"));
  // Call + double-tap unchanged; mute preserved in-call.
  assert.ok(view.includes("model.startCall(to: persona)"));
  assert.ok(view.includes("model.toggleMute()"));
  assert.ok(view.includes("onTapGesture(count: 2)"));
  // Version footer + wrap fix.
  assert.ok(view.includes("GUS Watch v"));
  assert.ok(view.includes("fixedSize(horizontal: false, vertical: true)"));
});

test("phone call captions ride WatchConnectivity to wrist", () => {
  assert.ok(read("apps/ios/WatchShared/WatchCommunicator.swift")
    .includes("phoneCallKey"));
  assert.ok(read("apps/ios/App/WatchBridge.swift")
    .includes("publishPhoneCall"));
  assert.ok(read("apps/ios/App/CallView.swift")
    .includes("publishPhoneCall"));
  assert.ok(read("apps/ios/Watch/WatchCommunicatorModel.swift")
    .includes("phoneCallActive"));
});

test("mac app permissions live in Connectors, not folders", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift");
  const connectors = mac.slice(mac.indexOf("struct SettingsConnectorsView"),
    mac.indexOf("struct SettingsOrchestrationView"));
  assert.ok(connectors.includes("AppPermissionsSection(model: model)"));
  const folders = mac.slice(mac.indexOf("struct SettingsFileSystemView"),
    mac.indexOf("struct AppPermissionsSection"));
  assert.ok(!folders.includes("AppPermissionsSection(model: model)"));
  assert.ok(folders.includes("Open Connectors"));
});

test("iphone auto-start pair has one Settings home", () => {
  const settings = read("apps/ios/App/SettingsView.swift");
  assert.equal(settings.split('Toggle("Start in a voice call"').length - 1, 1);
  assert.equal(
    settings.split('Toggle("Start Vision automatically on calls"').length - 1, 1);
  assert.ok(settings.indexOf('Toggle("Start in a voice call"')
    < settings.indexOf('Toggle("Start Vision automatically on calls"'));
  assert.ok(!read("apps/ios/App/CallView.swift")
    .includes('Toggle("Start Vision automatically on calls"'));
});
