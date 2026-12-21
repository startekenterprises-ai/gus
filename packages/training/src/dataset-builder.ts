/**
 * Train Your GUS v2 — dataset builder (v0.98.0).
 *
 * Glenn's direction 2026-12-21: the manual Q/A form was the wrong
 * shape. The dataset should be built FROM what GUS already did —
 * receipts and chats — filtered, then exported in the format
 * Unsloth eats.
 *
 * Design truth, kept honest:
 *  - Receipts (gate.jsonl / receipts.jsonl) carry metadata only:
 *    verdict, surface, hash, cost, timestamps, pointers. They do
 *    NOT carry the underlying words, by design (Glenn's framing:
 *    a receipt tells you where to look, it is not the data).
 *  - Training examples need actual exchanges, which live in the
 *    local chat transcript (chat.jsonl, SyncedChatMessage lines:
 *    direction in/out + text).
 *  - So the builder is two-step: (1) browse/filter the receipt
 *    index and chat exchanges by date, use case/topic, persona,
 *    verdict, model, source — counts only, no content leaves;
 *    (2) ONLY with an explicit consent toggle, resolve selected
 *    items to their local exchanges, redact/salt identifiers,
 *    preview the redacted result, approve the batch, export.
 *  - A receipt whose exchange cannot be resolved is counted
 *    honestly as metadata-only. An example is never fabricated.
 *
 * Export formats (what Unsloth/TRL actually expect):
 *  - SFT: JSONL rows {"messages":[{role:system},{role:user},
 *    {role:assistant}]} — Unsloth's standard chat format.
 *  - DPO: JSONL rows {"prompt":[...messages...],
 *    "chosen":[...messages...],"rejected":[...messages...]} —
 *    TRL DPOTrainer conversational format, which Unsloth wraps.
 *    Only emitted where a corrected/rejected answer exists.
 */
import { createHash } from "node:crypto";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { scanExample, type ChatMessage } from "./index.js";

/** One receipt-index row: metadata only, never content. */
export interface ReceiptIndexEntry {
  id: string;
  ts: number;
  source: "gate" | "receipts" | "chat";
  /** High-level topic/use case when the record names one. */
  useCase: string;
  persona?: string;
  verdict?: string; // allow | flag | block | state string
  model?: string;
  costUsd?: number;
  /** Pointer back to the local record (job id / message id). */
  pointer?: string;
  /** True when a local exchange exists to resolve to. */
  resolvable: boolean;
}

export interface DatasetFilter {
  source?: ReceiptIndexEntry["source"];
  useCase?: string;
  persona?: string;
  verdict?: string;
  model?: string;
  fromTs?: number;
  toTs?: number;
  /** Only items whose exchange can be resolved locally. */
  resolvableOnly?: boolean;
}

export interface ChatExchange {
  id: string;
  ts: number;
  useCase: string;
  persona?: string;
  user: string;
  assistant: string;
  /** A corrected-away answer, when one was recorded (DPO). */
  rejected?: string;
}

export interface RedactionReport {
  emails: number;
  phones: number;
  urls: number;
  ips: number;
  cards: number;
  names: number;
  secretsRefused: number;
}

export interface BuiltDataset {
  sftJsonl: string;
  dpoJsonl: string;
  manifest: {
    created: string;
    format: "unsloth-sft-messages-jsonl + trl-dpo-conversational-jsonl";
    filters: DatasetFilter;
    receiptsMatched: number;
    examplesResolved: number;
    metadataOnly: number;
    sftCount: number;
    dpoCount: number;
    redaction: RedactionReport;
    consent: boolean;
    hash: string;
  };
  /** Redacted, truncated previews for the approval screen. */
  preview: { useCase: string; user: string; assistant: string }[];
}

const readJsonl = (path: string): Record<string, unknown>[] => {
  if (!existsSync(path)) return [];
  const out: Record<string, unknown>[] = [];
  for (const line of readFileSync(path, "utf8").split("\n")) {
    if (!line.trim()) continue;
    try { out.push(JSON.parse(line) as Record<string, unknown>); } catch { /* skip torn line */ }
  }
  return out;
};

const str = (v: unknown): string | undefined =>
  typeof v === "string" && v ? v : undefined;
const num = (v: unknown): number | undefined =>
  typeof v === "number" && Number.isFinite(v) ? v : undefined;

/**
 * Pair chat.jsonl in/out lines into exchanges. Sequential pairing:
 * an "in" line followed by the next "out" line is one exchange.
 * Tombstone/reaction lines (no direction/text pair) are skipped.
 */
