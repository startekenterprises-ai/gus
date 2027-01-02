/**
 * PC Shield modes (v0.100.59) — owner-chosen terminal allowance.
 * Glenn warp-speed 2027-01-02: build it, test on OMEN, dial down
 * if/as desired. Locked (no terminal) / Standard (allowlist +
 * approvals) / Permissive (user-scope terminal) / Admin (almost
 * domain-administrator: terminal + administrative tasks, elevation
 * 15m/60m/8h/24h/7d or persistent until revoked — no 60-min
 * babysitter max). Persistent Admin needs a stronger local
 * ceremony, a ⚠ indicator everywhere, a daily reminder, and
 * one-click downgrade. Approval tiers: ask each time,
 * approve-always per action type, or global approve-all (one
 * ceremony, persistent, audited receipts, revoke one click).
 * Shield still blocks malicious patterns at every mode/tier;
 * destructive actions still ask unless explicitly included with
 * a second confirmation. Every decision + execution is receipted
 * (hash-chained jsonl). Kill switch stops everything instantly.
 */
import { createHash } from "node:crypto";
import { appendFileSync, existsSync, readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";

export type PcShieldMode = "locked" | "standard" | "permissive" | "admin";
export type PcActionType = "shell" | "shell-admin" | "screenshot" | "click" | "type" | "key";
export type ElevationWindow = "15m" | "60m" | "8h" | "24h" | "7d" | "persistent";
export const ELEVATION_MS: Record<Exclude<ElevationWindow, "persistent">, number> = {
  "15m": 15 * 60_000, "60m": 60 * 60_000, "8h": 8 * 3_600_000,
  "24h": 24 * 3_600_000, "7d": 7 * 24 * 3_600_000,
};
export const ADMIN_CEREMONY_PHRASE = "I understand GUS Admin";
export const APPROVE_ALL_CEREMONY_PHRASE = "I understand GUS approve all";
export const PC_SHIELD_FILE = "pc-shield.json";
export const PC_RECEIPTS_FILE = "pc-shield-receipts.jsonl";

export interface PcShieldConfig {
  mode: PcShieldMode;
  elevation: ElevationWindow | null;
  elevation_granted_at: number | null;
  approve_always: PcActionType[];
  approve_all: boolean;
  approve_all_includes_destructive: boolean;
  kill_switch: boolean;
  set_by: string;
  set_at: number;
  last_reminder_at: number | null;
}
export const DEFAULT_PC_SHIELD: PcShieldConfig = {
  mode: "standard", elevation: null, elevation_granted_at: null,
  approve_always: [], approve_all: false,
  approve_all_includes_destructive: false, kill_switch: false,
  set_by: "default", set_at: 0, last_reminder_at: null,
};

export function parsePcShield(raw: unknown): PcShieldConfig {
  if (!raw || typeof raw !== "object") return { ...DEFAULT_PC_SHIELD };
  const r = raw as Record<string, unknown>;
  const mode = (["locked", "standard", "permissive", "admin"] as const)
    .includes(r.mode as PcShieldMode) ? r.mode as PcShieldMode : "standard";
  const elevation = (["15m", "60m", "8h", "24h", "7d", "persistent"] as const)
    .includes(r.elevation as ElevationWindow) ? r.elevation as ElevationWindow : null;
  const types = (["shell", "shell-admin", "screenshot", "click", "type", "key"] as const);
  return {
    mode, elevation: mode === "admin" ? elevation : null,
    elevation_granted_at: typeof r.elevation_granted_at === "number" ? r.elevation_granted_at : null,
    approve_always: Array.isArray(r.approve_always)
      ? r.approve_always.filter((t): t is PcActionType => types.includes(t as PcActionType)) : [],
    approve_all: r.approve_all === true,
    approve_all_includes_destructive: r.approve_all === true && r.approve_all_includes_destructive === true,
    kill_switch: r.kill_switch === true,
    set_by: String(r.set_by ?? "owner"),
    set_at: typeof r.set_at === "number" ? r.set_at : 0,
    last_reminder_at: typeof r.last_reminder_at === "number" ? r.last_reminder_at : null,
  };
}
export function loadPcShield(stateDir: string): PcShieldConfig {
  try { return parsePcShield(JSON.parse(readFileSync(join(stateDir, PC_SHIELD_FILE), "utf8"))); }
  catch { return { ...DEFAULT_PC_SHIELD }; }
}
function savePcShield(stateDir: string, cfg: PcShieldConfig): PcShieldConfig {
  writeFileSync(join(stateDir, PC_SHIELD_FILE), JSON.stringify(cfg, null, 2) + "\n", { mode: 0o600 });
  return cfg;
}

export interface PcReceipt {
  at: string; kind: string; actor: string; mode: PcShieldMode;
  action_type?: PcActionType; verdict: string; reason: string;
  command_hash?: string; prev_hash: string; hash: string;
}
export function appendPcReceipt(stateDir: string, r: Omit<PcReceipt, "at" | "prev_hash" | "hash">,
  now = Date.now()): PcReceipt {
  const file = join(stateDir, PC_RECEIPTS_FILE);
  let prev = "genesis";
  try {
    const lines = readFileSync(file, "utf8").trim().split("\n").filter(Boolean);
    if (lines.length) prev = String(JSON.parse(lines[lines.length - 1]).hash ?? prev);
  } catch { /* first receipt */ }
  const base = { at: new Date(now).toISOString(), ...r, prev_hash: prev };
  const hash = createHash("sha256").update(JSON.stringify(base)).digest("hex");
  const receipt = { ...base, hash };
  appendFileSync(file, JSON.stringify(receipt) + "\n", { mode: 0o600 });
  return receipt;
}
export const commandHash = (cmd: string) =>
  createHash("sha256").update(cmd).digest("hex").slice(0, 16);

/** Malicious at EVERY mode/tier — Shield never lets these through. */
export const MALICIOUS_PATTERNS: RegExp[] = [
  /mimikatz|sekurlsa|lsass.*dump|dump.*lsass|credential\s*dump/i,
  /disable.*(defender|firewall|antivirus|real-?time protection)|set-mppreference\s+-disablerealtimemonitoring|netsh\s+advfirewall\s+set\s+allprofiles\s+state\s+off/i,
  /vssadmin\s+delete\s+shadows|bcdedit\s+\/set\s+\{default\}\s+recoveryenabled\s+no/i,
  /format\s+[a-z]:|mkfs\.|dd\s+if=.*of=\/dev\/(disk|sd|nvme)/i,
  /rm\s+-rf\s+\/(\s|$)|rm\s+-rf\s+~(\s|$)|del\s+\/[sq]\s+[a-z]:\\windows|rd\s+\/s\s+\/q\s+[a-z]:\\/i,
  /curl[^|]*\|\s*(sh|bash|powershell|iex)|iwr[^|]*\|\s*iex|invoke-expression\s*\(.*downloadstring/i,
  /ransom|encrypt.*(all\s+)?files.*(pay|bitcoin)|cryptolocker/i,
  /keylog|steal.*(password|cookie|token)s?\b.*(send|upload|post)/i,
];
/** Destructive: asks even under approve-all unless explicitly
 *  included at ceremony AND second-confirmed per request. */
export const DESTRUCTIVE_PATTERNS: RegExp[] = [
  /\brm\s+-[rf]|\bdel\s+\/|\brd\s+\/s|remove-item.*-recurse|shred\s|wipe/i,
  /shutdown|restart-computer|stop-computer|reboot/i,
  /reg\s+delete|remove-itemproperty.*hklm|defaults\s+delete/i,
  /uninstall|msiexec\s+\/x|winget\s+uninstall|brew\s+uninstall/i,
  /net\s+user\s+\S+\s+\/delete|dscl\s+.*-delete|userdel/i,
  /diskpart|clear-disk|initialize-disk/i,
];
/** Standard-mode allowlist: read-only discovery runs without a tap. */
export const STANDARD_ALLOWLIST: RegExp[] = [
  /^(whoami|hostname|date|pwd|ls|dir|echo|ver|uname|sw_vers|systeminfo|ipconfig|ifconfig|ping|nslookup|git\s+(status|log|diff|branch)|node\s+--version|npm\s+--version|python3?\s+--version|get-process|get-service|get-childitem|cat|type|head|tail|which|where)\b/i,
];

export interface PcDecision {
  verdict: "allow" | "ask" | "deny";
  reason: string; destructive: boolean; malicious: boolean;
}
export function elevationActive(cfg: PcShieldConfig, now = Date.now()): boolean {
  if (cfg.mode !== "admin" || !cfg.elevation || cfg.elevation_granted_at == null) return false;
  if (cfg.elevation === "persistent") return true;
  return now - cfg.elevation_granted_at < ELEVATION_MS[cfg.elevation];
}
/** ⚠ indicator everywhere Admin/persistent/approve-all is live. */
export function pcShieldIndicator(cfg: PcShieldConfig, now = Date.now()): string {
  if (cfg.kill_switch) return "⛔ GUS PC kill switch ON — nothing runs";
  const warn = cfg.mode === "admin" || cfg.approve_all;
  const base = `PC Shield: ${cfg.mode.toUpperCase()}`
    + (cfg.mode === "admin" ? ` (elevation ${cfg.elevation ?? "none"}${elevationActive(cfg, now) ? ", active" : ", expired"})` : "")
    + (cfg.approve_all ? " + approve-all" : "");
  return warn ? `⚠ ${base}` : base;
}
/** Daily reminder while persistent Admin or approve-all stands. */
export function pcShieldReminderDue(cfg: PcShieldConfig, now = Date.now()): string | null {
  const standing = (cfg.mode === "admin" && cfg.elevation === "persistent") || cfg.approve_all;
  if (!standing || cfg.kill_switch) return null;
  if (cfg.last_reminder_at != null && now - cfg.last_reminder_at < 24 * 3_600_000) return null;
  return `⚠ Daily reminder: ${pcShieldIndicator(cfg, now)} is still on. One click downgrades to Standard and revokes approve-all.`;
}

export function decidePcAction(cfg: PcShieldConfig, type: PcActionType, command = "",
  opts: { now?: number; secondConfirmed?: boolean } = {}): PcDecision {
  const now = opts.now ?? Date.now();
  const malicious = MALICIOUS_PATTERNS.some((p) => p.test(command));
  const destructive = DESTRUCTIVE_PATTERNS.some((p) => p.test(command));
  const d = (verdict: PcDecision["verdict"], reason: string): PcDecision =>
    ({ verdict, reason, destructive, malicious });
  if (cfg.kill_switch) return d("deny", "Kill switch on — GUS PC stopped");
  if (malicious) return d("deny", "Shield malicious-pattern block — denied at every mode and approval tier");
  if (cfg.mode === "locked")
    return type === "screenshot"
      ? d("ask", "Locked: no terminal/click/type; screenshot asks")
      : d("deny", "Locked: no terminal, click, or type");
  if (destructive && !(cfg.approve_all && cfg.approve_all_includes_destructive && opts.secondConfirmed))
    return d("ask", "Destructive action asks (approve-all must explicitly include destructive + second confirmation)");
  if (type === "shell-admin" && !elevationActive(cfg, now))
    return d("ask", "Administrative task needs active Admin elevation (15m/60m/8h/24h/7d/persistent)");
  if (cfg.approve_all) return d("allow", "Global approve-all (ceremony on file, receipted, one-click revoke)");
  if (cfg.approve_always.includes(type)) return d("allow", `Approve-always for ${type} (receipted)`);
  if (cfg.mode === "admin") return d("allow", "Admin mode: terminal + administrative tasks within elevation");
  if (cfg.mode === "permissive")
    return type === "shell-admin"
      ? d("ask", "Permissive is user-scope; admin tasks need Admin mode")
      : d("allow", "Permissive: user-scope terminal + screen control");
  // standard
  if (type === "screenshot") return d("allow", "Standard: screenshot (observe) allowed");
  if (type === "shell" && STANDARD_ALLOWLIST.some((p) => p.test(command.trim())))
    return d("allow", "Standard allowlist read-only command");
  return d("ask", "Standard: allowlist auto, everything else asks");
}

export interface SetModeOpts {
  elevation?: ElevationWindow; ceremonyPhrase?: string;
  localCeremony?: boolean; setBy?: string; now?: number;
}
/** Raising to Admin (or persistent) needs the local ceremony;
 *  downgrading is always one click, no ceremony, revokes tiers. */
export function setPcShieldMode(stateDir: string, mode: PcShieldMode, opts: SetModeOpts = {}) {
  const now = opts.now ?? Date.now();
  const cur = loadPcShield(stateDir);
  const rank: Record<PcShieldMode, number> = { locked: 0, standard: 1, permissive: 2, admin: 3 };
  if (mode === "admin") {
    if (!opts.localCeremony || opts.ceremonyPhrase !== ADMIN_CEREMONY_PHRASE)
      return { ok: false, detail: `Admin needs the local ceremony: on this PC, type exactly "${ADMIN_CEREMONY_PHRASE}" and pick an elevation window (15m/60m/8h/24h/7d/persistent).` };
    if (!opts.elevation)
      return { ok: false, detail: "Pick an elevation window: 15m, 60m, 8h, 24h, 7d, or persistent until revoked." };
  }
  const downgrade = rank[mode] < rank[cur.mode];
  const cfg: PcShieldConfig = {
    ...cur, mode,
    elevation: mode === "admin" ? (opts.elevation ?? null) : null,
    elevation_granted_at: mode === "admin" ? now : null,
    approve_all: downgrade ? false : cur.approve_all,
    approve_all_includes_destructive: downgrade ? false : cur.approve_all_includes_destructive,
    approve_always: downgrade ? [] : cur.approve_always,
    kill_switch: false, set_by: opts.setBy ?? "owner", set_at: now,
    last_reminder_at: mode === "admin" && opts.elevation === "persistent" ? now : cur.last_reminder_at,
  };
  savePcShield(stateDir, cfg);
  appendPcReceipt(stateDir, { kind: "set-mode", actor: cfg.set_by, mode,
    verdict: "allow", reason: downgrade ? "one-click downgrade; approval tiers revoked"
      : `mode set${mode === "admin" ? ` elevation ${cfg.elevation}` : ""}` }, now);
  return { ok: true, cfg, indicator: pcShieldIndicator(cfg, now),
    detail: downgrade ? `Downgraded to ${mode}; approve-all/always revoked.`
      : `${pcShieldIndicator(cfg, now)} — every action receipted; kill switch and one-click downgrade always available.` };
}
export function setApproveAll(stateDir: string, on: boolean,
  opts: { ceremonyPhrase?: string; localCeremony?: boolean; includesDestructive?: boolean; setBy?: string; now?: number } = {}) {
  const now = opts.now ?? Date.now();
  const cur = loadPcShield(stateDir);
  if (on && (!opts.localCeremony || opts.ceremonyPhrase !== APPROVE_ALL_CEREMONY_PHRASE))
    return { ok: false, detail: `Approve-all needs one local ceremony: type exactly "${APPROVE_ALL_CEREMONY_PHRASE}". Destructive inclusion is a separate explicit choice; malicious patterns still block.` };
  const cfg = { ...cur, approve_all: on,
    approve_all_includes_destructive: on && opts.includesDestructive === true,
    last_reminder_at: on ? now : cur.last_reminder_at };
  savePcShield(stateDir, cfg);
  appendPcReceipt(stateDir, { kind: "approve-all", actor: opts.setBy ?? "owner", mode: cfg.mode,
    verdict: "allow", reason: on ? `approve-all on${cfg.approve_all_includes_destructive ? " incl. destructive (second confirm still required)" : ""}` : "approve-all revoked (one click)" }, now);
  return { ok: true, cfg, indicator: pcShieldIndicator(cfg, now) };
}
export function setApproveAlways(stateDir: string, type: PcActionType, on: boolean, setBy = "owner") {
  const cur = loadPcShield(stateDir);
  const cfg = { ...cur, approve_always: on
    ? [...new Set([...cur.approve_always, type])]
    : cur.approve_always.filter((t) => t !== type) };
  savePcShield(stateDir, cfg);
  appendPcReceipt(stateDir, { kind: "approve-always", actor: setBy, mode: cfg.mode,
    action_type: type, verdict: "allow", reason: on ? `approve-always ${type}` : `approve-always ${type} revoked` });
  return { ok: true, cfg };
}
export function pcKillSwitch(stateDir: string, on: boolean, setBy = "owner") {
  const cur = loadPcShield(stateDir);
  const cfg = { ...cur, kill_switch: on };
  savePcShield(stateDir, cfg);
  appendPcReceipt(stateDir, { kind: "kill-switch", actor: setBy, mode: cfg.mode,
    verdict: on ? "deny" : "allow", reason: on ? "kill switch ON — everything stops" : "kill switch released by owner" });
  return { ok: true, cfg, indicator: pcShieldIndicator(cfg) };
}
export function pcShieldStatus(stateDir: string, now = Date.now()) {
  const cfg = loadPcShield(stateDir);
  return { cfg, indicator: pcShieldIndicator(cfg, now),
    elevation_active: elevationActive(cfg, now),
    reminder: pcShieldReminderDue(cfg, now),
    receipts_file: existsSync(join(stateDir, PC_RECEIPTS_FILE)) ? PC_RECEIPTS_FILE : null };
}
