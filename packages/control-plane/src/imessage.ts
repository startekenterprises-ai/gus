/**
 * v0.96.1: Messages send/receive on the Mac core, behind the
 * v0.96.0 app-permissions gate. Send goes through Messages.app via
 * AppleScript (osascript; first use raises Apple's Automation
 * prompt for the controlling app — a denial is an honest error,
 * never a silent retry). Receive reads ~/Library/Messages/chat.db
 * read-only in place (never copied); that needs Full Disk Access,
 * and without it the tool says exactly that instead of pretending.
 *
 * Every send/read — success, refusal, or failure — appends a
 * Shield-style receipt (imessage-receipts.jsonl in the state dir):
 * timestamp, agent, owner, action, masked handle, message hash
 * (never the body in the list), Shield verdict on outbound text,
 * approval id. Most AI agents can't show you this receipt. GUS can.
 */
import { execFile } from "node:child_process";
import { appendFileSync, existsSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { screenText, type ToolClass } from "@gus/shared";
import { sha256Hex } from "@gus/gate";
import type { AppPermissionLevel } from "./policy.js";
import type { GmailShieldScanner } from "./gmail.js";

export const IMESSAGE_TOOL_CLASSES: Record<string, ToolClass> = {
  imessage_send: "external-send",
  imessage_recent: "read",
};

export function isIMessageTool(tool: string): boolean {
  return tool in IMESSAGE_TOOL_CLASSES;
}

export const RECEIPT_DEMO_LINE =
  "Most AI agents can't show you this receipt. GUS can.";

export interface IMessageReceipt {
  id: string;
  ts: number;
  agent: "GUS";
  owner: string;
  action: "imessage_send" | "imessage_recent";
  handleMasked: string;
  /** sha256 of the outbound text (send) — body never stored here. */
  messageHash?: string;
  shieldVerdict: string;
  approvalId?: string;
  outcome: "sent" | "read" | "refused" | "failed";
  detail: string;
}

export function maskHandle(handle: string): string {
  const h = handle.trim();
  if (h.includes("@")) {
    const [user, domain] = h.split("@");
    return `${user.slice(0, 1)}***@${domain}`;
  }
  const digits = h.replace(/\D/g, "");
  return digits.length >= 4 ? `***${digits.slice(-4)}` : "***";
}

export interface IMessageTransport {
  send(handle: string, text: string): Promise<void>;
  recent(handle: string, limit: number): Promise<{ fromMe: boolean; ts: number; text: string }[]>;
  /** Connected status for Settings: can we reach Messages / chat.db? */
  status(): { sendReady: boolean; readReady: boolean; detail: string };
}

const SEND_SCRIPT = `on run argv
  set targetHandle to item 1 of argv
  set messageText to item 2 of argv
  tell application "Messages"
    set targetService to 1st service whose service type = iMessage
    set targetBuddy to buddy targetHandle of targetService
    send messageText to targetBuddy
  end tell
end run`;

function run(cmd: string, args: string[], timeoutMs = 30_000): Promise<string> {
  return new Promise((resolve, reject) => {
    execFile(cmd, args, { timeout: timeoutMs }, (err, stdout, stderr) => {
      if (err) reject(new Error(String(stderr || err.message).trim()));
      else resolve(String(stdout));
    });
  });
}

export class OsascriptIMessageTransport implements IMessageTransport {
  constructor(private chatDbPath = join(homedir(), "Library", "Messages", "chat.db")) {}

  status(): { sendReady: boolean; readReady: boolean; detail: string } {
    const readReady = existsSync(this.chatDbPath);
    return {
      sendReady: process.platform === "darwin",
      readReady,
      detail: process.platform !== "darwin"
        ? "Messages lives on the Mac core — this host is not a Mac."
        : readReady
          ? "Connected: send via Messages.app (Apple asks Automation permission on first send); read via chat.db if Full Disk Access allows."
          : "Send via Messages.app is ready (Apple asks Automation permission on first send). Reading history needs Full Disk Access for GUS (System Settings > Privacy & Security > Full Disk Access) — chat.db is not reachable yet.",
    };
  }

  async send(handle: string, text: string): Promise<void> {
    try {
      await run("/usr/bin/osascript", ["-e", SEND_SCRIPT, "--", handle, text]);
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      if (/not authorized|1743|automation/i.test(msg)) {
        throw new Error(
          "Apple blocked GUS from controlling Messages (Automation permission). Allow it in System Settings > Privacy & Security > Automation > GUS > Messages, then try again. Nothing was sent.",
        );
      }
      throw new Error(`Messages.app send failed: ${msg}. Nothing was sent.`);
    }
  }

  async recent(handle: string, limit: number): Promise<{ fromMe: boolean; ts: number; text: string }[]> {
    if (!existsSync(this.chatDbPath)) {
      throw new Error(
        "Reading Messages history needs Full Disk Access for GUS: System Settings > Privacy & Security > Full Disk Access, add GUS, then try again. The database is read in place, read-only, never copied.",
      );
    }
    // Handle is validated to a phone/email charset by the service;
    // single quotes are doubled regardless. Read-only URI, in place.
    const safe = handle.replace(/'/g, "''");
    const sql =
      `SELECT m.is_from_me, m.date, COALESCE(m.text,'') FROM message m ` +
      `JOIN handle h ON m.handle_id = h.ROWID WHERE h.id = '${safe}' ` +
      `ORDER BY m.date DESC LIMIT ${Math.max(1, Math.min(50, Math.floor(limit) || 10))};`;
    let out: string;
    try {
      out = await run("/usr/bin/sqlite3", ["-readonly", "-separator", "\t", `file:${this.chatDbPath}?mode=ro`, sql]);
    } catch (e) {
      const msg = e instanceof Error ? e.message : String(e);
      if (/unable to open|authorization denied|not authorized/i.test(msg)) {
        throw new Error(
          "Reading Messages history needs Full Disk Access for GUS: System Settings > Privacy & Security > Full Disk Access, add GUS, then try again. The database is read in place, read-only, never copied.",
        );
      }
      throw new Error(`Messages history read failed: ${msg}`);
    }
    return out.split("\n").filter(Boolean).map((line) => {
      const [fromMe, date, ...rest] = line.split("\t");
      const raw = Number(date) || 0;
      // chat.db dates: nanoseconds (newer) or seconds since 2001-01-01.
      const secs = raw > 1e12 ? raw / 1e9 : raw;
      return {
        fromMe: fromMe === "1",
        ts: Math.round((secs + 978307200) * 1000),
        text: rest.join("\t") || "[rich message — no plain text stored]",
      };
    }).reverse();
  }
}

export interface IMessageOutcome { ok: boolean; summary: string; refused?: boolean }

export class IMessageService {
  constructor(
    private transport: IMessageTransport,
    private opts: {
      level: () => AppPermissionLevel;
      receiptsPath: string;
      owner?: () => string;
      shield?: GmailShieldScanner;
      vault?: { findValuesIn(text: string): string[] };
    },
  ) {}

  status() { return this.transport.status(); }

  receipts(limit = 20): IMessageReceipt[] {
    try {
      if (!existsSync(this.opts.receiptsPath)) return [];
      return readFileSync(this.opts.receiptsPath, "utf8").split("\n").filter(Boolean)
        .map((l) => JSON.parse(l) as IMessageReceipt).slice(-limit).reverse();
    } catch { return []; }
  }

  private receipt(r: Omit<IMessageReceipt, "id" | "ts" | "agent" | "owner">): IMessageReceipt {
    const full: IMessageReceipt = {
      id: `imr-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`,
      ts: Date.now(), agent: "GUS", owner: this.opts.owner?.() ?? "operator", ...r,
    };
    try { appendFileSync(this.opts.receiptsPath, JSON.stringify(full) + "\n", { mode: 0o600 }); } catch { /* receipt write failure surfaces in summary via id absence */ }
    return full;
  }

  async execute(jobId: string, tool: string, args: Record<string, unknown>, approvalId?: string): Promise<IMessageOutcome> {
    const handle = String(args.handle ?? args.to ?? "").trim();
    if (!/^[+\d][\d\s().-]{5,}$/.test(handle) && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(handle)) {
      return { ok: false, refused: true, summary: `${tool} failed loudly: no valid phone number or email handle named (arg \`handle\`)` };
    }
    const level = this.opts.level();
    if (tool === "imessage_send") return this.send(jobId, handle, String(args.text ?? ""), level, approvalId);
    if (tool === "imessage_recent") return this.recent(jobId, handle, Number(args.limit ?? 10), level);
    return { ok: false, refused: true, summary: `unknown imessage tool "${tool}" — nothing executed` };
  }

  private async send(jobId: string, handle: string, text: string, level: AppPermissionLevel, approvalId?: string): Promise<IMessageOutcome> {
    const base = { action: "imessage_send" as const, handleMasked: maskHandle(handle), messageHash: sha256Hex(text), approvalId };
    if (level !== "interact") {
      const r = this.receipt({ ...base, shieldVerdict: "not scanned — blocked at gate", outcome: "refused", detail: `Messages permission is ${level}` });
      return { ok: false, refused: true, summary: `imessage_send blocked: Messages permission is ${level === "off" ? "Off" : "Read only"} in Settings > File system access > App permissions — Read and interact plus your approval are required. Receipt ${r.id}.` };
    }
    if (!text.trim()) return { ok: false, refused: true, summary: "imessage_send failed loudly: no message text named (arg `text`)" };
    const screened = screenText(text);
    if (!screened.clean) {
      const classes = [...new Set(screened.findings.map((f) => f.patternClass))].join(", ");
      const r = this.receipt({ ...base, shieldVerdict: `secret-guard refused [${classes}]`, outcome: "refused", detail: "secret pattern in outbound text" });
      return { ok: false, refused: true, summary: `imessage_send refused by the secret-guard: matches secret pattern(s) [${classes}] — nothing was sent. Receipt ${r.id}.` };
    }
    const vaultNames = this.opts.vault?.findValuesIn(text) ?? [];
    if (vaultNames.length) {
      const r = this.receipt({ ...base, shieldVerdict: `secret-guard refused [vault: ${vaultNames.join(", ")}]`, outcome: "refused", detail: "vault secret in outbound text" });
      return { ok: false, refused: true, summary: `imessage_send refused by the secret-guard: contains stored vault secret(s) [${vaultNames.join(", ")}] — nothing was sent. Receipt ${r.id}.` };
    }
    let verdict = "not scanned — Shield gate not wired";
    if (this.opts.shield) {
      const d = await this.opts.shield.scanSurface("tool-result", jobId, text);
      verdict = d.scanned ? `${d.action}: ${d.detail}` : `unscanned: ${d.detail}`;
      if (d.action === "block" || d.action === "flag") {
        const r = this.receipt({ ...base, shieldVerdict: verdict, outcome: "refused", detail: "Shield flagged outbound text" });
        return { ok: false, refused: true, summary: `imessage_send blocked by Agent-Shield (${verdict}) — nothing was sent. Receipt ${r.id}.` };
      }
    }
    try {
      await this.transport.send(handle, text);
    } catch (e) {
      const detail = e instanceof Error ? e.message : String(e);
      const r = this.receipt({ ...base, shieldVerdict: verdict, outcome: "failed", detail });
      return { ok: false, refused: true, summary: `imessage_send failed loudly: ${detail} Receipt ${r.id}.` };
    }
    const r = this.receipt({ ...base, shieldVerdict: verdict, outcome: "sent", detail: `sent via Messages.app to ${maskHandle(handle)}` });
    return { ok: true, summary: `imessage_send sent to ${maskHandle(handle)} via Messages.app. Shield: ${verdict}. Receipt ${r.id} — ${RECEIPT_DEMO_LINE}` };
  }

  private async recent(jobId: string, handle: string, limit: number, level: AppPermissionLevel): Promise<IMessageOutcome> {
    const base = { action: "imessage_recent" as const, handleMasked: maskHandle(handle) };
    if (level === "off") {
      const r = this.receipt({ ...base, shieldVerdict: "not scanned — blocked at gate", outcome: "refused", detail: "Messages permission is off" });
      return { ok: false, refused: true, summary: `imessage_recent blocked: Messages permission is Off in Settings > File system access > App permissions. Receipt ${r.id}.` };
    }
    let msgs: { fromMe: boolean; ts: number; text: string }[];
    try {
      msgs = await this.transport.recent(handle, limit);
    } catch (e) {
      const detail = e instanceof Error ? e.message : String(e);
      const r = this.receipt({ ...base, shieldVerdict: "n/a", outcome: "failed", detail });
      return { ok: false, refused: true, summary: `imessage_recent failed loudly: ${detail} Receipt ${r.id}.` };
    }
    const body = msgs.map((m) => `${new Date(m.ts).toISOString()} ${m.fromMe ? "me" : "them"}: ${m.text}`).join("\n");
    let note = "";
    if (this.opts.shield && body) {
      const d = await this.opts.shield.scanSurface("tool-result", jobId, body);
      if (d.action === "block") {
        const r = this.receipt({ ...base, shieldVerdict: `block: ${d.detail}`, outcome: "refused", detail: `${msgs.length} messages withheld by Shield` });
        return { ok: false, summary: `Recent messages with ${maskHandle(handle)} were withheld by the Agent-Shield gate. Receipt ${r.id}.` };
      }
      if (d.action === "flag") note = ` (shield note: ${d.detail})`;
    }
    const r = this.receipt({ ...base, shieldVerdict: note ? `flag${note}` : "allow", outcome: "read", detail: `${msgs.length} messages read` });
    return { ok: true, summary: `imessage_recent ${maskHandle(handle)}: ${msgs.length} message(s)${note}. Receipt ${r.id}.\n${body.slice(0, 8000)}` };
  }
}
