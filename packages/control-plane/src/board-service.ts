/**
 * v0.100.17: board/dispatch tools brain tools + dispatch polling +
 * iMessage blocker nudges. Token lives in the vault
 * (BOARD_VAULT_NAME); no token = plain refusal, no requests.
 * Writes receipted via BoardClient.onReceipt. Nudges: config file
 * board-nudges.json {enabled, handle, allowance:"ask"|"always-owner",
 * minIntervalMinutes, maxPerDay}; default disabled — first enable
 * is the operator's tap, exact prompt surfaced in status/logs.
 * Rate-limited, receipted by IMessageService, Shield-scanned there.
 */
import { appendFileSync, existsSync, readFileSync, writeFileSync } from "node:fs";
import { BoardClient, BoardNotConnected } from "./board.js";
import {
  advanceLoop, aggregateTokenBurn, assessTokenBurn, buildLoopGraph,
  decideAllowance, deriveLoopPlan, eligibleForAccelerator, loadDefcon,
  loopDue, makeReceipt, renderLoopGraphText, renderTokenBurnText,
  rowFingerprint, type LoopState,
} from "./defcon.js";

export const BOARD_TOOLS = [
  "board_me", "board_list", "board_claim", "board_release", "board_post_update", "board_add_todo", "board_loop_graph", "board_token_burn",
  "dispatch_list", "dispatch_ack", "dispatch_reply", "dispatch_done",
] as const;
export const isBoardTool = (t: string) => (BOARD_TOOLS as readonly string[]).includes(t);

export interface BoardOutcome { ok: boolean; summary: string; refused?: boolean }

export class BoardService {
  constructor(private client: BoardClient, private stateDir = ".") {}
  async execute(_jobId: string, tool: string, args: Record<string, unknown>): Promise<BoardOutcome> {
    try {
      switch (tool) {
        case "board_me": {
          const me = await this.client.me();
          const r = me?.result ?? me;
          return { ok: true, summary: `board_me: actor=${r?.actor ?? "?"} role=${r?.role ?? "?"} scopes=${(r?.scopes ?? []).join(",") || "?"} tenant=${r?.tenant ?? "?"}` };
        }
        case "board_list": {
          const rows = await this.client.listRows({ status: String(args.status ?? "Active") });
          const lines = rows.slice(0, 30).map((r) => `#${r.id} P${r.priority ?? "?"} ${r.title} [${(r.owners ?? []).join(",")}] next: ${r.next_todo ?? "-"}`);
          return { ok: true, summary: `board_list: ${rows.length} row(s)\n${lines.join("\n")}` };
        }
        case "board_claim": case "board_release": {
          const ids = (Array.isArray(args.ids) ? args.ids : [args.id]).map(Number).filter(Boolean);
          if (!ids.length) return { ok: false, summary: `${tool} refused: name ids` };
          const rc = tool === "board_claim" ? await this.client.claim(ids) : await this.client.release(ids);
          return { ok: true, summary: `${tool} ${ids.join(",")} done. Shield=${rc.shieldVerdict ?? "?"} receipt=${rc.serverReceiptId ?? "?"}` };
        }
        case "board_post_update": {
          const id = Number(args.id); const text = String(args.text ?? "");
          if (!id || !text) return { ok: false, summary: "board_post_update refused: name id and text" };
          const rc = await this.client.postUpdate(id, text);
          return { ok: true, summary: `board_post_update #${id} posted. Shield=${rc.shieldVerdict ?? "?"} receipt=${rc.serverReceiptId ?? "?"}` };
        }
        case "board_loop_graph": {
          const rows = await this.client.listRows({ status: String(args.status ?? "Active") });
          const cfg = loadDefcon(this.stateDir);
          return { ok: true, summary: renderLoopGraphText(buildLoopGraph(rows, cfg.defcon_level, cfg)) };
        }
        case "board_token_burn": {
          let receipts: Array<Record<string, unknown>> = [];
          try {
            receipts = readFileSync(`${this.stateDir}/accelerator-receipts.jsonl`, "utf8")
              .trim().split("\n").filter(Boolean).slice(-2000)
              .map((l) => JSON.parse(l) as Record<string, unknown>);
          } catch { /* no receipts yet */ }
          return { ok: true, summary: renderTokenBurnText(aggregateTokenBurn(receipts as never)) };
        }
        case "dispatch_list": {
          const items = await this.client.listDispatch();
          return { ok: true, summary: `dispatch_list: ${items.length} queued item(s) ${JSON.stringify(items).slice(0, 2000)}` };
        }
        case "dispatch_ack": case "dispatch_done": {
          const id = args.id as number | string;
          if (id === undefined) return { ok: false, summary: `${tool} refused: name id` };
          const out = tool === "dispatch_ack" ? await this.client.dispatchAck(id) : await this.client.dispatchDone(id);
          return { ok: true, summary: `${tool} ${id}: ${JSON.stringify(out?.result ?? out).slice(0, 500)}` };
        }
        case "dispatch_reply": {
          const id = args.id as number | string; const text = String(args.text ?? "");
          if (id === undefined || !text) return { ok: false, summary: "dispatch_reply refused: name id and text" };
          const out = await this.client.dispatchReply(id, text);
          return { ok: true, summary: `dispatch_reply ${id}: ${JSON.stringify(out?.result ?? out).slice(0, 500)}` };
        }
        case "board_add_todo": {
          const id = Number(args.id); const text = String(args.text ?? "");
          const owner = args.owner ? String(args.owner) : undefined;
          if (!id || !text) return { ok: false, summary: "board_add_todo refused: name id and text" };
          const rc = await this.client.addTodo(id, text, owner);
          return { ok: true, summary: `board_add_todo #${id} next-owner=${owner ?? "-"} posted. Shield=${rc.shieldVerdict ?? "?"} receipt=${rc.serverReceiptId ?? "?"}` };
        }
        default: return { ok: false, refused: true, summary: `unknown board tool "${tool}"` };
      }
    } catch (e) {
      if (e instanceof BoardNotConnected)
        return { ok: false, summary: "board tools not connected: highlights/full board use the app sign-in, but board_*/dispatch_* tools need the Portal token in the Mac vault (startek-portal-token). One-tap fix: Settings → Endeavor board → reconnect/paste Portal token for GUS tools, then retry. Nothing was sent; dispatch stays queued." };
      return { ok: false, summary: `${tool} failed loudly: ${e instanceof Error ? e.message : String(e)}` };
    }
  }
}

