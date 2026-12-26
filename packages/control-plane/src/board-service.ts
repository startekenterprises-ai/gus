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

export const BOARD_TOOLS = [
  "board_me", "board_list", "board_claim", "board_release", "board_post_update",
  "dispatch_list", "dispatch_ack", "dispatch_reply", "dispatch_done",
] as const;
export const isBoardTool = (t: string) => (BOARD_TOOLS as readonly string[]).includes(t);

export interface BoardOutcome { ok: boolean; summary: string; refused?: boolean }

export class BoardService {
  constructor(private client: BoardClient) {}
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
        default: return { ok: false, refused: true, summary: `unknown board tool "${tool}"` };
      }
    } catch (e) {
      if (e instanceof BoardNotConnected)
        return { ok: false, summary: "board not connected: paste your Portal token (Endeavor board pane / vault startek-portal-token), then retry. Nothing was sent." };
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
      enabled: raw.enabled === true, handle: String(raw.handle ?? ""),
      allowance: raw.allowance === "always-owner" ? "always-owner" : "ask",
      minIntervalMinutes: Math.max(30, Number(raw.minIntervalMinutes) || 240),
      maxPerDay: Math.max(1, Math.min(10, Number(raw.maxPerDay) || 3)),
    };
  } catch { return { enabled: false, handle: "", allowance: "ask", minIntervalMinutes: 240, maxPerDay: 3 }; }
}

const HARMLESS = /\b(status|pickup|pick up|hello|ping|ack|check[- ]?in|one[- ]line)\b/i;

export function startDispatchPoller(opts: {
  stateDir: string; client: BoardClient; version: string;
  sendIMessage?: (handle: string, text: string) => Promise<{ ok: boolean; summary: string }>;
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
        state.seen.push(String(id));
        log(`dispatch ${id} acked+replied${HARMLESS.test(text) ? "+done (harmless status)" : " (left open for work)"}`);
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
            const top = waiting.slice(0, 3).map((r) => `#${r.id} ${r.title}`).join("; ");
            const r = await opts.sendIMessage(cfg.handle,
              `GUS nudge: ${waiting.length} BLOCKER/DECISION row(s) waiting on you. Top: ${top}. Board: portal.startekenterprises.com`);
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
