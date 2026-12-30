/**
 * v0.100.21 iOS bottom tabs (Glenn): Chat | Endeavor board
 * (middle) | Shield (right). Personas leaves the bar — it
 * lives behind the avatar tap in Chat / call screen and in
 * Settings → Personas. Last-tab restore by stable id, with
 * legacy index migration (2 was Personas → Chat).
 * NOTE: pin tests pin source text — they do not typecheck
 * Swift. Glenn's archive is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");
const root = () => read("apps/ios/App/RootView.swift");

test("version 0.100.21 build 93 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.42"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.42"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.42;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 119;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.42"').length - 1, 2);
});

test("tab order Chat, Endeavor board middle, Shield right; no Personas tab", () => {
  const s = root();
  const chat = s.indexOf('Label("Chat"');
  const board = s.indexOf('Label("Endeavor board"');
  const shield = s.indexOf('Label("Shield"');
  assert.ok(chat >= 0 && board > chat && shield > board);
  assert.ok(!s.includes('Label("Personas"'));
  assert.ok(s.includes("enum RootTab: String { case chat, board, shield }"));
});

test("restore by stable id with legacy index migration", () => {
  const s = root();
  assert.ok(s.includes('@AppStorage("gus.lastTabID")'));
  assert.ok(s.includes("RootTab(rawValue: lastTabID)"));
  assert.ok(s.includes("case 1: restored = .shield"));
  assert.ok(s.includes("case 3: restored = .board"));
  // legacy 2 (Personas, gone) and board-off both land Chat
  assert.ok(s.includes("default: restored = .chat"));
  assert.ok(s.includes("if restored == .board && !boardEnabled { restored = .chat }"));
  assert.ok(s.includes("lastTabID = t.rawValue"));
});

test("personas still reachable off the bar", () => {
  assert.ok(read("apps/ios/App/ChatView.swift").includes("PersonaPickerSheet()"));
  assert.ok(read("apps/ios/App/SettingsView.swift").includes('Room(id: "personas", title: "Personas"'));
  assert.ok(!read("apps/ios/App/SettingsView.swift").includes("Personas tab"));
});