// ---------------------------------------------------------- poller + nudges
export interface NudgeConfig {
  enabled: boolean; handle: string; allowance: "ask" | "always-owner";
  minIntervalMinutes: number; maxPerDay: number;
}
export const NUDGE_SETUP_PROMPT =
  "To enable GUS iMessage nudges: set board-nudges.json in the GUS state dir to " +
  '{"enabled":true,"handle":"<your phone>","allowance":"always-owner","minIntervalMinutes":240,"maxPerDay":3} ' +
  "and set Messages = Read and interact. First send may raise Apple's Automation prompt — tap Allow for GUS > Messages.";

export function loadNudgeConfig(stateDir: string): NudgeConfig {
  try {
    const raw = JSON.parse(readFileSync(`${stateDir}/board-nudges.json`, "utf8"));
    return {
      // DEFCON 5 easy-enable: handle present = on unless explicitly off.
      enabled: raw.enabled !== false && !!raw.handle, handle: String(raw.handle ?? ""),
      allowance: raw.allowance === "ask" ? "ask" : "always-owner",
      minIntervalMinutes: Math.max(30, Number(raw.minIntervalMinutes) || 240),
      maxPerDay: Math.max(1, Math.min(10, Number(raw.maxPerDay) || 3)),
    };
  } catch { return { enabled: false, handle: "", allowance: "ask", minIntervalMinutes: 240, maxPerDay: 3 }; }
}

const HARMLESS = /\b(status|pickup|pick up|hello|ping|ack|check[- ]?in|one[- ]line)\b/i;

