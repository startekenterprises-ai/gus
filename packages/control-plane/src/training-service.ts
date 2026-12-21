/**
 * Train Your GUS, in-app (v0.97.1) — the button-and-form surface
 * over the @gus/training vault, so nobody needs Terminal to add
 * an example or export a dataset. Glenn's direction 2026-12-21:
 * the CLI is too technical for the average person, and GUS does
 * not grow a terminal UI (not Codex) — plain forms only.
 *
 * Rules are the vault's, unchanged: only approved + consented +
 * Shield-unblocked examples export. Secret-shaped text is refused
 * at the door here (never stored), which is stricter than the
 * vault's store-but-never-export, and kinder in a form.
 */
import { homedir } from "node:os";
import { join } from "node:path";
import { TrainingVault, scanExample } from "@gus/training";
import type {
  PanelActionResult,
  PanelTrainingData,
} from "@gus/panel";

export interface TrainingAddInput {
  useCase: string;
  question: string;
  answer: string;
  approved: boolean;
  consent: boolean;
}

export class TrainingService {
  private lastExport?: PanelTrainingData["lastExport"];

  constructor(
    private vault: TrainingVault,
    private downloadsDir: string = join(homedir(), "Downloads"),
  ) {}

  status(): PanelTrainingData {
    const all = this.vault.listExamples();
    const recent = [...all].reverse().slice(0, 10).map((ex) => ({
      id: ex.id,
      created: ex.created,
      useCase: ex.useCase,
      question: (ex.messages.find((m) => m.role === "user")?.content ?? "").slice(0, 120),
      approved: ex.approved,
      consent: ex.consent,
      shieldScan: ex.shieldScan,
    }));
    const runs = this.vault.listRuns()
      .map((r) => ({
        id: r.id,
        created: r.created,
        useCase: r.useCase,
        baseModel: r.baseModel,
        outputModel: r.outputModel,
        evalScore: r.evalScore,
        baseScore: r.baseScore,
        improvement: r.evalScore !== undefined && r.baseScore !== undefined
          ? r.evalScore - r.baseScore : undefined,
        promoted: r.promoted,
      }))
      .sort((a, b) =>
        (b.improvement ?? -Infinity) - (a.improvement ?? -Infinity) ||
        (b.evalScore ?? -Infinity) - (a.evalScore ?? -Infinity));
    return {
      total: all.length,
      approved: all.filter((ex) => ex.approved).length,
      exportable: all.filter(
        (ex) => ex.approved && ex.consent && ex.shieldScan !== "block").length,
      recent,
      runs,
      lastExport: this.lastExport,
    };
  }

  add(input: TrainingAddInput): PanelActionResult {
    const question = input.question.trim();
    const answer = input.answer.trim();
    const useCase = input.useCase.trim() || "general";
    if (!question || !answer) {
      return { ok: false, detail: "Add both a question and the answer you want GUS to learn — nothing was saved." };
    }
    const messages = [
      { role: "user" as const, content: question },
      { role: "assistant" as const, content: answer },
    ];
    if (scanExample(messages) === "block") {
      return {
        ok: false,
        detail: "That looks like it contains a secret (a key, password, or similar), so it was not saved. Training examples should never hold secrets.",
      };
    }
    this.vault.addExample({
      source: "manual",
      useCase,
      tags: [],
      methods: ["sft"],
      messages,
      approved: input.approved,
      consent: input.consent,
    });
    const s = this.status();
    return {
      ok: true,
      detail: input.approved && input.consent
        ? `Saved. You now have ${s.total} example(s), ${s.exportable} ready to export.`
        : `Saved as a draft. It will not export until it is both approved and consented — ${s.exportable} example(s) are ready to export now.`,
    };
  }

  /** Export approved+consented examples to a timestamped folder
   *  in Downloads, where a person can actually find it. */
  exportDataset(now: Date = new Date()): PanelActionResult {
    const ready = this.status().exportable;
    if (ready === 0) {
      return {
        ok: false,
        detail: "Nothing to export yet — an example exports only when it is approved, consented, and passes the secret check. Add one above with both switches on.",
      };
    }
    const stamp = now.toISOString().replace(/[-:]/g, "").replace("T", "-").slice(0, 15);
    const outDir = join(this.downloadsDir, `GUS-Training-Export-${stamp}`);
    const manifest = this.vault.writeExport(outDir, { method: "sft" });
    this.lastExport = {
      path: outDir,
      count: manifest.count,
      hash: manifest.hash,
      created: manifest.created,
    };
    return {
      ok: true,
      detail: `Exported ${manifest.count} example(s) to ${outDir} (dataset.jsonl + manifest.json, dataset hash ${manifest.hash.slice(0, 12)}…). That file can train a model anywhere — Unsloth on a GPU machine, or upload it where you train — and GUS can load the trained model back.`,
    };
  }
}
