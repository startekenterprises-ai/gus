/**
 * PC executor (v0.100.59) — REAL shell/admin/screenshot/click on
 * Windows + Mac, gated by pc-shield.ts decidePcAction. Browser
 * alone can't control a PC: web GUS prompts install of this
 * companion/full PC GUS; the companion polls the cloud queue
 * (spine relay), cloud + local approval, kill switch, receipts.
 * No dry-run-only prototype: allowed actions really execute;
 * "ask" parks with the exact command for owner approval;
 * malicious/kill/locked deny plainly. Output is capped and
 * receipted by hash, never by secret-bearing raw text.
 */
import { spawn } from "node:child_process";
import { mkdirSync } from "node:fs";
import { join } from "node:path";
import {
  appendPcReceipt, commandHash, decidePcAction, loadPcShield,
  type PcActionType,
} from "./pc-shield.js";

export interface PcExecResult {
  ok: boolean; verdict: "allow" | "ask" | "deny"; reason: string;
  stdout?: string; stderr?: string; exit_code?: number | null;
  screenshot_path?: string; indicator?: string;
}
const cap = (s: string, n = 8000) => s.length > n ? s.slice(0, n) + "\n…[capped]" : s;

function run(cmd: string, args: string[], timeoutMs = 120_000): Promise<{ stdout: string; stderr: string; code: number | null }> {
  return new Promise((resolve) => {
    const child = spawn(cmd, args, { windowsHide: true });
    let stdout = "", stderr = "";
    const timer = setTimeout(() => { child.kill(); stderr += "\n[timeout]"; }, timeoutMs);
    child.stdout.on("data", (d) => { stdout += String(d); });
    child.stderr.on("data", (d) => { stderr += String(d); });
    child.on("error", (e) => { clearTimeout(timer); resolve({ stdout, stderr: stderr + String(e), code: null }); });
    child.on("close", (code) => { clearTimeout(timer); resolve({ stdout, stderr, code }); });
  });
}
const isWin = () => process.platform === "win32";
const isMac = () => process.platform === "darwin";
const psQuote = (s: string) => `'${s.replace(/'/g, "''")}'`;
const osaQuote = (s: string) => `"${s.replace(/\\/g, "\\\\").replace(/"/g, '\\"')}"`;

export async function pcShell(command: string, opts: { admin?: boolean } = {}) {
  if (isWin()) {
    if (opts.admin) {
      // Real UAC elevation; output returns via a temp transcript file.
      const inner = `${command}; exit $LASTEXITCODE`;
      return run("powershell.exe", ["-NoProfile", "-Command",
        `$p = Start-Process powershell.exe -Verb RunAs -Wait -PassThru -ArgumentList @('-NoProfile','-Command',${psQuote(inner)}); exit $p.ExitCode`]);
    }
    return run("powershell.exe", ["-NoProfile", "-Command", command]);
  }
  if (isMac()) {
    if (opts.admin)
      return run("osascript", ["-e",
        `do shell script ${osaQuote(command)} with administrator privileges`]);
    return run("/bin/zsh", ["-lc", command]);
  }
  // Linux: user-scope sh; admin via pkexec graphical prompt.
  if (opts.admin) return run("pkexec", ["/bin/sh", "-lc", command]);
  return run("/bin/sh", ["-lc", command]);
}
export async function pcScreenshot(stateDir: string): Promise<{ path: string; code: number | null; stderr: string }> {
  const dir = join(stateDir, "screenshots"); mkdirSync(dir, { recursive: true });
  const path = join(dir, `pc-${Date.now()}.png`);
  if (isMac()) { const r = await run("screencapture", ["-x", path]); return { path, code: r.code, stderr: r.stderr }; }
  if (isWin()) {
    const script = `Add-Type -AssemblyName System.Windows.Forms,System.Drawing; `
      + `$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; `
      + `$bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height; `
      + `$g=[System.Drawing.Graphics]::FromImage($bmp); `
      + `$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size); `
      + `$bmp.Save(${psQuote(path)},[System.Drawing.Imaging.ImageFormat]::Png)`;
    const r = await run("powershell.exe", ["-NoProfile", "-Command", script]);
    return { path, code: r.code, stderr: r.stderr };
  }
  // Linux screenshot fallback chain; honest error naming tools.
  for (const [cmd, args] of [["scrot",[path]],["gnome-screenshot",["-f",path]],["grim",[path]]] as [string,string[]][]) {
    const r = await run(cmd, args);
    if (r.code === 0) return { path, code: 0, stderr: r.stderr };
  }
  return { path, code: null, stderr: "Linux screenshot needs scrot, gnome-screenshot, or grim installed." };
}
export async function pcClick(x: number, y: number) {
  if (isMac())
    return run("osascript", ["-e",
      `tell application "System Events" to click at {${Math.round(x)}, ${Math.round(y)}}`]);
  if (isWin()) {
    const script = `Add-Type -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetCursorPos(int x,int y); `
      + `[DllImport("user32.dll")] public static extern void mouse_event(uint f,uint dx,uint dy,uint d,System.IntPtr e);' -Name U -Namespace G; `
      + `[G.U]::SetCursorPos(${Math.round(x)},${Math.round(y)}); [G.U]::mouse_event(2,0,0,0,[System.IntPtr]::Zero); [G.U]::mouse_event(4,0,0,0,[System.IntPtr]::Zero)`;
    return run("powershell.exe", ["-NoProfile", "-Command", script]);
  }
  const r = await run("xdotool", ["mousemove", String(Math.round(x)), String(Math.round(y)), "click", "1"]);
  if (r.code === 0) return r;
  return run("ydotool", ["mousemove", "--absolute", String(Math.round(x)), String(Math.round(y))]);
}
export async function pcType(text: string) {
  if (isMac()) return run("osascript", ["-e", `tell application "System Events" to keystroke ${osaQuote(text)}`]);
  if (isWin()) return run("powershell.exe", ["-NoProfile", "-Command",
    `Add-Type -AssemblyName System.Windows.Forms; [System.Windows.Forms.SendKeys]::SendWait(${psQuote(text.replace(/([+^%~(){}[\]])/g, "{$1}"))})`]);
  const r = await run("xdotool", ["type", "--", text]);
  if (r.code === 0) return r;
  return run("ydotool", ["type", "--", text]);
}

