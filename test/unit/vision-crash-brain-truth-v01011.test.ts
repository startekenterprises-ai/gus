/**
 * v0.100.21 (Glenn field 2026-12-24 20:58): iPhone vision
 * crashes; picker said Everyday checked, bottom bar said
 * Smarter (same 4B, two names/resolutions). Pins: vision
 * guards + one brain truth.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");

test("version 0.100.21 build 90 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.35"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.35;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 112;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.35"').length - 1, 2);
});

test("vision guards: busy refusal, memory preflight, crash marker, caps, no 8B default", () => {
  const v = read("apps/ios/Shared/VisionEngine.swift");
  assert.ok(v.includes("claimLook()"));
  assert.ok(v.includes("one look at a time"));
  assert.ok(v.includes("os_proc_available_memory()"));
  assert.ok(v.includes("refused-memory"));
  assert.ok(v.includes("vision-look-in-progress.txt"));
  assert.ok(v.includes("leftoverCrashMarker"));
  assert.ok(v.includes("isOversizedForVision"));
  assert.ok(v.includes("static let maxLongEdge: CGFloat = 640"));
  assert.ok(v.includes("min(maxLongEdge, 640)"));
  const shim = read("apps/ios/Shared/GUSVisionShim.mm");
  assert.ok(shim.includes("kContextSize = 3072"));
  assert.ok(shim.includes("kMaxAnswerTokens = 192"));
  // chat drops kept brain before vision pair loads
  assert.ok(read("apps/ios/App/ChatView.swift").includes("brain = nil\n        let engine: VisionDescribing"));
  // trail names the actual entry, not hardcoded 2B
  assert.ok(read("apps/ios/Shared/CallSession.swift").includes('note("watch-engine-start", entryID: entry.id)'));
  // next-launch safe mode
  const root = read("apps/ios/App/RootView.swift");
  assert.ok(root.includes("Vision was interrupted"));
  assert.ok(root.includes("VisionSettings.autoStartOnCall = false"));
});

test("one brain truth: Running now / Next turn / Default, one display name", () => {
  const m = read("apps/ios/Shared/ModelManifest.swift");
  assert.ok(m.includes("runningNowLine"));
  assert.ok(m.includes("nextTurnEntry()"));
  assert.ok(m.includes("defaultEntry()"));
  assert.ok(read("apps/ios/Shared/LocalBrain.swift").includes("loadedEntryID"));
  const call = read("apps/ios/App/CallView.swift");
  assert.ok(call.includes("ActiveBrain.runningNowLine"));
  assert.ok(!call.includes("ActiveBrain.resolved()?.plainName"));
  const brains = read("apps/ios/App/BrainViews.swift");
  assert.ok(brains.includes("Next turn — for"));
  assert.ok(brains.includes("Make default"));
  const settings = read("apps/ios/App/SettingsView.swift");
  assert.ok(settings.includes("persona override"));
  assert.ok(settings.includes("Default brain (personas without an override)"));
  assert.ok(read("apps/ios/App/PersonaPickerView.swift").includes('"Override" : "Default"'));
});
