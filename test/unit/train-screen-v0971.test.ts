/**
 * v0.99.0 Train Your GUS in-app (Mac Settings) — Glenn 2026-12-21:
 * the CLI is too technical for the average person; no terminal UI
 * in GUS, buttons/forms only. Service behavior over a real vault
 * plus pins that the pane, routes, and shelf wiring exist.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { TrainingVault } from "../../packages/training/src/index.js";
import { TrainingService } from "../../packages/control-plane/src/training-service.js";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const service = () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-train-screen-"));
  const downloads = mkdtempSync(join(tmpdir(), "gus-downloads-"));
  return { svc: new TrainingService(new TrainingVault(dir), downloads), downloads };
};

test("add counts approved/exportable; drafts and secrets handled plainly", () => {
  const { svc } = service();
  assert.equal(svc.add({ useCase: "support-inbox", question: "Hours?", answer: "Mon-Fri 9-5.", approved: true, consent: true }).ok, true);
  assert.equal(svc.add({ useCase: "support-inbox", question: "Draft?", answer: "Later.", approved: false, consent: false }).ok, true);
  const secret = svc.add({ useCase: "x", question: "key?", answer: "api_key = abcdefghijklmnop", approved: true, consent: true });
  assert.equal(secret.ok, false);
  assert.match(secret.detail, /not saved/);
  assert.equal(svc.add({ useCase: "", question: " ", answer: "a", approved: true, consent: true }).ok, false);
  const s = svc.status();
  assert.equal(s.total, 2); // secret + empty never stored
  assert.equal(s.approved, 1);
  assert.equal(s.exportable, 1);
  assert.equal(s.recent[0].question, "Draft?"); // newest first
  assert.deepEqual(s.runs, []);
});

test("export writes dataset+manifest to a timestamped Downloads folder", () => {
  const { svc, downloads } = service();
  assert.equal(svc.exportDataset().ok, false); // nothing approved yet
  svc.add({ useCase: "support-inbox", question: "Hours?", answer: "Mon-Fri 9-5.", approved: true, consent: true });
  svc.add({ useCase: "support-inbox", question: "Draft?", answer: "Later.", approved: false, consent: true });
  const r = svc.exportDataset(new Date("2026-12-21T20:30:00Z"));
  assert.equal(r.ok, true);
  const out = join(downloads, "GUS-Training-Export-20261221-203000");
  assert.ok(r.detail.includes(out));
  assert.ok(existsSync(join(out, "dataset.jsonl")));
  const manifest = JSON.parse(readFileSync(join(out, "manifest.json"), "utf8"));
  assert.equal(manifest.count, 1); // draft never exports
  assert.equal(manifest.hash.length, 64);
  assert.ok(readFileSync(join(out, "dataset.jsonl"), "utf8").includes("Mon-Fri 9-5."));
  const last = svc.status().lastExport;
  assert.equal(last?.path, out);
  assert.equal(last?.count, 1);
});

test("runs list ranks by improvement over base", () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-train-runs-"));
  const vault = new TrainingVault(dir);
  const base = { useCase: "support", datasetHash: "abc", method: "sft" as const, tool: "Unsloth" };
  vault.recordRun({ ...base, baseModel: "llama3.2:3b", outputModel: "gus-a", evalScore: 0.85, baseScore: 0.78, promoted: false });
  vault.recordRun({ ...base, baseModel: "gemma3:4b", outputModel: "gus-b", evalScore: 0.91, baseScore: 0.80, promoted: true });
  const runs = new TrainingService(vault, dir).status().runs;
  assert.deepEqual(runs.map((r) => r.outputModel), ["gus-b", "gus-a"]);
  assert.ok(Math.abs((runs[0].improvement ?? 0) - 0.11) < 1e-9);
});

test("panel routes + backend wiring exist, unwired answers 501", () => {
  const server = read("packages/panel/src/server.ts");
  assert.ok(server.includes('path === "/api/training/add"'));
  assert.ok(server.includes('path === "/api/training/export"'));
  assert.ok(server.includes("Train Your GUS isn't wired"));
  const main = read("packages/control-plane/src/main.ts");
  assert.ok(main.includes("training: { ...training.status(),"));
  assert.ok(main.includes("trainingAdd: async (input) => training.add(input)"));
  assert.ok(main.includes('join(homedir(), ".gus", "training")'));
  assert.ok(read("packages/control-plane/package.json").includes('"@gus/training"'));
  assert.ok(read("packages/control-plane/tsconfig.json").includes('"../training"'));
});

test("Mac pane: shelved under Brain & Models, plain words, no terminal", () => {
  const win = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
  assert.ok(win.includes("case .brainAndModels: return [.provider, .train]"));
  assert.ok(win.includes('case .train: return "Train Your GUS"'));
  assert.ok(win.includes('case .train: return "graduationcap"'));
  assert.ok(win.includes("case .train: SettingsTrainView(model: model)"));
  assert.ok(win.includes('act("/api/training/add"'));
  assert.ok(win.includes('act("/api/training/export")'));
  const view = read("hosts/mac-app/Sources/GusApp/SettingsTrainView.swift");
  for (const words of ["Add an example by hand", "Approved — this example is good to learn from",
    "Consent — I agree this example may be used for training",
    "Export training data", "Recent examples", "Trained models",
    "ready to export", "No trained models yet"]) {
    assert.ok(view.includes(words), words);
  }
  assert.ok(!/Process\(|NSTask|shell/.test(view), "no terminal/shell in the pane");
  assert.ok(read("packages/panel/src/help.ts").includes('id: "train-your-gus"'));
  assert.ok(read("docs/train-your-gus.md").includes("Settings → Brain & Models → Train Your"));
});

test("version 0.100.21 in every spot, build 87", () => {
  assert.ok(read("package.json").includes('"version": "0.100.45"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.45"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.45;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 122;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.45"').length - 1, 2);
});