export function chatExchanges(stateDir: string): ChatExchange[] {
  const lines = readJsonl(join(stateDir, "chat.jsonl"));
  const out: ChatExchange[] = [];
  let pending: Record<string, unknown> | undefined;
  for (const l of lines) {
    const dir = str(l.direction);
    const text = str(l.text);
    if (!text || (dir !== "in" && dir !== "out")) continue;
    if (dir === "in") { pending = l; continue; }
    if (!pending) continue;
    out.push({
      id: str(pending.id) ?? `chat-${out.length}`,
      ts: num(pending.ts) ?? num(l.ts) ?? 0,
      useCase: str(pending.useCase) ?? str(l.useCase) ?? "chat",
      persona: str(pending.persona) ?? str(l.persona),
      user: String(pending.text),
      assistant: text,
      rejected: str(l.rejected) ?? str(pending.rejected),
    });
    pending = undefined;
  }
  return out;
}

/**
 * The receipt index: gate.jsonl (Shield decisions) +
 * receipts.jsonl (settlement receipts) + chat exchanges, as
 * metadata rows. Content is never copied into the index.
 */
export function receiptIndex(stateDir: string): ReceiptIndexEntry[] {
  const entries: ReceiptIndexEntry[] = [];
  const exchanges = chatExchanges(stateDir);
  const exchangeIds = new Set(exchanges.map((e) => e.id));
  for (const g of readJsonl(join(stateDir, "gate.jsonl"))) {
    entries.push({
      id: str(g.receiptId) ?? `gate-${entries.length}`,
      ts: num(g.ts) ?? 0,
      source: "gate",
      useCase: str(g.useCase) ?? str(g.surface) ?? "shield-scan",
      persona: str(g.persona),
      verdict: str(g.verdict) ?? str(g.action),
      model: str(g.model),
      pointer: str(g.jobId),
      resolvable: !!str(g.jobId) && exchangeIds.has(String(g.jobId)),
    });
  }
  for (const r of readJsonl(join(stateDir, "receipts.jsonl"))) {
    entries.push({
      id: str(r.receiptId) ?? str(r.id) ?? `rcpt-${entries.length}`,
      ts: num(r.issuedAt) ?? num(r.ts) ?? 0,
      source: "receipts",
      useCase: str(r.useCase) ?? str(r.kind) ?? "receipt",
      persona: str(r.persona),
      verdict: str(r.state) ?? str(r.verdict),
      model: str(r.model),
      costUsd: num(r.costUsd),
      pointer: str(r.jobId),
      resolvable: !!str(r.jobId) && exchangeIds.has(String(r.jobId)),
    });
  }
  for (const e of exchanges) {
    entries.push({
      id: e.id, ts: e.ts, source: "chat", useCase: e.useCase,
      persona: e.persona, pointer: e.id, resolvable: true,
    });
  }
  return entries.sort((a, b) => a.ts - b.ts);
}

export function filterIndex(
  entries: ReceiptIndexEntry[], f: DatasetFilter,
): ReceiptIndexEntry[] {
  return entries.filter((e) =>
    (!f.source || e.source === f.source) &&
    (!f.useCase || e.useCase === f.useCase) &&
    (!f.persona || e.persona === f.persona) &&
    (!f.verdict || e.verdict === f.verdict) &&
    (!f.model || e.model === f.model) &&
    (f.fromTs === undefined || e.ts >= f.fromTs) &&
    (f.toTs === undefined || e.ts <= f.toTs) &&
    (!f.resolvableOnly || e.resolvable));
}

/** Salted placeholder: stable within a dataset, useless outside it. */
const salted = (kind: string, value: string, salt: string): string =>
  `[${kind}-${createHash("sha256").update(salt + value.toLowerCase()).digest("hex").slice(0, 6)}]`;

const REDACTORS: { key: keyof RedactionReport; re: RegExp; kind: string }[] = [
  { key: "emails", re: /[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, kind: "email" },
  { key: "phones", re: /(?:\+?1[\s.-]?)?\(?\d{3}\)?[\s.-]\d{3}[\s.-]\d{4}\b/g, kind: "phone" },
  { key: "cards", re: /\b(?:\d[ -]?){13,16}\b/g, kind: "card" },
  { key: "ips", re: /\b(?:\d{1,3}\.){3}\d{1,3}\b/g, kind: "ip" },
  { key: "urls", re: /https?:\/\/[^\s)]+/g, kind: "url" },
];

/**
 * Redact identifiers from one text. Emails/phones/cards/IPs/URLs
 * become salted placeholders (same person = same placeholder
 * within the dataset, so the model still learns structure).
 * Caller-supplied known names are salted the same way.
 */
export function redactText(
  text: string, salt: string, knownNames: string[] = [],
): { text: string; counts: Partial<RedactionReport> } {
  const counts: Partial<RedactionReport> = {};
  let out = text;
  for (const { key, re, kind } of REDACTORS) {
    out = out.replace(re, (m) => {
      counts[key] = (counts[key] ?? 0) + 1;
      return salted(kind, m, salt);
    });
  }
  for (const name of knownNames.filter((n) => n.trim().length > 1)) {
    const re = new RegExp(`\\b${name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\b`, "gi");
    out = out.replace(re, (m) => {
      counts.names = (counts.names ?? 0) + 1;
      return salted("name", m, salt);
    });
  }
  return { text: out, counts };
}

