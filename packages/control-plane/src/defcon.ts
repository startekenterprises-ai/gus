/**
 * DEFCON allowance + accelerator policy (v0.100.20; loops v0.100.21).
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
/** v0.100.22 ONE DEFCON number. The number answers ONE
 * question everywhere (Mac/iOS/Watch/board): how much may
 * GUS do without a tap? 5 Open -> 1 Locked. Shield health
 * is WORDS (scanning / watch-only / off), never a second
 * number — the old protection scale inverted this (open
 * allowance read "DEFCON 2 DEGRADED"), which confused
 * everyone. Governor mode is derived from the number. */
export const DEFCON_NAMES: Record<DefconLevel,string> = {
  5:"OPEN",4:"GUARDED",3:"FIRM PILOT",2:"ZERO-TRUST",1:"LOCKED"};
export interface UnifiedDefcon {
  level: DefconLevel; configured_level: DefconLevel; name: string;
  shield_state: ShieldState; shield_health: string; reason: string;
  allowed: string; restricted: string; governor_mode: string;
}
export function unifiedDefcon(cfg: DefconConfig, h: {
  killed?: boolean; shieldProvisioned?: boolean; governorMode?: string;
  shieldRequired?: boolean; onUnavailable?: string;
} = {}): UnifiedDefcon {
  const configured = cfg.defcon_level;
  let level: DefconLevel = configured; let reason = cfg.defcon_reason;
  let health = "Shield scanning, receipts on";
  if (h.killed || cfg.kill_switch) { level = 1; reason = "Kill switch on — GUS stopped"; health = "Shield off — GUS stopped"; }
  else if (h.shieldProvisioned === false) { level = 1; reason = "No Shield scanner provisioned — auto-action locked until it is"; health = "Shield not provisioned"; }
  else if (configured === 5) health = "Shield scanning + receipts; Governor records let-throughs (by design at DEFCON 5, not a fault)";
  else if (h.shieldRequired === false) health = "Shield scanning; gate not required — a job may proceed unscanned if scanner unreachable";
  else if (h.onUnavailable !== "closed") health = "Shield scanning; unreachable scanner fails open, flagged";
  const allowed = level===5 ? "Directed/board-toggle work + external email/text/nudge sends, receipted as GUS"
    : level===4 ? "Internal work auto" : level===3 ? "Learned rules auto" : "Nothing auto";
  return { level, configured_level: configured, name: DEFCON_NAMES[level],
    shield_state: level===5?"auto":level===1?"never":"ask", shield_health: health,
    reason, allowed,
    restricted: "Always stop: spend, delete, legal, secrets, client-confidential, bulk spam",
    governor_mode: h.governorMode ?? (level===5?"permissive":"enforcing") };
}

