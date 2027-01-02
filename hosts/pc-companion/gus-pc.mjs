#!/usr/bin/env node
/**
 * GUS PC companion (v0.100.59) — Windows (OMEN) + Mac.
 * Browser alone can't control a PC; web GUS prompts install of
 * this companion. It polls the cloud queue (spine relay, outbound
 * only), executes through the PC Shield gate (Locked/Standard/
 * Permissive/Admin, approval tiers, kill switch, receipts), and
 * posts results back. Local CLI is the owner's ceremony surface:
 * raising Admin / approve-all happens HERE, on the PC, typed.
 *
 *   node gus-pc.mjs status
 *   node gus-pc.mjs set-mode standard|locked|permissive
 *   node gus-pc.mjs set-mode admin persistent   (typed ceremony)
 *   node gus-pc.mjs approve-all on [--destructive] | off
 *   node gus-pc.mjs approve-always shell on|off
 *   node gus-pc.mjs kill on|off
 *   node gus-pc.mjs run "whoami" [--admin] [--approved] [--second]
 *   node gus-pc.mjs screenshot | click 500 300 | type "hello"
 *   node gus-pc.mjs poll   (one cloud-queue tick; env below)
 *   node gus-pc.mjs serve  (poll loop, 15s)
 * Cloud env: GUS_PC_DEVICE_ID + GUS_PC_DEVICE_CREDENTIAL
 * (from the Google device-code link; never commit/print them).
 * State: ~/.gus/pc (override GUS_PC_STATE_DIR).
 */
import { mkdirSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import {
  pcShieldStatus, setPcShieldMode, setApproveAll, setApproveAlways,
  pcKillSwitch, ADMIN_CEREMONY_PHRASE, APPROVE_ALL_CEREMONY_PHRASE,
} from "../../packages/control-plane/dist/pc-shield.js";
import { executePcAction } from "../../packages/control-plane/dist/pc-executor.js";

const stateDir = process.env.GUS_PC_STATE_DIR || join(homedir(), ".gus", "pc");
mkdirSync(stateDir, { recursive: true });
const [cmd, ...args] = process.argv.slice(2);
const ask = (q) => new Promise((res) => {
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  rl.question(q, (a) => { rl.close(); res(a.trim()); });
});
const show = (o) => console.log(typeof o === "string" ? o : JSON.stringify(o, null, 2));

async function cloudTick() {
  const deviceId = process.env.GUS_PC_DEVICE_ID;
  const credential = process.env.GUS_PC_DEVICE_CREDENTIAL;
  if (!deviceId || !credential) {
    show("Cloud poll not linked: set GUS_PC_DEVICE_ID + GUS_PC_DEVICE_CREDENTIAL (Google device-code link), or use local run/screenshot/click.");
    return "unlinked";
  }
  const base = process.env.GUS_SPINE_BASE || "https://id.startekenterprises.com";
  const post = async (path, body, jwt) => {
    const r = await fetch(base + path, { method: "POST",
      headers: { "content-type": "application/json", ...(jwt ? { authorization: `Bearer ${jwt}` } : {}) },
      body: JSON.stringify(body ?? {}) });
    return { status: r.status, data: await r.json().catch(() => null) };
  };
  const refresh = await post("/auth/refresh", { deviceId, deviceCredential: credential });
  const jwt = refresh.data?.jwt;
  if (!jwt) { show("Cloud poll: device credential refused — re-link."); return "error"; }
  const claim = await post("/api/relay/claim", {}, jwt);
  const task = claim.data?.task;
  if (!task) { show("Cloud poll: idle, no task."); return "idle"; }
  // Task text may carry a PC directive: pc:shell <cmd> / pc:screenshot /
  // pc:click x y / pc:type <text>. Anything else parks plainly.
  const text = String(task.text ?? "");
  const m = /^pc:(shell-admin|shell|screenshot|click|type)\s*([\s\S]*)$/.exec(text.trim());
  let outcome;
  if (!m) outcome = { ok: false, result: "PC companion: task had no pc: directive — parked, nothing executed." };
  else {
    const [, kind, rest] = m;
    const action = kind === "click"
      ? { type: "click", x: Number(rest.split(/\s+/)[0]), y: Number(rest.split(/\s+/)[1]) }
      : kind === "screenshot" ? { type: "screenshot" }
      : kind === "type" ? { type: "type", text: rest }
      : { type: kind, command: rest };
    const r = await executePcAction(stateDir, action, { actor: "GUS-cloud" });
    outcome = { ok: r.ok, result: [r.reason, r.stdout, r.stderr, r.screenshot_path].filter(Boolean).join("\n").slice(0, 8000) };
  }
  const jwt2 = (await post("/auth/refresh", { deviceId, deviceCredential: credential })).data?.jwt ?? jwt;
  await post(`/api/relay/tasks/${encodeURIComponent(task.id)}/result`, outcome, jwt2);
  show(`Cloud task ${task.id}: ${outcome.ok ? "done" : "parked/failed"} — ${outcome.result.slice(0, 300)}`);
  return "ran";
}

const status = pcShieldStatus(stateDir);
if (status.reminder) console.log(status.reminder);
switch (cmd) {
  case "status": show({ indicator: status.indicator, cfg: status.cfg, elevation_active: status.elevation_active }); break;
  case "set-mode": {
    const mode = args[0];
    if (mode === "admin") {
      const elevation = args[1] || "persistent";
      console.log(`⚠ Admin = terminal + administrative tasks, elevation ${elevation}. Shield still blocks malicious patterns; destructive still asks; every action receipted; one-click downgrade + kill switch always available.`);
      const phrase = await ask(`Type exactly "${ADMIN_CEREMONY_PHRASE}" to confirm on this PC: `);
      show(setPcShieldMode(stateDir, "admin", { elevation, ceremonyPhrase: phrase, localCeremony: true }));
    } else show(setPcShieldMode(stateDir, mode, {}));
    break;
  }
  case "approve-all": {
    if (args[0] === "on") {
      const phrase = await ask(`Type exactly "${APPROVE_ALL_CEREMONY_PHRASE}" to confirm on this PC: `);
      show(setApproveAll(stateDir, true, { ceremonyPhrase: phrase, localCeremony: true, includesDestructive: args.includes("--destructive") }));
    } else show(setApproveAll(stateDir, false));
    break;
  }
  case "approve-always": show(setApproveAlways(stateDir, args[0], args[1] === "on")); break;
  case "kill": show(pcKillSwitch(stateDir, args[0] === "on")); break;
  case "run": {
    const command = args.filter((a) => !a.startsWith("--")).join(" ");
    show(await executePcAction(stateDir,
      { type: args.includes("--admin") ? "shell-admin" : "shell", command },
      { approved: args.includes("--approved"), secondConfirmed: args.includes("--second") }));
    break;
  }
  case "screenshot": show(await executePcAction(stateDir, { type: "screenshot" })); break;
  case "click": show(await executePcAction(stateDir, { type: "click", x: Number(args[0]), y: Number(args[1]) })); break;
  case "type": show(await executePcAction(stateDir, { type: "type", text: args.join(" ") })); break;
  case "poll": await cloudTick(); break;
  case "serve": {
    console.log(`${status.indicator} — polling cloud queue every 15s. Ctrl-C stops; kill switch: node gus-pc.mjs kill on`);
    for (;;) { await cloudTick().catch((e) => console.log("poll error", String(e))); await new Promise((r) => setTimeout(r, 15_000)); }
  }
  default:
    show("Usage: status | set-mode <locked|standard|permissive|admin [15m|60m|8h|24h|7d|persistent]> | approve-all on [--destructive]|off | approve-always <type> on|off | kill on|off | run \"<cmd>\" [--admin] [--approved] [--second] | screenshot | click x y | type \"<text>\" | poll | serve");
}