export interface BuildOptions {
  filter?: DatasetFilter;
  /** Explicit consent to resolve receipts/chats to content.
   *  Without it, NO content is read into the dataset — the
   *  manifest still reports matched counts. */
  consent: boolean;
  /** Batch approval: the operator reviewed the redacted preview. */
  approved: boolean;
  knownNames?: string[];
  systemPrompt?: string;
  salt?: string;
}

/**
 * Build a dataset from the state dir. Consent gate is absolute:
 * consent=false or approved=false yields counts + empty JSONL.
 * Secret-shaped exchanges are refused whole, never redacted-and-
 * shipped. Metadata-only receipts are counted, never fabricated.
 */
export function buildDataset(stateDir: string, opts: BuildOptions): BuiltDataset {
  const filter = opts.filter ?? {};
  const index = filterIndex(receiptIndex(stateDir), filter);
  const exchanges = new Map(chatExchanges(stateDir).map((e) => [e.id, e]));
  const salt = opts.salt ?? createHash("sha256")
    .update(stateDir + new Date().toISOString().slice(0, 10)).digest("hex");
  const redaction: RedactionReport = {
    emails: 0, phones: 0, urls: 0, ips: 0, cards: 0, names: 0, secretsRefused: 0,
  };
  const sftRows: string[] = [];
  const dpoRows: string[] = [];
  const preview: BuiltDataset["preview"] = [];
  let resolved = 0;
  let metadataOnly = 0;
  const seen = new Set<string>();

  if (opts.consent && opts.approved) {
    for (const entry of index) {
      const ex = entry.pointer ? exchanges.get(entry.pointer) : undefined;
      if (!ex) { metadataOnly++; continue; }
      if (seen.has(ex.id)) continue;
      seen.add(ex.id);
      const raw: ChatMessage[] = [
        { role: "user", content: ex.user },
        { role: "assistant", content: ex.assistant },
      ];
      if (scanExample(raw) === "block" ||
          (ex.rejected && scanExample([{ role: "assistant", content: ex.rejected }]) === "block")) {
        redaction.secretsRefused++;
        continue;
      }
      const clean = (t: string): string => {
        const r = redactText(t, salt, opts.knownNames);
        for (const [k, v] of Object.entries(r.counts)) {
          redaction[k as keyof RedactionReport] += v ?? 0;
        }
        return r.text;
      };
      const user = clean(ex.user);
      const assistant = clean(ex.assistant);
      const messages: ChatMessage[] = [
        ...(opts.systemPrompt
          ? [{ role: "system" as const, content: opts.systemPrompt }] : []),
        { role: "user", content: user },
        { role: "assistant", content: assistant },
      ];
      sftRows.push(JSON.stringify({ messages }));
      if (ex.rejected) {
        const prompt = messages.slice(0, -1);
        dpoRows.push(JSON.stringify({
          prompt,
          chosen: [{ role: "assistant", content: assistant }],
          rejected: [{ role: "assistant", content: clean(ex.rejected) }],
        }));
      }
      resolved++;
      if (preview.length < 10) {
        preview.push({
          useCase: ex.useCase,
          user: user.slice(0, 160),
          assistant: assistant.slice(0, 160),
        });
      }
    }
  } else {
    metadataOnly = index.filter((e) => !e.resolvable).length;
  }

  const sftJsonl = sftRows.length ? sftRows.join("\n") + "\n" : "";
  const dpoJsonl = dpoRows.length ? dpoRows.join("\n") + "\n" : "";
  return {
    sftJsonl,
    dpoJsonl,
    preview,
    manifest: {
      created: new Date().toISOString(),
      format: "unsloth-sft-messages-jsonl + trl-dpo-conversational-jsonl",
      filters: filter,
      receiptsMatched: index.length,
      examplesResolved: resolved,
      metadataOnly,
      sftCount: sftRows.length,
      dpoCount: dpoRows.length,
      redaction,
      consent: opts.consent && opts.approved,
      hash: createHash("sha256").update(sftJsonl + dpoJsonl).digest("hex"),
    },
  };
}

/** Live counts for the filter UI — no content, safe pre-consent. */
export function datasetCounts(
  stateDir: string, filter: DatasetFilter = {},
): { matched: number; resolvable: number; metadataOnly: number;
     useCases: string[]; verdicts: string[]; personas: string[] } {
  const all = receiptIndex(stateDir);
  const matched = filterIndex(all, filter);
  const uniq = (xs: (string | undefined)[]): string[] =>
    [...new Set(xs.filter((x): x is string => !!x))].sort();
  return {
    matched: matched.length,
    resolvable: matched.filter((e) => e.resolvable).length,
    metadataOnly: matched.filter((e) => !e.resolvable).length,
    useCases: uniq(all.map((e) => e.useCase)),
    verdicts: uniq(all.map((e) => e.verdict)),
    personas: uniq(all.map((e) => e.persona)),
  };
}
