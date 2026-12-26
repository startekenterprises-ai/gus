/**
 * DEFCON allowance + accelerator policy (v0.100.20).
 * Glenn: approval-fatigue removal is the selling point. DEFCON 5
 * (open alpha, default) = board toggle/claim/directed endeavor is
 * authorization; GUS approves AS GUS, receipted, never as Glenn.
 * Hard exceptions at every level: spend, delete, legal, secrets,
 * client-confidential, bulk spam. Receipt field names align with
 * the Portal DEFCON preview (actor, endeavor_id, action_class,
 * recipient, channel, body_hash, shield_verdict,
 * direction_ref, message_id, thread_id, verified_in_sent,
 * next_owner_proposal; tenant defcon_level/reason/changed;
 * endeavor auto_action, shield_state, last_scan_at,
 * in_progress_owner, next_owner, nudge_cadence_minutes,
 * loop_round).
 */
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import type { BoardRow } from "./board.js";

export type DefconLevel = 5 | 4 | 3 | 2 | 1;
export type ShieldState = "auto" | "ask" | "never";
export const DEFCON_LABELS: Record<DefconLevel, string> = {
  5: "Open alpha — directed work and external sends proceed, receipted",
  4: "Guarded — internal auto, external sends ask",
  3: "Firm pilot — learned rules, rest asks",
  2: "Production zero-trust — everything asks",
  1: "Locked — auto-action off, everything asks",
};
export const defconPreset = (l: DefconLevel) =>
  l === 5 ? "open" : l >= 3 ? "balanced" : "locked";

export interface DefconConfig {
  defcon_level: DefconLevel;
  defcon_reason: string;
  defcon_changed_at: string | null;
  accelerator_enabled: boolean;
  kill_switch: boolean;
  max_steps_per_round: number;
  max_cost_usd_per_round: number;
  nudge_cadence_minutes: number;
}
export const DEFAULT_DEFCON: DefconConfig = {
  defcon_level: 5, defcon_reason: "Glenn/StarTek open alpha default",
  defcon_changed_at: null, accelerator_enabled: true, kill_switch: false,
  max_steps_per_round: 10, max_cost_usd_per_round: 2, nudge_cadence_minutes: 240,
};
const FILE = "defcon.json";
export function parseDefcon(raw: unknown): DefconConfig {
  if (!raw || typeof raw !== "object") return { ...DEFAULT_DEFCON };
  const r = raw as Record<string, unknown>;
  const lvl = [5,4,3,2,1].includes(Number(r.defcon_level)) ? Number(r.defcon_level) as DefconLevel : 5;
  return {
    defcon_level: lvl,
    defcon_reason: String(r.defcon_reason ?? DEFAULT_DEFCON.defcon_reason),
    defcon_changed_at: typeof r.defcon_changed_at === "string" ? r.defcon_changed_at : null,
    accelerator_enabled: r.accelerator_enabled !== false,
    kill_switch: r.kill_switch === true,
    max_steps_per_round: Math.max(1, Math.min(50, Number(r.max_steps_per_round) || 10)),
    max_cost_usd_per_round: Math.max(0, Number(r.max_cost_usd_per_round) || 2),
    nudge_cadence_minutes: Math.max(30, Number(r.nudge_cadence_minutes) || 240),
  };
}
export function loadDefcon(stateDir: string): DefconConfig {
  try { return parseDefcon(JSON.parse(readFileSync(join(stateDir, FILE), "utf8"))); }
  catch { return { ...DEFAULT_DEFCON }; }
}
export function writeDefcon(stateDir: string, cfg: DefconConfig, setBy: string): DefconConfig {
  const clean = parseDefcon(cfg);
  writeFileSync(join(stateDir, FILE),
    JSON.stringify({ ...clean, defcon_changed_at: new Date().toISOString(), set_by: setBy }, null, 2) + "\n",
    { mode: 0o600 });
  return clean;
}

export type ActionKind = "internal" | "external-send" | "board" | "dispatch" | "draft"
  | "spend" | "delete" | "legal" | "secret" | "client-confidential" | "bulk-spam";
export const HARD_EXCEPTIONS: ReadonlySet<ActionKind> = new Set(
  ["spend", "delete", "legal", "secret", "client-confidential", "bulk-spam"]);

export interface AllowanceInput {
  level: DefconLevel; action: ActionKind;
  directed?: boolean; boardToggle?: boolean; claimedByGus?: boolean;
  recipientCount?: number;
}
export interface AllowanceDecision {
  shield_state: ShieldState; approver: "GUS" | "operator" | null;
  authorization: string; reason: string;
}
export function decideAllowance(i: AllowanceInput): AllowanceDecision {
  if (HARD_EXCEPTIONS.has(i.action) || (i.recipientCount ?? 0) > 20)
    return { shield_state: "never", approver: null, authorization: "hard-exception",
      reason: `${i.action} is a hard exception at every DEFCON level` };
  const directed = !!(i.directed || i.boardToggle || i.claimedByGus);
  if (i.level === 5 && directed)
    return { shield_state: "auto", approver: "GUS",
      authorization: i.boardToggle ? "board-toggle" : i.claimedByGus ? "board-claim" : "directed-endeavor",
      reason: "DEFCON 5: directed endeavor authorized; GUS approves as GUS, receipted" };
  if (i.level === 5)
    return { shield_state: "ask", approver: "operator", authorization: "none",
      reason: "DEFCON 5 still needs a direction, board toggle, or claim" };
  if (i.level === 4 && i.action !== "external-send")
    return { shield_state: "auto", approver: "GUS", authorization: "defcon4-internal",
      reason: "DEFCON 4: internal work auto, external sends ask" };
  return { shield_state: "ask", approver: "operator", authorization: "none",
    reason: `DEFCON ${i.level}: ${DEFCON_LABELS[i.level]}` };
}

