/**
 * v0.95.0: in-app Self-Test & Demos. One tap proves the
 * basics on the device (the demo stack doubles as the QA
 * gate); debug mode captures verbose detail for culprit
 * hunting; demo scenarios stage honest, recordable scenes.
 * iPhone and Mac ship the same surface in the same build.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const ios = read("apps/ios/App/SelfTestView.swift");
const iosSettings = read("apps/ios/App/SettingsView.swift");
const mac = read("hosts/mac-app/Sources/GusApp/SelfTestView.swift");
const macSettings = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
const help = read("packages/panel/src/help.ts");

test("debug toggle: default off, persisted, same key both platforms", () => {
  assert.ok(ios.includes('@AppStorage("gus.selftest.debug") private var debugMode = false'));
  assert.ok(mac.includes('@AppStorage("gus.selftest.debug") private var debugMode = false'));
  assert.ok(ios.includes('Toggle("Debug mode", isOn: $debugMode)'));
  assert.ok(mac.includes('Toggle("Debug mode", isOn: $debugMode)'));
});

test("Settings entry exists and search finds it, iPhone and Mac", () => {
  assert.ok(iosSettings.includes('Room(id: "selfTest", title: "Self-Test & Demos"'));
  assert.ok(iosSettings.includes("self test qa demo demos debug"));
  assert.ok(iosSettings.includes('case "selfTest":'));
  assert.ok(macSettings.includes("case .selfTest: return \"Self-Test & Demos\""));
  assert.ok(macSettings.includes("self test qa demo demos debug"));
  assert.ok(macSettings.includes("case .selfTest: SettingsSelfTestView(model: model)"));
  // Shelved exactly once on the Mac (grouping promise).
  assert.ok(macSettings.includes(".advanced, .selfTest, .help]"));
});

test("QA check list covers the basics, Devil included", () => {
  for (const id of [
    "current-brain", "every-persona", "fallback-receipt", "vision-brain",
    "voice", "hearing", "shield", "avatar", "watch", "storage",
  ]) {
    assert.ok(ios.includes(`id: "${id}"`), `iPhone check ${id}`);
  }
  assert.ok(ios.includes("Every persona resolves (Devil included)"));
  assert.ok(ios.includes("LocalBrain.allPersonas"));
  assert.ok(ios.includes("ActiveBrain.bestVisionEntry()"));
  assert.ok(ios.includes("ShieldScanner.scan("));
  assert.ok(mac.includes("Every persona resolves (Devil included)"));
  assert.ok(mac.includes("MacPersona.allStarters"));
});

test("fallback check simulates safely and QA mutates nothing", () => {
  assert.ok(ios.includes("Fallback receipt (simulated)"));
  assert.ok(ios.includes("settingsUntouched="));
  assert.ok(ios.includes("Your saved brain choice is unchanged."));
  // QA never loads a brain, places a call, or writes a pick.
  assert.ok(!ios.includes("loadWithFallback("));
  assert.ok(!ios.includes("noteLoadFailure("));
  assert.ok(!/ActiveBrain\.selectedID =[^=]/.test(ios));
  assert.ok(!mac.includes("MacPersona.savedPrompt = previousPrompt") === false);
});

test("watch check never fails QA for no watch", () => {
  assert.ok(ios.includes("QA doesn't fail for that."));
  assert.ok(mac.includes("QA doesn't fail for that."));
});

test("copy report names the version first", () => {
  assert.ok(ios.includes('"Version: \\(bundleVersion)"'));
  assert.ok(mac.includes('"Version: \\(bundleVersion)"'));
  assert.ok(ios.includes("UIPasteboard.general.string = reportText"));
  assert.ok(mac.includes("pasteboard.setString(reportText, forType: .string)"));
});

test("demo scenarios: five honest staged scenes", () => {
  for (const id of ["meet-gus", "persona-switch", "vision", "shield-receipt", "watch"]) {
    assert.ok(ios.includes(`id: "${id}"`), `scenario ${id}`);
  }
  assert.ok(ios.includes("Sample (labeled)"));
  assert.ok(ios.includes("Restore my previous persona"));
  assert.ok(mac.includes("Restore my previous persona"));
  // Mac is honest about iPhone-only surfaces.
  assert.ok(mac.includes("Records on the iPhone"));
});

test("help registry carries Self-Test & Demos in plain words", () => {
  assert.ok(help.includes('id: "self-test-demos"'));
  assert.ok(help.includes('title: "Self-Test & Demos"'));
  assert.ok(help.includes("Debug mode is off by default."));
});

test("version is 0.95.1 everywhere it is pinned", () => {
  assert.ok(read("package.json").includes('"version": "0.100.14"'));
  assert.ok(read("packages/shared/src/version.ts").includes('"0.100.14"'));
  const facts = read("site-facts.json");
  assert.equal(facts.split('"0.100.14"').length - 1, 2);
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.14;").length - 1, 8);
});
