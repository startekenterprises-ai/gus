import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  advanceLoop, decideAllowance, deriveRowShield, eligibleForAccelerator,
  makeReceipt, parseDefcon, topDefcon,
} from "../../packages/control-plane/src/defcon.js";
const read = (p: string) => readFileSync(p, "utf8");

test("DEFCON 5 directed external send auto, GUS approves as GUS", () => {
  const d = decideAllowance({ level: 5, action: "external-send", boardToggle: true });
  assert.equal(d.shield_state, "auto");
  assert.equal(d.approver, "GUS");
  assert.equal(d.authorization, "board-toggle");
  assert.equal(decideAllowance({ level: 5, action: "external-send" }).shield_state, "ask");
  assert.equal(decideAllowance({ level: 4, action: "external-send", directed: true }).shield_state, "ask");
});
test("hard exceptions blocked at every level", () => {
  for (const action of ["spend","delete","legal","secret","client-confidential","bulk-spam"] as const)
    assert.equal(decideAllowance({ level: 5, action, directed: true }).shield_state, "never");
  assert.equal(decideAllowance({ level: 5, action: "external-send", directed: true, recipientCount: 50 }).shield_state, "never");
});
test("default DEFCON 5 accelerator on, kill switch off", () => {
  const c = parseDefcon(null);
  assert.equal(c.defcon_level, 5); assert.equal(c.accelerator_enabled, true);
  assert.equal(c.kill_switch, false);
});
test("row shield derive + worst wins top, not average", () => {
  const rows = [
    { id: 1, title: "Auto nudge Ed", todo_owner: "GUS", owners: ["GUS"] },
    { id: 2, title: "Pay invoice", todo_owner: "GUS" },
    { id: 3, title: "Research", owners: ["Steven"] },
  ] as never[];
  assert.equal(deriveRowShield(rows[0] as never, 5).shield_state, "auto");
  assert.equal(deriveRowShield(rows[1] as never, 5).shield_state, "never");
  assert.equal(topDefcon(rows as never, 5), 1);
  assert.equal(eligibleForAccelerator(rows[0] as never, 5), true);
  assert.equal(eligibleForAccelerator(rows[1] as never, 5), false);
});
test("loop no-change stops, change resets", () => {
  let s = advanceLoop(undefined, "a");
  s = advanceLoop(s, "a"); s = advanceLoop(s, "a"); s = advanceLoop(s, "a");
  assert.equal(s.stopped, true);
  assert.equal(advanceLoop(s, "b").unchanged, 0);
});
test("receipt schema aligns Portal DEFCON preview", () => {
  const r = makeReceipt({ action_class: "external-send", endeavor_id: 36, recipient: "a@b.c", channel: "gmail" });
  for (const k of ["actor","endeavor_id","action_class","recipient","channel","body_hash",
    "shield_verdict","direction_ref","message_id","thread_id","verified_in_sent",
    "next_owner_proposal","defcon_level","shield_state","loop_round","nudge_cadence_minutes"])
    assert.ok(k in r, k);
});
test("wiring pins: loop, board_add_todo, DEFCON UI, migration", () => {
  assert.ok(read("packages/control-plane/src/board-service.ts").includes("accelerator-receipts.jsonl"));
  assert.ok(read("packages/control-plane/src/board-service.ts").includes("board_add_todo"));
  assert.ok(read("packages/control-plane/src/main.ts").includes("defcon5-default"));
  assert.ok(read("hosts/mac-app/Sources/GusApp/SettingsSections.swift").includes("DEFCON allowance"));
  assert.ok(read("apps/ios/App/BoardView.swift").includes("gus.defcon.level"));
  assert.ok(read("packages/control-plane/src/providers.ts").includes("DEFCON 5 (default)"));
});
test("version 0.100.21 build 98 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.21"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.21"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.21;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 98;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.21"').length - 1, 2);
});

import { appendToRawMessage } from "../../packages/control-plane/src/gmail.js";
import { screenText } from "../../packages/shared/src/secret-guard.js";
test("secret-guard: draft/message ID digits are not credit_card", () => {
  assert.equal(screenText("draftId: 1797665738437070862").clean, true);
  assert.equal(screenText("message id 4242424242424242").clean, true);
  assert.equal(screenText("card 4242424242424242").clean, false);
});
test("gmail HTML append preserves attachments + appends text and html", () => {
  const raw = [
    "To: a@b.c", "Subject: Hi", 'Content-Type: multipart/mixed; boundary="B"', "",
    "--B", 'Content-Type: multipart/alternative; boundary="A"', "",
    "--A", "Content-Type: text/plain", "", "Hello", "",
    "--A", "Content-Type: text/html", "", "<html><body><p>Hello</p></body></html>", "",
    "--A--", "",
    "--B", "Content-Type: application/pdf; name=\"resume.pdf\"",
    "Content-Disposition: attachment; filename=\"resume.pdf\"",
    "Content-Transfer-Encoding: base64", "", "UERGREFUQQ==", "",
    "--B--", "",
  ].join("\r\n");
  const out = appendToRawMessage(raw, "Sent by GUS.");
  const decoded = out.replace(/[A-Za-z0-9+/=]{20,}/g, (m) => {
    try { return Buffer.from(m, "base64").toString("utf8"); } catch { return m; }
  });
  assert.ok(decoded.includes("Sent by GUS."));
  assert.ok(out.includes("UERGREFUQQ=="), "attachment bytes untouched");
  assert.ok(out.includes('filename="resume.pdf"'));
});
test("board not-connected truth + DEFCON reason pins", () => {
  assert.ok(read("packages/control-plane/src/board-service.ts").includes("highlights/full board use the app sign-in"));
  assert.ok(read("hosts/mac-app/Sources/GusApp/SettingsSections.swift").includes("2 DEGRADED: verdicts recorded, not enforced"));
});

test("centralized nudge format + DEFCON5 easy enable pins", () => {
  const src = read("packages/control-plane/src/board-service.ts");
  assert.ok(src.includes("recurring until done/blocked"));
  assert.ok(src.includes("next owner after you: GUS"));
  assert.ok(src.includes("handle present = on unless explicitly off"));
});
import { canTransition } from "../../packages/control-plane/src/defcon.js";
test("orchestrator assignment flow handback to GUS", () => {
  assert.equal(canTransition("assigned", "in-progress"), true);
  assert.equal(canTransition("in-progress", "handback-to-gus"), true);
  assert.equal(canTransition("handback-to-gus", "next-action-dispatched"), true);
  assert.equal(canTransition("done", "assigned"), false);
});
