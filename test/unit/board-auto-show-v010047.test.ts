import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.47 build 124 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.47"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.47"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.47;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 124;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.47"').length - 1, 2);
});

test("Mac board auto-shows web board, no interstitial gate", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/BoardView.swift");
  assert.ok(!mac.includes("Show web board anyway"));
  assert.ok(!mac.includes("showWebAnyway"));
  assert.ok(mac.includes('@AppStorage("gus.board.surfaceChoice") private var surfaceChoice = "web"'));
  assert.ok(mac.includes('@AppStorage("gus.board.oneSignInBanner") private var oneSignInBanner = "collapsed"'));
  // default path renders banner above the web surface, board reachable
  const main = mac.slice(mac.indexOf("private var mainWebSurface:"));
  assert.ok(main.indexOf("oneSignInBannerView") < main.indexOf("mainWebSurfaceBody"));
  assert.ok(mac.includes('Button("Glance instead") { surfaceChoice = "glance" }'));
  assert.ok(mac.includes('Button("Show board") { surfaceChoice = "web" }'));
  assert.ok(mac.includes('Link("Open in browser", destination: url)'));
  assert.ok(mac.includes("Why a Portal sign-in may appear"));
  // glance panel members sit inside the board view type, before connectState
  assert.ok(mac.indexOf("private var nativeGlancePanel") < mac.indexOf("private var connectState"));
});

test("iOS board words: opens directly, Safari escape", () => {
  const ios = read("apps/ios/App/BoardView.swift");
  assert.ok(ios.includes("The board opens directly"));
  assert.ok(ios.includes("Open full board in Safari"));
  assert.ok(!ios.includes("Show web board anyway"));
});
