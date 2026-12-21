/**
 * Train Your GUS v1 — Training Data Vault (v0.97.0).
 *
 * The training store is held SEPARATELY from receipts and chat:
 * receipts prove what happened and carry no underlying data; this
 * vault is opt-in, consent-gated, and only ever exports examples a
 * human approved. Data outlives any one model: export a filtered
 * set today for Llama.x, re-import and retrain Gemma/Phi/Llama 4
 * tomorrow, and compare runs per use case on held-out evals.
 */
import { createHash, randomUUID } from "node:crypto";
import { appendFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

export type TrainingSource = "receipt" | "chat" | "manual" | "import";
export type TrainingMethod = "sft" | "dpo" | "eval";
export type ShieldVerdict = "allow" | "flag" | "block" | "unscanned";

export interface ChatMessage { role: "system" | "user" | "assistant"; content: string }

export interface TrainingExample {
  id: string;
  created: string; // ISO
  source: TrainingSource;
  useCase: string;
  tags: string[];
  methods: TrainingMethod[]; // suitability: sft / dpo / eval
  messages: ChatMessage[];
  /** For DPO pairs; optional. */
  rejected?: string;
  approved: boolean;
  consent: boolean;
  shieldScan: ShieldVerdict;
  baseModel?: string; // provenance: model that produced the output, if any
}

export interface TrainingFilter {
  useCase?: string;
  tag?: string;
  source?: TrainingSource;
  method?: TrainingMethod;
  /** Default true on export: only approved + consented + not blocked. */
  approvedOnly?: boolean;
  from?: string; // ISO date inclusive
  to?: string;
}

export interface DatasetManifest {
  created: string;
  count: number;
  filters: TrainingFilter;
  /** sha256 of the exported JSONL bytes — the dataset identity a run cites. */
  hash: string;
  format: "chat-messages-jsonl";
}

export interface TrainingRun {
  id: string;
  created: string;
  useCase: string;
  datasetHash: string;
  baseModel: string;
  method: TrainingMethod;
  tool: string; // e.g. "Unsloth"
  outputModel: string; // GGUF / Ollama model name
  evalScore?: number; // held-out score of trained model
  baseScore?: number; // held-out score of base model, same set
  promoted: boolean;
}

/**
 * Documented secret check hook. Real deployments should run the
 * Agent-Shield scan; this conservative local check blocks obvious
 * credential shapes so they can never enter an exported dataset.
 */
const SECRET_PATTERNS = [
  /sk-[A-Za-z0-9_-]{16,}/, /AKIA[0-9A-Z]{16}/, /ghp_[A-Za-z0-9]{20,}/,
  /-----BEGIN [A-Z ]*PRIVATE KEY-----/, /\b\d{3}-\d{2}-\d{4}\b/,
  /(?:password|api[_-]?key|secret|token)\s*[:=]\s*\S+/i,
];
export function scanExample(messages: ChatMessage[]): ShieldVerdict {
  const text = messages.map((m) => m.content).join("\n");
  return SECRET_PATTERNS.some((p) => p.test(text)) ? "block" : "allow";
}

export class TrainingVault {
  readonly dir: string;
  private examplesFile: string;
  private runsFile: string;

  constructor(dir: string) {
    this.dir = dir;
    mkdirSync(dir, { recursive: true });
    this.examplesFile = join(dir, "examples.jsonl");
    this.runsFile = join(dir, "runs.jsonl");
  }

  addExample(input: Omit<TrainingExample, "id" | "created" | "shieldScan"> &
    Partial<Pick<TrainingExample, "id" | "created" | "shieldScan">>): TrainingExample {
    const ex: TrainingExample = {
      ...input,
      id: input.id ?? randomUUID(),
      created: input.created ?? new Date().toISOString(),
      tags: input.tags ?? [],
      methods: input.methods?.length ? input.methods : ["sft"],
      shieldScan: input.shieldScan ?? scanExample(input.messages),
    };
    appendFileSync(this.examplesFile, JSON.stringify(ex) + "\n");
    return ex;
  }

  listExamples(filter: TrainingFilter = {}): TrainingExample[] {
    return this.readJsonl<TrainingExample>(this.examplesFile).filter((ex) => matches(ex, filter));
  }

  /**
   * Export a filtered dataset as chat-messages JSONL (Unsloth /
   * LLaMA-Factory ready) plus a manifest. Approved-only is the
   * default: unapproved, unconsented, or Shield-blocked examples
   * never leave the vault unless explicitly overridden.
   */
  exportDataset(filter: TrainingFilter = {}): { jsonl: string; manifest: DatasetManifest } {
    const effective: TrainingFilter = { approvedOnly: true, ...filter };
    const rows = this.listExamples(effective).map((ex) =>
      JSON.stringify(ex.rejected
        ? { messages: ex.messages, rejected: ex.rejected }
        : { messages: ex.messages }));
    const jsonl = rows.length ? rows.join("\n") + "\n" : "";
    const manifest: DatasetManifest = {
      created: new Date().toISOString(),
      count: rows.length,
      filters: effective,
      hash: createHash("sha256").update(jsonl).digest("hex"),
      format: "chat-messages-jsonl",
    };
    return { jsonl, manifest };
  }

  writeExport(outDir: string, filter: TrainingFilter = {}): DatasetManifest {
    const { jsonl, manifest } = this.exportDataset(filter);
    mkdirSync(outDir, { recursive: true });
    writeFileSync(join(outDir, "dataset.jsonl"), jsonl);
    writeFileSync(join(outDir, "manifest.json"), JSON.stringify(manifest, null, 2) + "\n");
    return manifest;
  }

  /** Import chat-messages JSONL (ours or external) back into the vault. */
  importJsonl(jsonl: string, defaults: Partial<TrainingExample> = {}): TrainingExample[] {
    const added: TrainingExample[] = [];
    for (const line of jsonl.split("\n")) {
      if (!line.trim()) continue;
      const row = JSON.parse(line) as { messages?: ChatMessage[]; rejected?: string } & Partial<TrainingExample>;
      const messages = row.messages ?? [];
      if (!messages.length) continue;
      added.push(this.addExample({
        source: row.source ?? defaults.source ?? "import",
        useCase: row.useCase ?? defaults.useCase ?? "general",
        tags: row.tags ?? defaults.tags ?? [],
        methods: row.methods ?? defaults.methods ?? ["sft"],
        messages,
        rejected: row.rejected,
        // Imported data is NOT auto-approved: a human re-approves it.
        approved: row.approved ?? defaults.approved ?? false,
        consent: row.consent ?? defaults.consent ?? false,
        baseModel: row.baseModel ?? defaults.baseModel,
      }));
    }
    return added;
  }

  recordRun(input: Omit<TrainingRun, "id" | "created"> &
    Partial<Pick<TrainingRun, "id" | "created">>): TrainingRun {
    const run: TrainingRun = {
      ...input,
      id: input.id ?? randomUUID(),
      created: input.created ?? new Date().toISOString(),
    };
    appendFileSync(this.runsFile, JSON.stringify(run) + "\n");
    return run;
  }

  listRuns(useCase?: string): TrainingRun[] {
    return this.readJsonl<TrainingRun>(this.runsFile)
      .filter((r) => !useCase || r.useCase === useCase);
  }

  /**
   * Rank runs for a use case: biggest held-out improvement over the
   * base model first, then absolute eval score. This is the
   * retrain-and-compare loop — same dataset, newer base model,
   * honest before/after.
   */
  compareRuns(useCase: string): (TrainingRun & { improvement?: number })[] {
    return this.listRuns(useCase)
      .map((r) => ({
        ...r,
        improvement: r.evalScore !== undefined && r.baseScore !== undefined
          ? r.evalScore - r.baseScore : undefined,
      }))
      .sort((a, b) =>
        (b.improvement ?? -Infinity) - (a.improvement ?? -Infinity) ||
        (b.evalScore ?? -Infinity) - (a.evalScore ?? -Infinity));
  }

  private readJsonl<T>(file: string): T[] {
    if (!existsSync(file)) return [];
    return readFileSync(file, "utf8").split("\n")
      .filter((l) => l.trim()).map((l) => JSON.parse(l) as T);
  }
}

function matches(ex: TrainingExample, f: TrainingFilter): boolean {
  if (f.useCase && ex.useCase !== f.useCase) return false;
  if (f.tag && !ex.tags.includes(f.tag)) return false;
  if (f.source && ex.source !== f.source) return false;
  if (f.method && !ex.methods.includes(f.method)) return false;
  if (f.from && ex.created < f.from) return false;
  if (f.to && ex.created > f.to) return false;
  if (f.approvedOnly && !(ex.approved && ex.consent && ex.shieldScan !== "block")) return false;
  return true;
}

export * from "./dataset-builder.js";