const EXCEPTION_WORDS = /\b(spend|pay|payment|delete|legal|contract|sign|secret|password|client data|bulk|spam)\b/i;
export interface RowShield {
  endeavor_id: number; shield_state: ShieldState; defcon_level: DefconLevel;
  auto_action: boolean; last_scan_at: string | null; shield_verdict: string | null;
  in_progress_owner: string | null; next_owner: string | null;
}
export function deriveRowShield(row: BoardRow & Record<string, unknown>, level: DefconLevel): RowShield {
  const text = `${row.title} ${row.next_todo ?? ""}`;
  const autoAction = row.auto_action === true || /\b(auto|accelerator|loop)\b/i.test(text)
    || row.todo_owner === "GUS" || (row.owners ?? []).includes("GUS");
  let state: ShieldState;
  if (EXCEPTION_WORDS.test(text)) state = "never";
  else if (level === 5 && autoAction) state = "auto";
  else if (level === 4 && autoAction) state = "auto";
  else state = "ask";
  return {
    endeavor_id: row.id, shield_state: state,
    defcon_level: state === "auto" ? 5 : state === "ask" ? 3 : 1,
    auto_action: autoAction,
    last_scan_at: typeof row.last_scan_at === "string" ? row.last_scan_at : null,
    shield_verdict: typeof row.shield_verdict === "string" ? row.shield_verdict : null,
    in_progress_owner: row.claimed_by ?? null,
    next_owner: row.todo_owner ?? null,
  };
}
/** Top DEFCON = worst restriction wins, never an average. */
export function topDefcon(rows: BoardRow[], level: DefconLevel): DefconLevel {
  let top: number = level;
  for (const r of rows) top = Math.min(top, deriveRowShield(r as BoardRow & Record<string, unknown>, level).defcon_level);
  return top as DefconLevel;
}

export interface AcceleratorReceipt {
  kind: "accelerator"; at: string; actor: string; endeavor_id: number | null;
  action_class: string; recipient: string | null; channel: string | null;
  body_hash: string | null; shield_verdict: string | null;
  direction_ref: string; message_id: string | null; thread_id: string | null;
  verified_in_sent: boolean | null; next_owner_proposal: string | null;
  defcon_level: DefconLevel; shield_state: ShieldState; loop_round: number;
  nudge_cadence_minutes: number; next_nudge_at: string | null; note: string;
}
export const bodyHash = (body: string) =>
  createHash("sha256").update(body).digest("hex").slice(0, 16);
export function makeReceipt(p: Partial<AcceleratorReceipt> & { action_class: string }): AcceleratorReceipt {
  return {
    kind: "accelerator", at: new Date().toISOString(), actor: "GUS",
    endeavor_id: null, recipient: null, channel: null, body_hash: null,
    shield_verdict: null, direction_ref: "board-toggle", message_id: null,
    thread_id: null, verified_in_sent: null, next_owner_proposal: null,
    defcon_level: 5, shield_state: "auto", loop_round: 1,
    nudge_cadence_minutes: 240, next_nudge_at: null, note: "", ...p,
  };
}

/** Loop round advance: no-change fingerprint stops after 3 rounds. */
export interface LoopState { round: number; fingerprint: string; unchanged: number; stopped: boolean }
export function advanceLoop(prev: LoopState | undefined, fingerprint: string, maxRounds = 10): LoopState {
  if (!prev) return { round: 1, fingerprint, unchanged: 0, stopped: false };
  const unchanged = prev.fingerprint === fingerprint ? prev.unchanged + 1 : 0;
  const round = prev.round + 1;
  return { round, fingerprint, unchanged, stopped: unchanged >= 3 || round > maxRounds };
}
export const rowFingerprint = (r: BoardRow) =>
  bodyHash(`${r.id}|${r.title}|${r.next_todo ?? ""}|${r.claimed_by ?? ""}|${r.todo_owner ?? ""}`);
export const eligibleForAccelerator = (r: BoardRow, level: DefconLevel) =>
  level === 5 && (!r.status || r.status === "Active")
  && deriveRowShield(r as BoardRow & Record<string, unknown>, level).shield_state === "auto"
  && (!r.claimed_by || r.claimed_by === "GUS");

/** GUS board manager/orchestrator assignment states (v0.100.20):
 * GUS assigns weak-skill work via dispatch, tracks in-progress,
 * completion hands back to GUS, GUS dispatches next action /
 * wait-reply / follow-up. States are receipt/board vocabulary. */
export type AssignmentState =
  | "assigned" | "in-progress" | "waiting-reply" | "handback-to-gus"
  | "next-action-dispatched" | "follow-up-due" | "done" | "blocked";
export const ASSIGNMENT_FLOW: Record<AssignmentState, AssignmentState[]> = {
  "assigned": ["in-progress", "blocked"],
  "in-progress": ["waiting-reply", "handback-to-gus", "blocked"],
  "waiting-reply": ["in-progress", "follow-up-due", "handback-to-gus"],
  "follow-up-due": ["waiting-reply", "handback-to-gus", "blocked"],
  "handback-to-gus": ["next-action-dispatched", "done", "blocked"],
  "next-action-dispatched": ["assigned", "waiting-reply", "done"],
  "done": [], "blocked": ["assigned"],
};
export const canTransition = (from: AssignmentState, to: AssignmentState) =>
  ASSIGNMENT_FLOW[from].includes(to);
export const ORCHESTRATOR_NOTE =
  "GUS orchestrates: assign/nudge Nova/Rachael/other AI via dispatch when skill is weak, track in-progress on board, completion hands back to GUS, GUS dispatches next action or wait-reply/follow-up text.";
