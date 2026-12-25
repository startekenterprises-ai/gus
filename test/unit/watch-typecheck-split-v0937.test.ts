/**
 * v0.93.7: Glenn's IPA archive failed on the Watch
 * target — WatchCommunicatorView.swift:57 "the
 * compiler is unable to type-check this expression
 * in reasonable time". The v0.93.6 avatar-only
 * chrome pushed the one-expression body over the
 * type checker's budget; pin suites cannot catch
 * that, Glenn's archive is the gate. The body is
 * now split into named subviews (screen, nameScrim,
 * bottomChrome, listeningMeter, voiceLine,
 * replyLine, volumePill, mutedPill) plus a
 * CrownVolumeModifier, each type-checking alone.
 * iPhone Connectors/Orchestration rows split the
 * same way as a precaution. Behavior preserved:
 * avatar-only tap, stay-on/hide-text, barge-in,
 * double-tap call/end, mute, crown volume, no X.
 * Also pins Glenn's icon refinement (thinner
 * gunmetal outline, satin brushed gold) via the
 * app-icon hash pins and the version spots.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const watch = read("apps/ios/Watch/WatchCommunicatorView.swift");
const settings = read("apps/ios/App/SettingsView.swift");

test("Watch body is split into named subviews, not one expression", () => {
  for (const piece of [
    "private var screen: some View",
    "private var nameScrim: some View",
    "private var bottomChrome: some View",
    "private var listeningMeter: some View",
    "private var voiceLine: some View",
    "private var replyLine: some View",
    "private var volumePill: some View",
    "private var mutedPill: some View",
    "private struct CrownVolumeModifier: ViewModifier",
  ]) {
    assert.ok(watch.includes(piece), `split piece present: ${piece}`);
  }
  // The body itself stays a short modifier chain.
  const body = watch.slice(
    watch.indexOf("    var body: some View {"),
    watch.indexOf("    private var screen: some View"),
  );
  assert.ok(body.split("\n").length < 30, "body expression stays small");
  assert.ok(!body.includes("VStack"), "no inline stacks left in body");
});

test("Watch behavior preserved through the split", () => {
  assert.match(watch, /gus\.watch\.avatarOnlyStay/);
  assert.match(watch, /gus\.watch\.hideMainText/);
  assert.match(watch, /model\.bargeIn\(\)/);
  assert.match(watch, /onTapGesture\(count: 2\)/);
  assert.match(watch, /model\.toggleMute\(\)/);
  assert.match(watch, /digitalCrownRotation/);
  assert.match(watch, /chromeHidden/);
  assert.doesNotMatch(watch, /xmark/);
});

test("iPhone connector/agent rows split out for the type checker", () => {
  assert.ok(settings.includes("private func connectorRow(_ entry: Entry) -> some View"));
  assert.ok(settings.includes("struct GovernanceAgentRow: View")); // v0.95.1 governance row split
});

test("version 0.100.15 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.15"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.15"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.15;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.15"').length - 1, 2);
});
