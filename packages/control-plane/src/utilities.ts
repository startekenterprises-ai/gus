/**
 * v0.96.3: Easter-egg utilities on the Mac core (Glenn's AutoHotkey
 * pair): keep-awake / mouse jiggler and type-into-console (paste
 * where paste fails — VMware/KVM consoles).
 *
 * Keep-awake holds a real IOPMAssertion
 * (kIOPMAssertPreventUserIdleDisplaySleep, grounded in the iMac
 * SDK's IOKit/pwr_mgt/IOPMLib.h) inside the long-lived GusMacHost
 * helper, with an optional 1px CGEvent mouse jiggle. It prevents
 * display sleep / screen lock while on, auto-stops at the chosen
 * duration, and every start/stop is receipted.
 *
 * Type-into-console counts down 3s so the operator can focus the
 * console, then types via the helper's CGEvent unicode typing
 * (Input.swift typeUnicode — the same field-proven path as
 * mac.type). The text is secret-guarded (patterns + vault values
 * refused), credential-looking text needs an extra explicit
 * confirm, and the receipt stores hash + length + front app,
 * never the body.
 */
import { execFile } from "node:child_process";
import { appendFileSync, existsSync, readFileSync } from "node:fs";
import { screenText, type ToolClass } from "@gus/shared";
import { sha256Hex } from "@gus/gate";

export const UTILITY_TOOL_CLASSES: Record<string, ToolClass> = {
  keep_awake: "write",
  type_text: "write",
};

export function isUtilityTool(tool: string): boolean {
  return tool in UTILITY_TOOL_CLASSES;
}

/** Credential-looking: password-ish labels, long high-entropy-ish
 *  tokens, or key=value secret shapes. Deliberately broad — the
 *  cost is one extra confirm, never a silent password type. */
