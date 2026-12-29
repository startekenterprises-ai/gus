/**
 * v0.100.32: Caretaker admin control (Glenn 2026-12-29).
 * Admin show/hide each of 8 home buttons (exit always),
 * vision toggle inside Talk only (Camera on/off +
 * Front/back flip, Mute, End), control levels
 * Locked/Permissive/Full.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const caretaker = read("apps/ios/App/CaretakerView.swift");
const call = read("apps/ios/App/CallView.swift");
const vision = read("apps/ios/Shared/VisionEngine.swift");
const help = read("packages/panel/src/help.ts");

test("admin toggles for all 8 buttons, exit always visible", () => {
  for (const id of ["ok", "checkin", "talk", "nurse", "callFamily",
                    "textFamily", "help", "entertainment"]) {
    assert.ok(caretaker.includes(`buttonEnabled("${id}")`), id);
    assert.ok(caretaker.includes(`id: "${id}"`), id);
  }
  assert.ok(caretaker.includes("gus.caretaker.button."));
  assert.ok(caretaker.includes("Show button:"));
  assert.ok(caretaker.includes("exitButton"));
  assert.ok(!caretaker.includes('id: "exit"'));
  // Entertainment submenu toggles kept.
  assert.ok(caretaker.includes("Entertainment: \\(item.title)"));
});

test("vision toggle inside Talk only, hint on Talk button", () => {
  assert.ok(!caretaker.includes("visionToggle"));
  assert.ok(caretaker.includes("She can see you when camera is on"));
  assert.ok(call.includes('"Camera on"'));
  assert.ok(call.includes("Camera off — I can't see you"));
  assert.ok(call.includes('"Front camera"'));
  assert.ok(call.includes('"Back camera"'));
  assert.ok(call.includes("call.setWatchMode("));
});

test("control levels locked/permissive/full, PIN-gated picker", () => {
  assert.ok(vision.includes('controlLevelKey = "gus.caretaker.controlLevel"'));
  assert.ok(vision.includes('?? "locked"'));
  assert.ok(caretaker.includes('Picker("Control level"'));
  for (const tag of ['tag("locked")', 'tag("permissive")', 'tag("full")']) {
    assert.ok(caretaker.includes(tag), tag);
  }
  assert.ok(caretaker.includes("severe issues, dementia"));
  assert.ok(caretaker.includes("tech-savvy"));
  assert.ok(caretaker.includes("caretakerPermissive: CaretakerLock.isPermissive"));
  assert.ok(call.includes("let caretakerPermissive: Bool"));
  assert.ok(call.includes("caretakerLocked && caretakerPermissive"));
  assert.ok(help.includes("admin control v0.100.30"));
  assert.ok(help.includes("show or hide each of the 8 home buttons"));
});
