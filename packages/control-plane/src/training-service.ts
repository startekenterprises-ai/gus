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
import { TrainingVault, scanExample, buildDataset, datasetCounts, type DatasetFilter } from "@gus/training";
import { mkdirSync, writeFileSync } from "node:fs";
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
    /** v0.98.0: control-plane state dir — receipts + chat live here. */
    private stateDir?: string,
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
      builder: this.stateDir ? datasetCounts(this.stateDir) : undefined,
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

  /**
   * v0.98.0 dataset builder: filter receipts/chats, preview
   * redacted examples (consent required), approve the batch,
   * export Unsloth SFT (+ DPO where pairs exist) to Downloads.
   * No consent or no approval = counts only, nothing written.
   */
  build(input: TrainingBuildInput): PanelActionResult & {
    preview?: { useCase: string; user: string; assistant: string }[];
    counts?: { matched: number; resolvable: number; metadataOnly: number };
  } {
    if (!this.stateDir) {
      return { ok: false, detail: "Dataset builder isn't wired to the state dir in this deployment." };
    }
    const filter: DatasetFilter = {
      source: input.source as DatasetFilter["source"],
      useCase: input.useCase, verdict: input.verdict, persona: input.persona,
      fromTs: input.days ? Date.now() - input.days * 86_400_000 : undefined,
    };
    const counts = datasetCounts(this.stateDir, filter);
    if (!input.consent) {
      return {
        ok: true, counts,
        detail: `${counts.matched} receipt/chat record(s) match — ${counts.resolvable} can resolve to a local exchange, ${counts.metadataOnly} are metadata-only (receipts carry no content, by design). Turn on consent to preview redacted examples; nothing was read or written.`,
      };
    }
    const built = buildDataset(this.stateDir, {
      filter, consent: true, approved: input.approved || !!input.previewOnly,
    });
    if (input.previewOnly || !input.approved) {
      return {
        ok: true, counts, preview: built.preview,
        detail: `Preview: ${built.manifest.examplesResolved} redacted example(s) ready (${built.manifest.dpoCount} preference pair(s)), ${built.manifest.metadataOnly} metadata-only, ${built.manifest.redaction.secretsRefused} refused for secret shapes. Approve the batch to export.`,
      };
    }
    if (built.manifest.sftCount === 0) {
      return { ok: false, counts, preview: built.preview,
        detail: "Nothing to export — no selected record resolved to an approved local exchange. Widen the filters or check consent." };
    }
    const stamp = new Date().toISOString().replace(/[-:]/g, "").replace("T", "-").slice(0, 15);
    const outDir = join(this.downloadsDir, `GUS-Training-Export-${stamp}`);
    mkdirSync(outDir, { recursive: true });
    writeFileSync(join(outDir, "dataset.jsonl"), built.sftJsonl);
    if (built.dpoJsonl) writeFileSync(join(outDir, "dataset-dpo.jsonl"), built.dpoJsonl);
    writeFileSync(join(outDir, "manifest.json"),
      JSON.stringify(built.manifest, null, 2) + "\n");
    this.lastExport = { path: outDir, count: built.manifest.sftCount,
      hash: built.manifest.hash, created: built.manifest.created };
    return {
      ok: true, counts, preview: built.preview,
      detail: `Exported ${built.manifest.sftCount} SFT example(s)${built.manifest.dpoCount ? ` + ${built.manifest.dpoCount} DPO pair(s)` : ""} to ${outDir}. Identifiers were salted; ${built.manifest.metadataOnly} metadata-only receipt(s) were counted, never fabricated. Train anywhere (Unsloth), then load the model back into GUS.`,
    };
  }
}

export interface TrainingBuildInput {
  source?: string; useCase?: string; verdict?: string; persona?: string;
  days?: number; consent: boolean; approved: boolean; previewOnly?: boolean;
}
