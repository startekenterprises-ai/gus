import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read = (p: string) => readFileSync(p, "utf8");

test("Mac composer auto-grows, expands persisted, hint plain", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
  assert.ok(mac.includes('TextField("Message", text: $model.composerText, axis: .vertical)'));
  assert.ok(mac.includes("lineLimit(composerExpanded ? 8...20 : 1...8)"));
  assert.ok(mac.includes('@AppStorage("gus.composer.expanded")'));
  assert.ok(mac.includes("composerExpandToggle"));
  assert.ok(mac.includes("Return for a new line · ⌘Return to send"));
  assert.ok(mac.includes("minHeight: composerExpanded ? 180 : nil"));
  // send/mic/plus layout untouched
  assert.ok(mac.includes("composerPlusMenu"));
  assert.ok(mac.includes("micButton"));
  assert.ok(mac.includes("sendButton"));
});

test("iPhone Send rides keyboard bar, Done optional", () => {
  const ios = read("apps/ios/App/ChatView.swift");
  const bar = ios.slice(ios.indexOf('TextField("Message GUS"'));
  assert.ok(bar.includes('Button("Send")'));
  assert.ok(bar.includes('Button("Done")'));
  assert.ok(bar.indexOf('Button("Send")') < bar.indexOf('Button("Done")'));
  assert.ok(ios.includes(".scrollDismissesKeyboard(.interactively)"));
  assert.ok(ios.includes('.accessibilityLabel("Send message")'));
});

test("help registry composer entry", () => {
  const help = read("packages/panel/src/help.ts");
  assert.ok(help.includes('id: "composer"'));
  assert.ok(help.includes("Command-Return sends"));
});

test("version spots read 0.96.5", () => {
  assert.ok(read("package.json").includes('"version": "0.96.5"'));
  assert.ok(read("packages/shared/src/version.ts").includes("0.96.5"));
  assert.equal(read("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.96.5;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.96.5"').length - 1, 2);
});
