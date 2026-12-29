/**
 * v0.99.0 Train Your GUS v1 — Training Data Vault.
 * Store held separately, approved+consented-only export by default,
 * filter/export/import round-trip, run registry + compare ranking.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { TrainingVault, scanExample } from "../../packages/training/src/index.js";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const vault = () => new TrainingVault(mkdtempSync(join(tmpdir(), "gus-training-")));
const msg = (u: string, a: string) => [
  { role: "user" as const, content: u }, { role: "assistant" as const, content: a }];

test("export defaults to approved + consented + unblocked only", () => {
  const v = vault();
  v.addExample({ source: "manual", useCase: "support", tags: [], methods: ["sft"],
    messages: msg("hours?", "9-5"), approved: true, consent: true });
  v.addExample({ source: "chat", useCase: "support", tags: [], methods: ["sft"],
    messages: msg("unapproved", "x"), approved: false, consent: true });
  v.addExample({ source: "chat", useCase: "support", tags: [], methods: ["sft"],
    messages: msg("no consent", "x"), approved: true, consent: false });
  v.addExample({ source: "manual", useCase: "support", tags: [], methods: ["sft"],
    messages: msg("key?", "api_key = sk-1234567890abcdefghij"), approved: true, consent: true });
  const { jsonl, manifest } = v.exportDataset({ useCase: "support" });
  assert.equal(manifest.count, 1);
  assert.ok(jsonl.includes("9-5") && !jsonl.includes("sk-"));
  assert.equal(manifest.hash.length, 64);
});

test("filters by useCase/tag/method/source/date and import round-trips", () => {
  const v = vault();
  v.addExample({ source: "receipt", useCase: "support", tags: ["hours"], methods: ["sft", "eval"],
    messages: msg("hours?", "9-5"), approved: true, consent: true, created: "2026-12-01T00:00:00Z" });
  v.addExample({ source: "manual", useCase: "sales", tags: ["pricing"], methods: ["dpo"],
    messages: msg("price?", "$400"), rejected: "dunno", approved: true, consent: true,
    created: "2026-12-20T00:00:00Z" });
  assert.equal(v.listExamples({ tag: "hours" }).length, 1);
  assert.equal(v.listExamples({ method: "dpo" }).length, 1);
  assert.equal(v.listExamples({ source: "receipt" }).length, 1);
  assert.equal(v.listExamples({ from: "2026-12-10T00:00:00Z" }).length, 1);
  const { jsonl } = v.exportDataset({});
  const v2 = vault();
  const added = v2.importJsonl(jsonl, { useCase: "support" });
  assert.equal(added.length, 2);
  assert.ok(added.every((e) => !e.approved)); // import never auto-approves
});

test("compare ranks runs per use case by held-out improvement", () => {
  const v = vault();
  const base = { useCase: "support", datasetHash: "abc", method: "sft" as const, tool: "Unsloth" };
  v.recordRun({ ...base, baseModel: "llama3.2:3b", outputModel: "gus-a", evalScore: 0.85, baseScore: 0.78, promoted: false });
  v.recordRun({ ...base, baseModel: "gemma3:4b", outputModel: "gus-b", evalScore: 0.91, baseScore: 0.80, promoted: true });
  v.recordRun({ ...base, useCase: "sales", baseModel: "phi4", outputModel: "gus-c", evalScore: 0.99, baseScore: 0.5, promoted: false });
  const ranked = v.compareRuns("support");
  assert.deepEqual(ranked.map((r) => r.outputModel), ["gus-b", "gus-a"]);
  assert.ok(Math.abs((ranked[0].improvement ?? 0) - 0.11) < 1e-9);
});

test("secret scan blocks credential shapes", () => {
  assert.equal(scanExample(msg("hi", "hello")), "allow");
  assert.equal(scanExample(msg("hi", "token: abcdefghijklmnop")), "block");
});

test("package wired into workspaces, build, and Mac DMG payload", () => {
  assert.ok(read("package.json").includes('"packages/training"'));
  assert.ok(read("hosts/mac-app/build-dmg.sh").includes("training"));
  assert.ok(read("docs/train-your-gus.md").includes("Frontier for heavy lifting"));
});

test("version 0.100.21 in every spot, build 87", () => {
  assert.ok(read("package.json").includes('"version": "0.100.32"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.32"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.32;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 109;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.32"').length - 1, 2);
});