export function looksCredentialLike(text: string): boolean {
  if (/\b(password|passwd|passphrase|secret|token|api[_-]?key|private[_-]?key)\b\s*[:=]/i.test(text)) return true;
  if (/-----BEGIN [A-Z ]*PRIVATE KEY-----/.test(text)) return true;
  const tokens = text.split(/\s+/).filter(Boolean);
  return tokens.some((t) => t.length >= 24 && /[a-z]/.test(t) && /[A-Z]/.test(t) && /\d/.test(t) && !/^https?:\/\//.test(t));
}

export interface UtilityReceipt {
  id: string;
  ts: number;
  agent: "GUS";
  owner: string;
  action: "keep_awake_start" | "keep_awake_stop" | "type_text";
  outcome: "started" | "stopped" | "typed" | "refused" | "failed";
  detail: string;
  textHash?: string;
  textLength?: number;
  targetApp?: string;
  approvalId?: string;
}

export interface KeepAwakeStatus {
  active: boolean;
  jiggle: boolean;
  endsAt?: number;
  detail: string;
}

export interface UtilitiesTransport {
  keepAwakeStart(minutes: number, jiggle: boolean): Promise<KeepAwakeStatus>;
  keepAwakeStop(): Promise<KeepAwakeStatus>;
  keepAwakeStatus(): Promise<KeepAwakeStatus>;
  typeText(text: string): Promise<string>;
  frontApp(): Promise<string>;
  clipboardText(): Promise<string>;
}

export interface UtilityOutcome { ok: boolean; summary: string; refused?: boolean }

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

export class UtilitiesService {
  private lastStatus: KeepAwakeStatus = {
    active: false, jiggle: false,
    detail: "Keep-awake is off. While on, it prevents display sleep and screen lock on this Mac.",
  };

  constructor(
    private transport: UtilitiesTransport,
    private opts: {
      receiptsPath: string;
      owner?: () => string;
      vault?: { findValuesIn(text: string): string[] };
      countdownMs?: number;
      sleepFn?: (ms: number) => Promise<void>;
    },
  ) {}

  status(): KeepAwakeStatus { return this.lastStatus; }

  async refreshStatus(): Promise<KeepAwakeStatus> {
    try { this.lastStatus = await this.transport.keepAwakeStatus(); } catch { /* keep last known */ }
    return this.lastStatus;
  }

  receipts(limit = 10): UtilityReceipt[] {
    try {
      if (!existsSync(this.opts.receiptsPath)) return [];
      return readFileSync(this.opts.receiptsPath, "utf8").split("\n").filter(Boolean)
        .map((l) => JSON.parse(l) as UtilityReceipt).slice(-limit).reverse();
    } catch { return []; }
  }

  private receipt(r: Omit<UtilityReceipt, "id" | "ts" | "agent" | "owner">): UtilityReceipt {
    const full: UtilityReceipt = {
      id: `utr-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`,
      ts: Date.now(), agent: "GUS", owner: this.opts.owner?.() ?? "operator", ...r,
    };
    try { appendFileSync(this.opts.receiptsPath, JSON.stringify(full) + "\n", { mode: 0o600 }); } catch { /* id still returned */ }
    return full;
  }

  async execute(jobId: string, tool: string, args: Record<string, unknown>, approvalId?: string): Promise<UtilityOutcome> {
    if (tool === "keep_awake") return this.keepAwake(args, approvalId);
    if (tool === "type_text") return this.typeText(args, approvalId);
    return { ok: false, refused: true, summary: `unknown utility tool "${tool}" — nothing executed` };
  }

  private async keepAwake(args: Record<string, unknown>, approvalId?: string): Promise<UtilityOutcome> {
    const action = String(args.action ?? "start").toLowerCase();
    try {
      if (action === "stop" || action === "off") {
        this.lastStatus = await this.transport.keepAwakeStop();
        const r = this.receipt({ action: "keep_awake_stop", outcome: "stopped", approvalId, detail: this.lastStatus.detail });
        return { ok: true, summary: `keep_awake stopped — display sleep/lock are back to normal. Receipt ${r.id}.` };
      }
      if (action === "status") {
        const s = await this.refreshStatus();
        return { ok: true, summary: `keep_awake: ${s.detail}` };
      }
      const minutes = Math.max(1, Math.min(24 * 60, Math.floor(Number(args.minutes ?? 60)) || 60));
      const jiggle = args.jiggle !== false;
      this.lastStatus = await this.transport.keepAwakeStart(minutes, jiggle);
      const r = this.receipt({
        action: "keep_awake_start", outcome: "started", approvalId,
        detail: `${minutes} min, jiggle ${jiggle ? "on" : "off"} — ${this.lastStatus.detail}`,
      });
      return {
        ok: true,
        summary: `keep_awake on for ${minutes} minute(s)${jiggle ? " with a 1px mouse jiggle" : ""} — this Mac will not display-sleep or lock while it runs; it auto-stops. Receipt ${r.id}.`,
      };
    } catch (e) {
      const detail = e instanceof Error ? e.message : String(e);
      const r = this.receipt({ action: action === "stop" ? "keep_awake_stop" : "keep_awake_start", outcome: "failed", approvalId, detail });
      return { ok: false, refused: true, summary: `keep_awake failed loudly: ${detail} Receipt ${r.id}.` };
    }
  }

  private async typeText(args: Record<string, unknown>, approvalId?: string): Promise<UtilityOutcome> {
    let text = typeof args.text === "string" ? args.text : "";
    if (!text && (args.source === "clipboard" || args.clipboard === true)) {
      try { text = await this.transport.clipboardText(); }
      catch (e) {
        return { ok: false, refused: true, summary: `type_text failed loudly: could not read the clipboard (${e instanceof Error ? e.message : String(e)}) — nothing typed.` };
      }
    }
    const base = { action: "type_text" as const, textHash: sha256Hex(text), textLength: text.length, approvalId };
    if (!text) return { ok: false, refused: true, summary: "type_text failed loudly: no text named (arg `text`, or source:\"clipboard\") — nothing typed." };
    if (text.length > 20_000) {
      const r = this.receipt({ ...base, outcome: "refused", detail: "text over 20000 chars" });
      return { ok: false, refused: true, summary: `type_text refused: ${text.length} chars is over the 20,000-char typing cap — split it. Nothing typed. Receipt ${r.id}.` };
    }
    const screened = screenText(text);
    if (!screened.clean) {
      const classes = [...new Set(screened.findings.map((f) => f.patternClass))].join(", ");
      const r = this.receipt({ ...base, outcome: "refused", detail: `secret-guard [${classes}]` });
      return { ok: false, refused: true, summary: `type_text refused by the secret-guard: matches secret pattern(s) [${classes}] — nothing typed. Receipt ${r.id}.` };
    }
    const vaultNames = this.opts.vault?.findValuesIn(text) ?? [];
    if (vaultNames.length) {
      const r = this.receipt({ ...base, outcome: "refused", detail: `vault secret [${vaultNames.join(", ")}]` });
      return { ok: false, refused: true, summary: `type_text refused by the secret-guard: contains stored vault secret(s) [${vaultNames.join(", ")}] — nothing typed. Receipt ${r.id}.` };
    }
    if (looksCredentialLike(text) && args.credentialConfirmed !== true) {
      const r = this.receipt({ ...base, outcome: "refused", detail: "credential-looking text without extra confirm" });
      return {
        ok: false, refused: true,
        summary: `type_text paused: this text looks credential-like, and GUS never types passwords silently. Re-run with credentialConfirmed:true (the approval shows the preview) if you really mean it. Nothing typed. Receipt ${r.id}.`,
      };
    }
    const countdownMs = this.opts.countdownMs ?? 3_000;
    if (countdownMs > 0) await (this.opts.sleepFn ?? sleep)(countdownMs);
    let targetApp = "";
    try { targetApp = await this.transport.frontApp(); } catch { targetApp = ""; }
    try {
      await this.transport.typeText(text);
    } catch (e) {
      const detail = e instanceof Error ? e.message : String(e);
      const r = this.receipt({ ...base, outcome: "failed", targetApp: targetApp || undefined, detail });
      return {
        ok: false, refused: true,
        summary: `type_text failed loudly: ${detail} — typing needs Accessibility permission for GUS (System Settings > Privacy & Security > Accessibility). Receipt ${r.id}.`,
      };
    }
    const r = this.receipt({ ...base, outcome: "typed", targetApp: targetApp || undefined, detail: `typed ${text.length} chars after ${Math.round(countdownMs / 1000)}s countdown` });
    return {
      ok: true,
      summary: `type_text typed ${text.length} chars into ${targetApp || "the focused app"} (paste-where-paste-fails). Receipt ${r.id} — hash + length only, body never stored.`,
    };
  }
}

/** Clipboard via pbpaste (Mac core only). */
export function pbpaste(): Promise<string> {
  return new Promise((resolve, reject) => {
    execFile("/usr/bin/pbpaste", [], { timeout: 5_000, maxBuffer: 1024 * 1024 }, (err, stdout) => {
      if (err) reject(new Error(err.message));
      else resolve(String(stdout));
    });
  });
}
