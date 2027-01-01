/**
 * v0.100.39 communicator chirps (Glenn: Watch media
 * volume separate, voice audible; chirps a tad
 * TNG badge-like). Original synthesized tones.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const model = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const tones = read("apps/ios/Shared/CallTones.swift");
const mac = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");
const open = "(1_760, 2_093, 0.09), (0, 0, 0.03), (2_093, 2_637, 0.11)";
const close = "(2_093, 1_760, 0.09), (0, 0, 0.03), (1_568, 1_318, 0.11)";

test("ascending open, descending close, same everywhere", () => {
  for (const src of [model, tones, mac]) {
    assert.ok(src.includes(open), "open chirp");
    assert.ok(src.includes(close), "close chirp");
    assert.ok(src.includes("0.25 * sin(2 * phase)"), "harmonic");
    assert.ok(!src.includes("[1_500, 2_200]"), "old tones gone");
  }
});

test("chirps start/stop/test only, voice wins", () => {
  assert.equal(model.split("playChirp()").length - 1, 3); // def + start + test
  assert.ok(model.includes("private func stopChirp()"));
  assert.ok(model.includes("Media volume is separate from the crown"));
  assert.ok(read("apps/ios/App/SettingsView.swift").includes("Media volume is separate from the crown"));
});

test("version 0.100.46 build 116 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.54"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.54;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 131;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.54"').length - 1, 2);
});