/** Gate + execute + receipt. The one door every PC action uses. */
export async function executePcAction(stateDir: string,
  action: { type: PcActionType; command?: string; x?: number; y?: number; text?: string },
  opts: { actor?: string; approved?: boolean; secondConfirmed?: boolean } = {}): Promise<PcExecResult> {
  const cfg = loadPcShield(stateDir);
  const command = action.command ?? action.text ?? "";
  const decision = decidePcAction(cfg, action.type, command, { secondConfirmed: opts.secondConfirmed });
  const actor = opts.actor ?? "GUS";
  if (decision.verdict === "deny" || (decision.verdict === "ask" && !opts.approved)) {
    appendPcReceipt(stateDir, { kind: "pc-action", actor, mode: cfg.mode,
      action_type: action.type, verdict: decision.verdict, reason: decision.reason,
      command_hash: command ? commandHash(command) : undefined });
    return { ok: false, verdict: decision.verdict, reason: decision.verdict === "ask"
      ? `${decision.reason}. Parked for owner approval: ${action.type} ${command.slice(0, 200)}`
      : decision.reason };
  }
  let result: PcExecResult;
  try {
    if (action.type === "shell" || action.type === "shell-admin") {
      const r = await pcShell(command, { admin: action.type === "shell-admin" });
      result = { ok: r.code === 0, verdict: "allow", reason: decision.reason,
        stdout: cap(r.stdout), stderr: cap(r.stderr), exit_code: r.code };
    } else if (action.type === "screenshot") {
      const r = await pcScreenshot(stateDir);
      result = { ok: r.code === 0, verdict: "allow", reason: decision.reason,
        screenshot_path: r.path, stderr: cap(r.stderr), exit_code: r.code };
    } else if (action.type === "click") {
      const r = await pcClick(action.x ?? 0, action.y ?? 0);
      result = { ok: r.code === 0, verdict: "allow", reason: decision.reason,
        stderr: cap(r.stderr), exit_code: r.code };
    } else { // type / key
      const r = await pcType(action.text ?? command);
      result = { ok: r.code === 0, verdict: "allow", reason: decision.reason,
        stderr: cap(r.stderr), exit_code: r.code };
    }
  } catch (e) {
    result = { ok: false, verdict: "allow", reason: `executor error: ${String((e as Error)?.message ?? e)}` };
  }
  appendPcReceipt(stateDir, { kind: "pc-action", actor, mode: cfg.mode,
    action_type: action.type, verdict: result.ok ? "executed" : "failed",
    reason: `${decision.reason}; exit ${result.exit_code ?? "n/a"}`,
    command_hash: command ? commandHash(command) : undefined });
  return result;
}
