/**
 * v0.100.21: Glenn archive failed CallView.swift:613
 * type-check timeout (0.100.3 log). Generic modifier
 * helpers replaced by AnyView-isolated single-modifier
 * functions; big sections type-erased. Pin only —
 * Glenn's archive is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = (p: string) => readFileSync(p, "utf8");
test("no generic Content modifier helpers remain", () => {
  const s = read("apps/ios/App/CallView.swift");
  assert.ok(!s.includes("callLifecycle<Content"));
  assert.ok(!s.includes("callPresentation"));
  assert.ok(s.includes("private var callScreen: AnyView"));
  assert.ok(s.includes("withWatchCaptionsPhase"));
  assert.ok(s.includes("private var callStage: AnyView"));
});
test("version 0.100.21 build 87", () => {
  assert.ok(read("package.json").includes('"version": "0.100.40"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.40;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 117;").length - 1, 8);
});