export interface DefconConfig {
  defcon_level: DefconLevel;
  defcon_reason: string;
  defcon_changed_at: string | null;
  accelerator_enabled: boolean;
  kill_switch: boolean;
  max_steps_per_round: number;
  max_cost_usd_per_round: number;
  nudge_cadence_minutes: number;
  /** v0.100.21 Glenn: ALL endeavors loop default ON, lightweight. */
  loop_default_on: boolean;
  loop_graph_enabled: boolean;
  loop_max_rounds: number;
  loop_p1_cadence_minutes: number;
  loop_other_cadence_minutes: number;
  /** v0.100.21 token monitoring caps (per endeavor per day). */
  loop_token_cap_per_endeavor_day: number;
  loop_cost_cap_per_endeavor_day_usd: number;
  loop_free_tier_preferred: boolean;
}
export const DEFAULT_DEFCON: DefconConfig = {
  defcon_level: 5, defcon_reason: "Glenn/StarTek open alpha default",
  defcon_changed_at: null, accelerator_enabled: true, kill_switch: false,
  max_steps_per_round: 10, max_cost_usd_per_round: 2, nudge_cadence_minutes: 240,
  loop_default_on: true, loop_graph_enabled: true, loop_max_rounds: 10,
  loop_p1_cadence_minutes: 1440, loop_other_cadence_minutes: 10080,
  loop_token_cap_per_endeavor_day: 50000,
  loop_cost_cap_per_endeavor_day_usd: 0.5, loop_free_tier_preferred: true,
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
    loop_default_on: r.loop_default_on !== false,
    loop_graph_enabled: r.loop_graph_enabled !== false,
    loop_max_rounds: Math.max(1, Math.min(100, Number(r.loop_max_rounds) || 10)),
    loop_p1_cadence_minutes: Math.max(60, Number(r.loop_p1_cadence_minutes) || 1440),
    loop_other_cadence_minutes: Math.max(1440, Number(r.loop_other_cadence_minutes) || 10080),
    loop_token_cap_per_endeavor_day: Math.max(1000, Number(r.loop_token_cap_per_endeavor_day) || 50000),
    loop_cost_cap_per_endeavor_day_usd: Math.max(0, Number(r.loop_cost_cap_per_endeavor_day_usd) || 0.5),
    loop_free_tier_preferred: r.loop_free_tier_preferred !== false,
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
  // v0.100.21: loop-capable default ON for every Active endeavor;
  // only an explicit auto_action/loop_enabled=false opts out.
  const autoAction = row.auto_action !== false
    && (row as Record<string, unknown>).loop_enabled !== false;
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
  loop_mode?: LoopMode; loop_cadence_minutes?: number;
  next_loop_at?: string | null; loop_outcome?: string;
  /** Token monitoring: deterministic loop check = model null,
   * 0 tokens, $0, free. Model fields filled only when a model
   * actually ran on an actionable round. */
  model?: string | null; tokens_in?: number; tokens_out?: number;
  cost_usd?: number; free_tier?: boolean;
  round_outcome?: "no-change" | "actionable" | "gated" | "stopped" | "progress" | "paused-cap";
  token_action?: TokenAction;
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
export interface LoopState {
  round: number; fingerprint: string; unchanged: number; stopped: boolean;
  last_run_at?: string; next_due_at?: string; stopped_receipted?: boolean;
}
export function advanceLoop(prev: LoopState | undefined, fingerprint: string, maxRounds = 10): LoopState {
  if (!prev) return { round: 1, fingerprint, unchanged: 0, stopped: false };
  const unchanged = prev.fingerprint === fingerprint ? prev.unchanged + 1 : 0;
  const round = prev.round + 1;
  return { ...prev, round, fingerprint, unchanged,
    stopped: unchanged >= 3 || round > maxRounds,
    stopped_receipted: prev.fingerprint === fingerprint ? prev.stopped_receipted : false };
}
export const rowFingerprint = (r: BoardRow) =>
  bodyHash(`${r.id}|${r.title}|${r.next_todo ?? ""}|${r.claimed_by ?? ""}|${r.todo_owner ?? ""}`);
export const eligibleForAccelerator = (r: BoardRow, level: DefconLevel) =>
  level >= 4 && (!r.status || r.status === "Active")
  && deriveLoopPlan(r as BoardRow & Record<string, unknown>, level).enabled
  && deriveLoopPlan(r as BoardRow & Record<string, unknown>, level).mode !== "manual"
  && deriveRowShield(r as BoardRow & Record<string, unknown>, level).shield_state !== "never";
/** Board writes (claim/in-progress post) only for GUS-owned or
 * explicitly directed rows — loop-checking every endeavor must
 * not spam every row. Other rows get a cheap receipt-only check. */
export const acceleratorMayWrite = (r: BoardRow) =>
  r.todo_owner === "GUS" || (r.owners ?? []).includes("GUS")
  || r.auto_action === true || r.claimed_by === "GUS";


/** ---- v0.100.21 endeavor loops: ALL default ON, lightweight ----
 * Glenn decision: every endeavor loops; graph view optional.
 * Modes: manual (capable, human-run), recurring (P1 daily),
 * event (others: weekly fallback + due/blocker triggers),
 * approval-gated (hard-exception words / BLOCKER / DECISION —
 * loop checks and receipts, action waits for operator tap).
 * Caps: max_steps_per_round, max_cost_usd_per_round (loop check
 * itself is deterministic $0), loop_max_rounds, no-change stop
 * after 3 identical fingerprints, kill_switch. Remaining gates
 * at every level: secrets, client-confidential, spend, delete,
 * legal, bulk spam (decideAllowance HARD_EXCEPTIONS). */
export type LoopMode = "manual" | "recurring" | "event" | "approval-gated";
export interface LoopPlan {
  endeavor_id: number; enabled: boolean; mode: LoopMode;
  cadence_minutes: number; shield_state: ShieldState;
  may_write: boolean; reason: string;
}
const LOOP_MODES: LoopMode[] = ["manual", "recurring", "event", "approval-gated"];
export function deriveLoopPlan(
  row: BoardRow & Record<string, unknown>, level: DefconLevel,
  cfg: DefconConfig = DEFAULT_DEFCON,
): LoopPlan {
  const shield = deriveRowShield(row, level);
  const explicitOff = row.loop_enabled === false || row.auto_action === false
    || !cfg.loop_default_on || cfg.kill_switch || !cfg.accelerator_enabled;
  const p1 = (row.priority ?? 9) <= 1;
  const cadence = Math.max(60, Number(row.loop_cadence_minutes)
    || (p1 ? cfg.loop_p1_cadence_minutes : cfg.loop_other_cadence_minutes));
  let mode: LoopMode;
  const named = String(row.loop_mode ?? "") as LoopMode;
  if (LOOP_MODES.includes(named)) mode = named;
  else if (shield.shield_state === "never" || /^(BLOCKER|DECISION):/i.test(row.title))
    mode = "approval-gated";
  else if (p1) mode = "recurring";
  else mode = "event";
  return {
    endeavor_id: row.id, enabled: !explicitOff
      && (!row.status || row.status === "Active") && level >= 4,
    mode, cadence_minutes: cadence, shield_state: shield.shield_state,
    may_write: acceleratorMayWrite(row),
    reason: explicitOff ? "loop explicitly off / kill switch"
      : mode === "approval-gated" ? "hard gate: loop checks, action needs operator tap"
      : p1 ? "P1: daily recurring loop" : "weekly/event loop (due date, blocker, change)",
  };
}
/** Due? First sight: P1/recurring due now; event rows schedule
 * their weekly fallback and only fire early on change/due-soon. */
export function loopDue(
  row: BoardRow & Record<string, unknown>, plan: LoopPlan,
  prev: LoopState | undefined, now = Date.now(),
): { due: boolean; outcome: string; next_due_at: string } {
  const next = new Date(now + plan.cadence_minutes * 60000).toISOString();
  if (!plan.enabled || plan.mode === "manual")
    return { due: false, outcome: plan.mode === "manual" ? "manual" : "disabled", next_due_at: next };
  if (prev?.stopped)
    return { due: !prev.stopped_receipted, outcome: "stopped-no-change-or-cap", next_due_at: next };
  if (!prev)
    return plan.mode === "event"
      ? { due: false, outcome: "scheduled-weekly-fallback", next_due_at: next }
      : { due: true, outcome: "first-check", next_due_at: next };
  const changed = prev.fingerprint !== rowFingerprint(row);
  const dueSoon = !!row.due_date
    && Date.parse(row.due_date) - now < 48 * 3600_000;
  const cadenceDue = !prev.next_due_at || Date.parse(prev.next_due_at) <= now;
  if (changed && plan.mode === "event")
    return { due: true, outcome: "event-change", next_due_at: next };
  if (dueSoon && plan.mode === "event")
    return { due: true, outcome: "event-due-soon", next_due_at: next };
  return { due: cadenceDue, outcome: cadenceDue ? "cadence" : "waiting-cadence", next_due_at: next };
}
/** Optional graph view: nodes = endeavors, edges = parent,
 * claimed-by, next-owner. Pure data + text render; no Portal
 * fields invented (parent_id/claimed_by/todo_owner already read). */
export interface LoopGraph {
  nodes: Array<{ id: number; title: string; priority: number | null;
    mode: LoopMode; cadence_minutes: number; shield_state: ShieldState;
    owner: string | null; claimed_by: string | null }>;
  edges: Array<{ from: number; to: string; kind: "parent" | "next-owner" | "claimed-by" }>;
}
export function buildLoopGraph(rows: BoardRow[], level: DefconLevel,
  cfg: DefconConfig = DEFAULT_DEFCON): LoopGraph {
  const nodes: LoopGraph["nodes"] = []; const edges: LoopGraph["edges"] = [];
  for (const r of rows) {
    const plan = deriveLoopPlan(r as BoardRow & Record<string, unknown>, level, cfg);
    nodes.push({ id: r.id, title: r.title, priority: r.priority ?? null,
      mode: plan.mode, cadence_minutes: plan.cadence_minutes,
      shield_state: plan.shield_state, owner: r.todo_owner ?? null,
      claimed_by: r.claimed_by ?? null });
    if (r.parent_id) edges.push({ from: r.id, to: `#${r.parent_id}`, kind: "parent" });
    if (r.todo_owner) edges.push({ from: r.id, to: r.todo_owner, kind: "next-owner" });
    if (r.claimed_by) edges.push({ from: r.id, to: r.claimed_by, kind: "claimed-by" });
  }
  return { nodes, edges };
}
export function renderLoopGraphText(g: LoopGraph): string {
  const lines = g.nodes.map((n) =>
    `#${n.id} P${n.priority ?? "?"} [${n.mode} every ${n.cadence_minutes}m, shield ${n.shield_state}] ${n.title} -> ${n.owner ?? "-"}${n.claimed_by ? ` (claimed ${n.claimed_by})` : ""}`);
  const edges = g.edges.map((e) => `#${e.from} -${e.kind}-> ${e.to}`);
  return `loop graph: ${g.nodes.length} endeavor(s), ${g.edges.length} edge(s)\n${lines.join("\n")}${edges.length ? `\n${edges.join("\n")}` : ""}`;
}


/** ---- v0.100.21 token monitoring loops ----
 * Deterministic no-change check first ($0, no model); a model
 * runs only on actionable rounds. Per-endeavor receipts carry
 * model/tokens in-out/cost/free-tier/round outcome. Caps per
 * endeavor per day; burn-vs-progress ROI downgrades cadence or
 * model, or pauses. Glenn is tapped ONLY on cap breach. */
export type TokenAction = "continue" | "downgrade-cadence"
  | "downgrade-model" | "pause" | "tap-glenn-cap-breach";
export interface TokenBurn {
  endeavor_id: number | null; actor: string; model: string;
  tokens_in: number; tokens_out: number; cost_usd: number;
  rounds: number; no_change_rounds: number; free_rounds: number;
}
export function assessTokenBurn(i: {
  tokensToday: number; costTodayUsd: number; unchanged: number;
  progress: boolean; cfg?: DefconConfig;
}): { action: TokenAction; reason: string; cadence_multiplier: number;
     model_tier: "free-cheapest" | "standard" } {
  const cfg = i.cfg ?? DEFAULT_DEFCON;
  if (i.tokensToday >= cfg.loop_token_cap_per_endeavor_day
      || i.costTodayUsd >= cfg.loop_cost_cap_per_endeavor_day_usd)
    return { action: "tap-glenn-cap-breach", cadence_multiplier: 4,
      model_tier: "free-cheapest",
      reason: `cap breach: ${i.tokensToday} tok / $${i.costTodayUsd.toFixed(4)} today vs cap ${cfg.loop_token_cap_per_endeavor_day} tok / $${cfg.loop_cost_cap_per_endeavor_day_usd} — paused, Glenn tapped (only cap breach taps Glenn)` };
  if (!i.progress && i.unchanged >= 2 && i.costTodayUsd > 0)
    return { action: "downgrade-cadence", cadence_multiplier: 4,
      model_tier: "free-cheapest",
      reason: "burn without progress (no-change x2+): cadence x4, cheapest/free model" };
  if (!i.progress && i.costTodayUsd > cfg.loop_cost_cap_per_endeavor_day_usd / 2)
    return { action: "downgrade-model", cadence_multiplier: 2,
      model_tier: "free-cheapest",
      reason: "over half daily cost cap without progress: downgrade model tier" };
  if (!i.progress && i.unchanged >= 3)
    return { action: "pause", cadence_multiplier: 4, model_tier: "free-cheapest",
      reason: "no-change stop: paused until the row changes" };
  return { action: "continue", cadence_multiplier: 1,
    model_tier: cfg.loop_free_tier_preferred ? "free-cheapest" : "standard",
    reason: i.progress ? "progress for burn: ROI ok" : "within caps" };
}
/** Aggregate receipts -> burn by endeavor/agent/model. */
export function aggregateTokenBurn(
  receipts: Array<Partial<AcceleratorReceipt>>,
): TokenBurn[] {
  const map = new Map<string, TokenBurn>();
  for (const r of receipts) {
    const model = r.model ?? "(deterministic $0)";
    const key = `${r.endeavor_id ?? "-"}|${r.actor ?? "GUS"}|${model}`;
    const b = map.get(key) ?? { endeavor_id: r.endeavor_id ?? null,
      actor: r.actor ?? "GUS", model, tokens_in: 0, tokens_out: 0,
      cost_usd: 0, rounds: 0, no_change_rounds: 0, free_rounds: 0 };
    b.tokens_in += r.tokens_in ?? 0; b.tokens_out += r.tokens_out ?? 0;
    b.cost_usd += r.cost_usd ?? 0; b.rounds++;
    if (r.round_outcome === "no-change") b.no_change_rounds++;
    if (r.free_tier) b.free_rounds++;
    map.set(key, b);
  }
  return [...map.values()].sort((a, b) => b.cost_usd - a.cost_usd
    || (b.tokens_in + b.tokens_out) - (a.tokens_in + a.tokens_out));
}
export function renderTokenBurnText(burn: TokenBurn[]): string {
  if (!burn.length) return "token burn: no loop receipts yet (deterministic checks receipt at $0)";
  const lines = burn.map((b) =>
    `#${b.endeavor_id ?? "-"} ${b.actor}/${b.model}: ${b.tokens_in} in / ${b.tokens_out} out tok, $${b.cost_usd.toFixed(4)}, ${b.rounds} round(s), ${b.no_change_rounds} no-change, ${b.free_rounds} free`);
  const total = burn.reduce((n, b) => n + b.cost_usd, 0);
  return `token burn by endeavor/agent/model (total $${total.toFixed(4)}):\n${lines.join("\n")}`;
}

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
