/**
 * v0.98.0 Train Your GUS dataset builder + approval policy.
 * Receipts are metadata-only; content resolves only with consent
 * + batch approval, redacted/salted, secrets refused whole.
 * Presets: Open/Balanced/Locked, learned always/never, floors.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  buildDataset, datasetCounts, redactText, receiptIndex,
} from "../../packages/training/src/index.js";
import {
  applyShieldPreset, decideActionClass, learnApprovalChoice,
  loadApprovalPolicy,
} from "../../packages/control-plane/src/approval-policy.js";
import { loadGovernorMode } from "../../packages/control-plane/src/governor-mode.js";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");

function seedState(): string {
  const dir = mkdtempSync(join(tmpdir(), "gus-state-"));
  const chat = [
    { id: "m1", deviceId: "d", seq: 1, prevId: null, ts: 1000, direction: "in",
      text: "Hi, I'm Glenn Gross, email glenn@example.com or call (561) 555-1212. What are your hours?" },
    { id: "m2", deviceId: "d", seq: 2, prevId: "m1", ts: 2000, direction: "out",
      text: "Mon-Fri 9-5. Details at https://example.com/hours from 192.168.1.10.",
      rejected: "Dunno, maybe weekends?" },
    { id: "m3", deviceId: "d", seq: 3, prevId: "m2", ts: 3000, direction: "in",
      text: "my api_key = sk-1234567890abcdefghij" },
    { id: "m4", deviceId: "d", seq: 4, prevId: "m3", ts: 4000, direction: "out", text: "ok" },
  ];
  writeFileSync(join(dir, "chat.jsonl"), chat.map((c) => JSON.stringify(c)).join("\n") + "\n");
  const gate = [
    { ts: 1500, jobId: "m1", surface: "inbound-message", action: "allow",
      verdict: "allow", receiptId: "r1", contentSha256: "abc", detail: "ok" },
    { ts: 1600, jobId: "no-such-job", surface: "tool-call", action: "block",
      verdict: "block", receiptId: "r2", contentSha256: "def", detail: "caught" },
  ];
  writeFileSync(join(dir, "gate.jsonl"), gate.map((g) => JSON.stringify(g)).join("\n") + "\n");
  writeFileSync(join(dir, "receipts.jsonl"),
    JSON.stringify({ receiptId: "r3", jobId: "m1", state: "settled", costUsd: 0.01, issuedAt: 1700 }) + "\n");
  return dir;
}

test("receipt index is metadata-only; unresolvable receipts counted honestly", () => {
  const dir = seedState();
  const index = receiptIndex(dir);
  assert.ok(index.length >= 4);
  assert.ok(!JSON.stringify(index).includes("glenn@example.com"));
  const counts = datasetCounts(dir);
  assert.ok(counts.metadataOnly >= 1); // r2 has no local exchange
  assert.ok(counts.resolvable >= 2);
  assert.ok(counts.verdicts.includes("block"));
});

test("consent gate: no consent or no approval = counts, empty export", () => {
  const dir = seedState();
  for (const opts of [
    { consent: false, approved: true },
    { consent: true, approved: false },
    { consent: false, approved: false },
  ]) {
    const built = buildDataset(dir, opts);
    assert.equal(built.sftJsonl, "");
    assert.equal(built.manifest.sftCount, 0);
    assert.ok(built.manifest.receiptsMatched > 0);
    assert.ok(!JSON.stringify(built).includes("glenn@example.com"));
  }
});

test("consent + approval: redacted SFT + DPO, secrets refused whole", () => {
  const dir = seedState();
  const built = buildDataset(dir, {
    consent: true, approved: true, knownNames: ["Glenn Gross"],
    systemPrompt: "You are GUS.",
  });
  assert.equal(built.manifest.sftCount, 1); // secret exchange refused
  assert.equal(built.manifest.dpoCount, 1);
  assert.equal(built.manifest.redaction.secretsRefused, 1);
  assert.ok(built.manifest.redaction.emails >= 1);
  assert.ok(built.manifest.redaction.phones >= 1);
  assert.ok(built.manifest.redaction.names >= 1);
  const sft = JSON.parse(built.sftJsonl.trim());
  assert.deepEqual(sft.messages.map((m: { role: string }) => m.role),
    ["system", "user", "assistant"]);
  assert.ok(!built.sftJsonl.includes("glenn@example.com"));
  assert.ok(!built.sftJsonl.includes("561"));
  assert.ok(!built.sftJsonl.includes("sk-"));
  assert.ok(built.sftJsonl.includes("[email-"));
  const dpo = JSON.parse(built.dpoJsonl.trim());
  assert.equal(dpo.chosen[0].role, "assistant");
  assert.ok(dpo.rejected[0].content.includes("Dunno"));
  assert.equal(built.manifest.hash.length, 64);
  assert.ok(built.preview.length >= 1);
});

test("filters narrow the index; redaction salts stably", () => {
  const dir = seedState();
  assert.equal(datasetCounts(dir, { verdict: "block" }).matched, 1);
  assert.equal(datasetCounts(dir, { source: "chat" }).matched, 2);
  const a = redactText("mail a@b.com and a@b.com", "salt");
  assert.equal(a.counts.emails, 2);
  assert.equal(new Set(a.text.match(/\[email-[0-9a-f]+\]/g)).size, 1);
});

test("presets flip governor mode; learned rules honored in Balanced only", () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-policy-"));
  assert.equal(loadApprovalPolicy(dir).preset, "balanced");
  assert.equal(decideActionClass(dir, "mac-click").decision, "ask");
  learnApprovalChoice(dir, "mac-click", "always", "test");
  assert.equal(decideActionClass(dir, "mac-click").decision, "proceed");
  learnApprovalChoice(dir, "shell", "never", "test");
  assert.equal(decideActionClass(dir, "shell").decision, "refuse");
  // Floors never learn always.
  const floor = learnApprovalChoice(dir, "send", "always", "test");
  assert.equal(floor.learned, false);
  assert.equal(decideActionClass(dir, "send").decision, "ask");
  assert.equal(decideActionClass(dir, "vault-read").decision, "refuse");
  // Locked ignores learned always; Open proceeds + permissive.
  applyShieldPreset(dir, "locked", "test");
  assert.equal(loadGovernorMode(dir), "enforcing");
  assert.equal(decideActionClass(dir, "mac-click").decision, "ask");
  applyShieldPreset(dir, "open", "test");
  assert.equal(loadGovernorMode(dir), "permissive");
  assert.equal(decideActionClass(dir, "anything").decision, "proceed");
  assert.equal(decideActionClass(dir, "vault-read").decision, "refuse");
  // Learned rules survive preset flips.
  applyShieldPreset(dir, "balanced", "test");
  assert.equal(decideActionClass(dir, "mac-click").decision, "proceed");
});

test("surfaces pin: builder UI, preset picker, real-action demo, phone doc", () => {
  const train = read("hosts/mac-app/Sources/GusApp/SettingsTrainView.swift");
  assert.ok(train.includes("Build dataset from receipts & chats"));
  assert.ok(train.includes("Preview redacted examples"));
  assert.ok(train.includes("Approve batch & export dataset"));
  assert.ok(train.includes("Add an example by hand"));
  const sections = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
  assert.ok(sections.includes("Shield lock-down"));
  assert.ok(sections.includes('setShieldPreset("open")'));
  const presenter = read("apps/ios/App/PresenterView.swift");
  assert.ok(presenter.includes("runRealQA()"));
  assert.ok(presenter.includes("SelfTestChecks.all.map"));
  assert.ok(presenter.includes("runReceiptLookup()"));
  assert.ok(presenter.includes("ShieldReceiptLog.shared.allReceipts()"));
  const doc = read("docs/phone-control-alpha.md");
  assert.ok(doc.includes("not built"));
  assert.ok(doc.includes("App Store-safe"));
  const trainDoc = read("docs/train-your-gus.md");
  assert.ok(trainDoc.includes("dataset-dpo.jsonl"));
});