export function startDispatchPoller(opts: {
  stateDir: string; client: BoardClient; version: string;
  sendIMessage?: (handle: string, text: string) => Promise<{ ok: boolean; summary: string }>;
  /** v0.100.22 autonomy: start a real GUS brain job for a
   * dispatch / GUS-owned board task — no human typing or
   * clicking Send. Returns job id. */
  executeTask?: (prompt: string, conversationId: string) => string;
  log?: (text: string) => void;
}): { stop: () => void; tick: () => Promise<void> } {
  const log = opts.log ?? (() => {});
  let idleStreak = 0; let timer: ReturnType<typeof setTimeout> | undefined; let stopped = false;
  const statePath = `${opts.stateDir}/dispatch-poller.json`;
  const loadState = (): { seen: string[]; lastNudgeAt: number; nudgesToday: string[] } => {
    try { return JSON.parse(readFileSync(statePath, "utf8")); }
    catch { return { seen: [], lastNudgeAt: 0, nudgesToday: [] }; }
  };
  const saveState = (s: unknown) => { try { writeFileSync(statePath, JSON.stringify(s), { mode: 0o600 }); } catch { /* logged below */ } };

  async function tick(): Promise<void> {
    if (!opts.client.connected) { log("dispatch poller: board not connected — " + NUDGE_SETUP_PROMPT); return; }
    const state = loadState();
    try {
      const items = await opts.client.listDispatch();
      idleStreak = items.length ? 0 : idleStreak + 1;
      for (const item of items) {
        const id = item?.id ?? item?.dispatch_id;
        if (id === undefined || state.seen.includes(String(id))) continue;
        const text = String(item?.title ?? item?.text ?? item?.body ?? "");
        await opts.client.dispatchAck(id);
        await opts.client.dispatchReply(id, `GUS online (v${opts.version}), picked up dispatch ${id}.`);
        if (HARMLESS.test(text)) await opts.client.dispatchDone(id);
        else if (opts.executeTask) {
          // Autonomous execution: dispatch IS the direction.
          // GUS works it with tools, receipts, handback —
          // nobody types into GUS or clicks Send for him.
          const jobId = opts.executeTask(
            `Board dispatch ${id} assigned to you (GUS). Work it autonomously now with your tools (gmail_*/board_*/dispatch_* as needed; never shell improvisation for email/board). Task: ${text}\n` +
            `Claim/post in-progress on the endeavor row if named, do the work, verify (e.g. Sent for email), then dispatch_reply + dispatch_done with the receipt, and board_add_todo for the next owner. ` +
            `DEFCON allowance: directed work proceeds receipted as GUS; spend/delete/legal/secrets/client-confidential/bulk spam stop and ask.`,
            `dispatch:${id}`);
          await opts.client.dispatchReply(id, `GUS working dispatch ${id} autonomously (job ${jobId}); receipt + handback to follow.`);
          log(`dispatch ${id} autonomous job ${jobId} started`);
        }
        state.seen.push(String(id));
        log(`dispatch ${id} acked+replied${HARMLESS.test(text) ? "+done (harmless status)" : " (left open for work)"}`);
      }
      // v0.100.21 loops: ALL endeavors loop default ON,
      // lightweight. P1 daily recurring; others weekly/event
      // (change or due-soon fires early); BLOCKER/DECISION and
      // hard-exception rows are approval-gated (check+receipt,
      // no action). Board writes only for GUS/directed rows;
      // every other row gets a cheap $0 receipt-only check, so
      // looping everything never spams the board. Caps:
      // max_steps_per_round, loop_max_rounds, no-change stop
      // after 3, kill switch. Receipts carry loop_mode,
      // cadence, next_loop_at, outcome (incl. no-change).
      const defcon = loadDefcon(opts.stateDir);
      if (defcon.accelerator_enabled && defcon.loop_default_on && !defcon.kill_switch) {
        const rows = (await opts.client.listRows({ status: "Active" }))
          .sort((a, b) => (a.priority ?? 9) - (b.priority ?? 9) || a.id - b.id);
        const loops: Record<string, LoopState> =
          ((state as unknown as Record<string, unknown>).loops as Record<string, LoopState>) ?? {};
        let steps = 0;
        for (const row of rows) {
          if (steps >= defcon.max_steps_per_round) break;
          const plan = deriveLoopPlan(row as never, defcon.defcon_level, defcon);
          const prev = loops[String(row.id)];
          const due = loopDue(row as never, plan, prev);
          if (!due.due) {
            if (!prev && plan.enabled && plan.mode === "event")
              loops[String(row.id)] = { round: 0, fingerprint: rowFingerprint(row),
                unchanged: 0, stopped: false, next_due_at: due.next_due_at };
            continue;
          }
          steps++;
          const loop = advanceLoop(prev, rowFingerprint(row), defcon.loop_max_rounds);
          loop.last_run_at = new Date().toISOString();
          loop.next_due_at = due.next_due_at;
          if (loop.stopped) loop.stopped_receipted = true;
          loops[String(row.id)] = loop;
          const gated = plan.mode === "approval-gated" || plan.shield_state === "never";
          const decision = decideAllowance({ level: defcon.defcon_level,
            action: "board", boardToggle: plan.may_write });
          let note = gated
            ? "approval-gated loop check; action waits for operator tap (hard gate)"
            : plan.may_write && decision.shield_state === "auto"
              ? "claimed + in-progress posted; completion via board_add_todo handoff"
              : "loop check receipt only (not GUS-directed; no board write)";
          if (loop.stopped) note = "loop stopped: no-change x3 or round cap; change re-arms";
          else if (loop.unchanged > 0) note += `; no-change round ${loop.unchanged}/3`;
          if (!gated && !loop.stopped && plan.may_write && decision.shield_state === "auto") {
            if (row.claimed_by !== "GUS" && !row.claimed_by) await opts.client.claim([row.id]);
            if (!row.claimed_by || row.claimed_by === "GUS")
              await opts.client.postUpdate(row.id,
                `GUS in-progress (DEFCON ${defcon.defcon_level}, loop ${plan.mode} round ${loop.round}): ${row.next_todo ?? row.title}`);
          }
          // Token monitoring: deterministic check first ($0, no
          // model); model only on actionable rounds (brain work
          // receipts its own usage). Assess today's burn for
          // this endeavor; cap breach pauses + taps Glenn.
          let tokensToday = 0, costToday = 0;
          try {
            const today = new Date().toISOString().slice(0, 10);
            for (const l of readFileSync(`${opts.stateDir}/accelerator-receipts.jsonl`, "utf8").split("\n")) {
              if (!l.trim()) continue;
              const r = JSON.parse(l) as Record<string, unknown>;
              if (r.endeavor_id === row.id && String(r.at ?? "").startsWith(today)) {
                tokensToday += (Number(r.tokens_in) || 0) + (Number(r.tokens_out) || 0);
                costToday += Number(r.cost_usd) || 0;
              }
            }
          } catch { /* first receipt */ }
          const actionable = !gated && !loop.stopped && loop.unchanged === 0;
          const burn = assessTokenBurn({ tokensToday, costTodayUsd: costToday,
            unchanged: loop.unchanged, progress: actionable, cfg: defcon });
          if (burn.action === "tap-glenn-cap-breach" || burn.action === "pause") {
            loop.next_due_at = new Date(Date.now()
              + plan.cadence_minutes * burn.cadence_multiplier * 60000).toISOString();
            loops[String(row.id)] = loop;
            note = burn.reason;
            log(`loop #${row.id} token ${burn.action}: ${burn.reason}`);
          } else if (burn.cadence_multiplier > 1) {
            loop.next_due_at = new Date(Date.now()
              + plan.cadence_minutes * burn.cadence_multiplier * 60000).toISOString();
            loops[String(row.id)] = loop;
            note += `; token ROI: ${burn.reason}`;
          }
          const executedRows: Record<string,string> =
            ((state as unknown as Record<string, unknown>).executedRows as Record<string,string>) ?? {};
          if (!gated && !loop.stopped && plan.may_write && decision.shield_state === "auto"
              && opts.executeTask && row.next_todo
              && executedRows[String(row.id)] !== rowFingerprint(row)) {
            executedRows[String(row.id)] = rowFingerprint(row);
            const jobId = opts.executeTask(
              `Endeavor #${row.id} "${row.title}" is yours (GUS) on the board. Next todo: ${row.next_todo}\n` +
              `Work it autonomously now with your tools (gmail_*/board_*/dispatch_* as needed). Post in-progress, do + verify the work, ` +
              `receipt on the row, board_add_todo next owner / wait-for-reply. If a skill is weak, dispatch/nudge Nova/Rachael/other AI and track handback. ` +
              `Hard stops: spend/delete/legal/secrets/client-confidential/bulk spam.`,
              `board:${row.id}`);
            note += `; autonomous job ${jobId} started (no human Send click)`;
            log(`loop #${row.id} autonomous job ${jobId} started`);
          }
          (state as unknown as Record<string, unknown>).executedRows = executedRows;
          const receipt = makeReceipt({
            endeavor_id: row.id,
            action_class: gated ? "loop-approval-gated" : "loop-check",
            direction_ref: decision.authorization, defcon_level: defcon.defcon_level,
            shield_state: gated ? "never" : decision.shield_state,
            loop_round: loop.round, loop_mode: plan.mode,
            loop_cadence_minutes: plan.cadence_minutes,
            next_loop_at: loop.next_due_at ?? due.next_due_at, loop_outcome: due.outcome,
            nudge_cadence_minutes: defcon.nudge_cadence_minutes,
            next_nudge_at: new Date(Date.now() + defcon.nudge_cadence_minutes * 60000).toISOString(),
            next_owner_proposal: row.todo_owner ?? null, note,
            model: null, tokens_in: 0, tokens_out: 0, cost_usd: 0,
            free_tier: true, token_action: burn.action,
            round_outcome: burn.action === "tap-glenn-cap-breach" ? "paused-cap"
              : gated ? "gated" : loop.stopped ? "stopped"
              : loop.unchanged > 0 ? "no-change" : "actionable",
          });
          try { appendFileSync(`${opts.stateDir}/accelerator-receipts.jsonl`, JSON.stringify(receipt) + "\n"); } catch { /* log below */ }
          log(`loop #${row.id} ${plan.mode} round ${loop.round} ${due.outcome}${loop.stopped ? " stopped" : ""} receipted`);
        }
        (state as unknown as Record<string, unknown>).loops = loops;
      }
      // iMessage nudges for BLOCKER/DECISION rows waiting on Steven.
      const cfg = loadNudgeConfig(opts.stateDir);
      if (cfg.enabled && cfg.handle && cfg.allowance === "always-owner" && opts.sendIMessage) {
        const now = Date.now();
        const today = new Date().toISOString().slice(0, 10);
        state.nudgesToday = state.nudgesToday.filter((d) => d === today);
        if (now - state.lastNudgeAt >= cfg.minIntervalMinutes * 60000 && state.nudgesToday.length < cfg.maxPerDay) {
          const rows = await opts.client.listRows({ status: "Active" });
          const waiting = rows.filter((r) => /^(BLOCKER|DECISION):/i.test(r.title) &&
            (r.todo_owner === "Steven" || (r.owners ?? []).includes("Steven")));
          if (waiting.length) {
            const top = waiting.slice(0, 3).map((r) =>
              `Endeavor #${r.id} ${r.title} | owner ${r.todo_owner ?? "Steven"} | action: ${r.next_todo ?? "decide"} | receipt row #${r.id} | next owner after you: GUS`).join("\n");
            const r = await opts.sendIMessage(cfg.handle,
              `GUS nudge (recurring until done/blocked): ${waiting.length} item(s) need your tap — everything else GUS handles under DEFCON allowance.\n${top}\nBoard: portal.startekenterprises.com`);
            log(`nudge ${r.ok ? "sent" : "failed"}: ${r.summary}`);
            if (r.ok) { state.lastNudgeAt = now; state.nudgesToday.push(today); }
          }
        }
      }
    } catch (e) {
      idleStreak++;
      log(`dispatch poller tick failed: ${e instanceof Error ? e.message : String(e)}`);
    }
    saveState(state);
  }
  const schedule = () => {
    if (stopped) return;
    const delay = idleStreak > 5 ? 300_000 : 60_000; // 60s active, 5m idle backoff
    timer = setTimeout(() => void tick().finally(schedule), delay);
    timer.unref?.();
  };
  void tick().finally(schedule); // launch/foreground pickup
  return { stop: () => { stopped = true; if (timer) clearTimeout(timer); }, tick };
}

export function appendPollerLog(stateDir: string, text: string): void {
  try { appendFileSync(`${stateDir}/dispatch-poller.jsonl`, JSON.stringify({ ts: Date.now(), text }) + "\n"); } catch { /* */ }
}
export const pollerLogExists = (stateDir: string) => existsSync(`${stateDir}/dispatch-poller.jsonl`);
