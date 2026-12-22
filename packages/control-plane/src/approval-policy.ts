/**
 * Approval policy learning + Shield lock-down presets (v0.98.0).
 *
 * Glenn's direction 2026-12-21: GUS should be able to do anything
 * without click-approve fatigue, everything receipted, and locking
 * it down with Agent-Shield should take a few clicks. Approvals
 * are learned: one-time / always / never, per action class.
 *
 * Three presets, one tap each:
 *  - Open: Governor Permissive. Nothing parks; Shield still scans,
 *    caps and kill switch still bind, every action receipted,
 *    every let-through in the permissive report. This is the
 *    "governor off, receipts on" posture for your own machine.
 *  - Balanced: Governor Enforcing + learned per-class policy.
 *    Classes the operator marked "always" proceed (receipted);
 *    "never" classes are refused; everything else asks once and
 *    the answer can be learned.
 *  - Locked: Governor Enforcing, learned "always" ignored —
 *    every park asks. For a customer appliance.
 *
 * Floors no preset or learned rule can cross (existing law,
 * restated here so this file can never soften it): vault_read is
 * hard-denied; deletes, installs, sends/posts/publishes, payments,
 * git push, sudo/kill-class shell and keychain access are never
 * "always"-eligible — they ask every time in Balanced/Locked,
 * and in Open they proceed only because Permissive records
 * rather than enforces (still scanned, capped, receipted).
 *
 * State: <stateDir>/approval-policy.json, re-read per decision
 * (same pattern as governor-mode.json). Missing/malformed =
 * Balanced with nothing learned — the pre-v0.98 world.
 */
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import {
  loadGovernorMode, writeGovernorMode, type GovernorMode,
} from "./governor-mode.js";

export type ShieldPreset = "open" | "balanced" | "locked";
export type ClassRule = "always" | "ask" | "never";

export interface ApprovalPolicy {
  preset: ShieldPreset;
  /** Learned per-action-class rules (Balanced only). */
  classes: Record<string, ClassRule>;
}

export const DEFAULT_APPROVAL_POLICY: ApprovalPolicy = {
  preset: "balanced",
  classes: {},
};

const POLICY_FILE = "approval-policy.json";

/** Action classes that can never be learned as "always". */
export const NEVER_ALWAYS_CLASSES = new Set([
  "vault-read", "delete", "install", "send", "post", "publish",
  "pay", "git-push", "sudo", "keychain",
]);

export function parseApprovalPolicy(raw: unknown): ApprovalPolicy {
  if (!raw || typeof raw !== "object") return { ...DEFAULT_APPROVAL_POLICY, classes: {} };
  const r = raw as Partial<ApprovalPolicy>;
  const preset: ShieldPreset =
    r.preset === "open" || r.preset === "locked" ? r.preset : "balanced";
  const classes: Record<string, ClassRule> = {};
  if (r.classes && typeof r.classes === "object") {
    for (const [k, v] of Object.entries(r.classes)) {
      if (v === "always" || v === "ask" || v === "never") {
        // A hand-edited file cannot make a floor class "always".
        classes[k] = v === "always" && NEVER_ALWAYS_CLASSES.has(k) ? "ask" : v;
      }
    }
  }
  return { preset, classes };
}

export function loadApprovalPolicy(stateDir: string): ApprovalPolicy {
  try {
    return parseApprovalPolicy(
      JSON.parse(readFileSync(join(stateDir, POLICY_FILE), "utf8")));
  } catch {
    return { ...DEFAULT_APPROVAL_POLICY, classes: {} };
  }
}

export function writeApprovalPolicy(
  stateDir: string, policy: ApprovalPolicy, setBy: string,
): ApprovalPolicy {
  const clean = parseApprovalPolicy(policy);
  writeFileSync(
    join(stateDir, POLICY_FILE),
    JSON.stringify({ ...clean, setBy, ts: Date.now() }, null, 2) + "\n",
  );
  return clean;
}

/**
 * Apply a preset in one tap: writes the policy AND the Governor
 * mode it implies (Open = permissive; Balanced/Locked =
 * enforcing), so the two files can never disagree about posture.
 * Learned class rules survive preset flips — locking down does
 * not erase what was learned, it just stops honoring "always".
 */
export function applyShieldPreset(
  stateDir: string, preset: ShieldPreset, setBy: string,
): { policy: ApprovalPolicy; governorMode: GovernorMode } {
  const current = loadApprovalPolicy(stateDir);
  const policy = writeApprovalPolicy(
    stateDir, { preset, classes: current.classes }, setBy);
  const governorMode: GovernorMode = preset === "open" ? "permissive" : "enforcing";
  writeGovernorMode(stateDir, governorMode, setBy);
  return { policy, governorMode };
}

/**
 * Learn from an approval prompt: the operator answered a park for
 * this action class with once / always / never. "once" learns
 * nothing (the ApprovalEngine already handled that exact action).
 * Floor classes refuse "always" and stay "ask".
 */
export function learnApprovalChoice(
  stateDir: string,
  actionClass: string,
  choice: "once" | "always" | "never",
  setBy: string,
): { learned: boolean; detail: string } {
  if (choice === "once") {
    return { learned: false, detail: "One-time approval — nothing learned." };
  }
  if (choice === "always" && NEVER_ALWAYS_CLASSES.has(actionClass)) {
    return {
      learned: false,
      detail: `"${actionClass}" always asks — deletes, sends, installs and their kin are never always-eligible.`,
    };
  }
  const current = loadApprovalPolicy(stateDir);
  current.classes[actionClass] = choice;
  writeApprovalPolicy(stateDir, current, setBy);
  return {
    learned: true,
    detail: choice === "always"
      ? `"${actionClass}" will proceed without asking (still scanned and receipted). Change it any time in Shield lock-down.`
      : `"${actionClass}" will be refused without asking. Change it any time in Shield lock-down.`,
  };
}

export type PolicyDecision = "proceed" | "ask" | "refuse";

/**
 * Decide a parked action class under the current posture.
 * Open proceeds (Permissive records it); Locked always asks;
 * Balanced honors the learned rule, defaulting to ask.
 * The caller still scans, caps, and receipts every outcome.
 */
export function decideActionClass(
  stateDir: string, actionClass: string,
): { decision: PolicyDecision; reason: string } {
  if (actionClass === "vault-read") {
    return { decision: "refuse", reason: "vault reads are hard-denied under every preset" };
  }
  const policy = loadApprovalPolicy(stateDir);
  const mode = loadGovernorMode(stateDir);
  if (policy.preset === "open" || mode === "permissive") {
    return {
      decision: "proceed",
      reason: "Open preset (Governor permissive): recorded and receipted, not parked",
    };
  }
  if (policy.preset === "locked") {
    return { decision: "ask", reason: "Locked preset: every action asks" };
  }
  const rule = policy.classes[actionClass] ?? "ask";
  if (rule === "always" && !NEVER_ALWAYS_CLASSES.has(actionClass)) {
    return { decision: "proceed", reason: `learned "always" for ${actionClass} (receipted)` };
  }
  if (rule === "never") {
    return { decision: "refuse", reason: `learned "never" for ${actionClass}` };
  }
  return { decision: "ask", reason: `no learned rule for ${actionClass} yet` };
}
