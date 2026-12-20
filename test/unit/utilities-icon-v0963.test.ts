/**
 * v0.96.4: bigger gold-G icon (+9%, thin gunmetal edge, prior art
 * restorable) + Easter-egg utilities (keep-awake/jiggler,
 * type-into-console) — approval-parked, secret-guarded, receipted.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync, mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { PolicyStore } from "../../packages/control-plane/src/policy.js";
import {
  UtilitiesService, looksCredentialLike, isUtilityTool,
  type UtilitiesTransport,
} from "../../packages/control-plane/src/utilities.js";

const read = (p: string) => readFileSync(p, "utf8");

test("version spots read 0.96.4", () => {
  assert.ok(read("package.json").includes('"version": "0.96.4"'));
  assert.ok(read("packages/shared/src/version.ts").includes("0.96.4"));
  assert.equal(read("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.96.4;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.96.4"').length - 1, 2);
});

test("icon: prior art restorable, watch catalog fully assigned", () => {
  assert.ok(existsSync("apps/ios/IconMasters-pre-v0963/AppIcon-1024.png.b64"));
  assert.ok(existsSync("apps/ios/IconMasters-pre-v0963/MacAppIcon-1024.png.b64"));
  const watch = JSON.parse(read("apps/ios/Watch/Assets.xcassets/AppIcon.appiconset/Contents.json"));
  const assigned = watch.images.filter((i: { role?: string }) => i.role);
  assert.ok(assigned.length >= 15, "watch icon entries keep role assignments");
  for (const img of watch.images) {
    assert.ok(img.filename && img.size && img.scale, "every watch entry assigned size/scale/filename");
    assert.ok(existsSync(`apps/ios/WatchIconMasters/${img.filename}.b64`), `master for ${img.filename}`);
  }
  // New master differs from the backed-up prior art (the zoom landed).
  assert.notEqual(
    read("apps/ios/App/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png.b64"),
    read("apps/ios/IconMasters-pre-v0963/AppIcon-1024.png.b64"));
});

test("utilities park for approval; status reads free", () => {
  const store = new PolicyStore(join(mkdtempSync(join(tmpdir(), "gus-util-")), "policy.json"));
  assert.equal(store.classify({ tool: "keep_awake", declaredClass: "write", args: { minutes: 30 } }).action, "needs-approval");
  assert.equal(store.classify({ tool: "keep_awake", declaredClass: "write", args: { action: "status" } }).action, "allow");
  assert.equal(store.classify({ tool: "type_text", declaredClass: "write", args: { text: "hi" } }).action, "needs-approval");
  assert.ok(isUtilityTool("keep_awake") && isUtilityTool("type_text"));
});

function fakeTransport(over: Partial<UtilitiesTransport> = {}) {
  const calls: string[] = [];
  const transport: UtilitiesTransport = {
    keepAwakeStart: async (m, j) => { calls.push(`start:${m}:${j}`); return { active: true, jiggle: j, endsAt: Date.now() + m * 60000, detail: "on" }; },
    keepAwakeStop: async () => { calls.push("stop"); return { active: false, jiggle: false, detail: "off" }; },
    keepAwakeStatus: async () => ({ active: false, jiggle: false, detail: "off" }),
    typeText: async (t) => { calls.push(`type:${t}`); return `typed ${t.length} chars`; },
    frontApp: async () => "VMware Fusion",
    clipboardText: async () => "clipboard hello",
    ...over,
  };
  return { transport, calls };
}

function service(over: Partial<UtilitiesTransport> = {}, vaultNames: string[] = []) {
  const { transport, calls } = fakeTransport(over);
  const dir = mkdtempSync(join(tmpdir(), "gus-util-"));
  const svc = new UtilitiesService(transport, {
    receiptsPath: join(dir, "utilities-receipts.jsonl"),
    vault: { findValuesIn: () => vaultNames },
    countdownMs: 0,
  });
  return { svc, calls };
}

test("keep_awake start/stop receipted, minutes clamped", async () => {
  const { svc, calls } = service();
  const r = await svc.execute("j1", "keep_awake", { minutes: 99999, jiggle: true }, "appr-1");
  assert.ok(r.ok && r.summary.includes("1440 minute"));
  assert.deepEqual(calls, ["start:1440:true"]);
  const stop = await svc.execute("j1", "keep_awake", { action: "stop" });
  assert.ok(stop.ok);
  assert.equal(svc.receipts().length, 2);
});

test("type_text types after guard, receipt hash-only", async () => {
  const { svc, calls } = service();
  const r = await svc.execute("j1", "type_text", { text: "echo hello console" }, "appr-2");
  assert.ok(r.ok && r.summary.includes("VMware Fusion"));
  assert.deepEqual(calls, ["type:echo hello console"]);
  const [receipt] = svc.receipts();
  assert.equal(receipt.textLength, 18);
  assert.ok(receipt.textHash && !JSON.stringify(receipt).includes("echo hello"));
});

test("type_text clipboard source", async () => {
  const { svc, calls } = service();
  const r = await svc.execute("j1", "type_text", { source: "clipboard" });
  assert.ok(r.ok);
  assert.deepEqual(calls, ["type:clipboard hello"]);
});

test("credential-looking text needs extra confirm, never silent", async () => {
  assert.ok(looksCredentialLike("password: hunter2hunter2"));
  assert.ok(looksCredentialLike("AbC123xYz9QwErTyUiOp4567"));
  assert.ok(!looksCredentialLike("echo hello world this is fine"));
  const { svc, calls } = service();
  const refused = await svc.execute("j1", "type_text", { text: "password: hunter2hunter2" });
  assert.ok(!refused.ok && refused.summary.includes("credentialConfirmed"));
  assert.deepEqual(calls, []);
  const ok = await svc.execute("j1", "type_text", { text: "password: hunter2hunter2", credentialConfirmed: true });
  assert.ok(ok.ok);
});

test("vault secrets refused outright", async () => {
  const { svc, calls } = service({}, ["github-token"]);
  const r = await svc.execute("j1", "type_text", { text: "anything", credentialConfirmed: true });
  assert.ok(!r.ok && r.summary.includes("vault"));
  assert.deepEqual(calls, []);
});

test("surfaces: helper assertion, settings, help, providers", () => {
  const helper = read("hosts/mac-app/Sources/GusMacHost/KeepAwake.swift");
  assert.ok(helper.includes("IOPMAssertionCreateWithName"));
  assert.ok(helper.includes("PreventUserIdleDisplaySleep"));
  assert.ok(helper.includes("IOPMAssertionRelease"));
  assert.ok(read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift").includes("SettingsUtilitiesView"));
  assert.ok(read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift").includes("mouse jiggler"));
  assert.ok(read("packages/panel/src/help.ts").includes('id: "utilities"'));
  assert.ok(read("packages/control-plane/src/providers.ts").includes("keep_awake"));
  assert.ok(read("apps/ios/App/SettingsView.swift").includes("Utilities (keep-awake"));
});
