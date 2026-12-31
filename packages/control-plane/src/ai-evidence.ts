/**
 * AI evidence (v0.100.48) — the Keys & connections evidence
 * section: which AI models/tools are approved here, when
 * access was last reviewed, and who reviews outputs.
 *
 * Honesty rules, same as keys health:
 * - The model list is the brain actually configured on this
 *   Mac core (provider.json via loadProviderConfig), never a
 *   marketing list. The offline stub is named as no real
 *   model configured. On-device phone brains are chosen on
 *   the phone and are NOT in this list — the surface says so.
 * - The tool list is GUS's fixed tool set (NATIVE_TOOLS),
 *   passed in by the caller so this module stays a leaf.
 * - The access-review stamp is a local file in the core
 *   state dir (ai-access-review.json), written only when
 *   the owner taps Review now. Absent or unreadable reads
 *   as "never recorded", never an invented date.
 * - The framing line is exactly "SOC 2 and HIPAA audit
 *   readiness" — evidence gathered toward an audit. This
 *   module and its surfaces never claim a status beyond
 *   that.
 */
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

export const AI_EVIDENCE_LINE = "SOC 2 and HIPAA audit readiness";

export const AI_REVIEWER_LINE =
  "Who reviews outputs: the owner approves spend, legal, "
  + "delete, bulk and secrets; directed sends are receipted.";

export const AI_ACCESS_REVIEW_FILE = "ai-access-review.json";

export interface AiEvidence {
  /** Configured brain(s) on this Mac core, in plain words. */
  approvedModels: string[];
  /** GUS's fixed tool set — every call gated and receipted. */
  approvedTools: string[];
  /** ISO timestamp of the last owner access review, or null. */
  lastAccessReview: string | null;
  reviewerLine: string;
  evidenceLine: string;
}

export function loadAccessReview(stateDir: string): string | null {
  const path = join(stateDir, AI_ACCESS_REVIEW_FILE);
  if (!existsSync(path)) return null;
  try {
    const raw = JSON.parse(readFileSync(path, "utf8")) as {
      lastAccessReview?: unknown;
    };
    const value = raw.lastAccessReview;
    if (typeof value !== "string") return null;
    return Number.isNaN(Date.parse(value)) ? null : value;
  } catch {
    return null;
  }
}

/** Stamp the access review locally; returns the ISO time. */
export function stampAccessReview(
  stateDir: string, now: Date = new Date(),
): string {
  const lastAccessReview = now.toISOString();
  mkdirSync(stateDir, { recursive: true });
  writeFileSync(
    join(stateDir, AI_ACCESS_REVIEW_FILE),
    JSON.stringify({ lastAccessReview }, null, 2) + "\n",
  );
  return lastAccessReview;
}

export function aiEvidence(opts: {
  stateDir: string;
  provider: { provider: string; model: string };
  tools: string[];
}): AiEvidence {
  const { provider, model } = opts.provider;
  const approvedModels = provider === "stub"
    ? [`No real model configured on this Mac core yet `
      + `(offline stub: ${model}) — nothing to approve here.`]
    : [`${provider} / ${model} (configured brain on this Mac core)`];
  return {
    approvedModels,
    approvedTools: [...opts.tools],
    lastAccessReview: loadAccessReview(opts.stateDir),
    reviewerLine: AI_REVIEWER_LINE,
    evidenceLine: AI_EVIDENCE_LINE,
  };
}
