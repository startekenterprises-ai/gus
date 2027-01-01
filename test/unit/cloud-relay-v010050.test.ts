import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { relayTick, relayStatus, RELAY_STATE_FILE } from "../../packages/control-plane/src/cloud-relay.js";

const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.55 build 132 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.55"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.55"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.55;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 132;").length - 1, 8);
});

test("relay tick: claim, execute, post result; unlinked is idle-safe", async () => {
  const stateDir = mkdtempSync(join(tmpdir(), "gus-relay-"));
  const deps = (fetchFn: typeof fetch) => ({
    stateDir,
    vaultAdd: () => {},
    vaultWith: <T,>(_n: string, fn: (v: string) => T) => fn("device-credential-value"),
    execute: async (text: string) => ({ ok: true, result: `ran: ${text.includes("open notes")}` }),
    fetchFn,
  });
  assert.equal(await relayTick(deps(fetch)), "unlinked");
  assert.equal(relayStatus(deps(fetch)).linked, false);
  writeFileSync(join(stateDir, RELAY_STATE_FILE), JSON.stringify({
    deviceId: "dev1", tenantId: "t1", userId: "u1", role: "startek_admin", linkedAt: 1,
  }));
  const calls: string[] = [];
  const fakeFetch = (async (url: string, init: { body: string }) => {
    calls.push(url);
    const body = url.endsWith("/auth/refresh") ? { jwt: "jwt-value" }
      : url.endsWith("/api/relay/claim") ? { ok: true, task: { id: "task1", text: "open notes" } }
      : { ok: true, status: "done" };
    if (url.includes("/result")) assert.match(init.body, /ran: true/);
    return { status: 200, json: async () => body };
  }) as unknown as typeof fetch;
  assert.equal(await relayTick(deps(fakeFetch)), "ran");
  assert.ok(calls.some((u) => u.endsWith("/api/relay/tasks/task1/result")));
  // state file never carries credential/JWT
  const state = read(join(stateDir, RELAY_STATE_FILE));
  assert.ok(!state.includes("device-credential-value") && !state.includes("jwt-value"));
});

test("relay surfaces: Mac link UI, iPhone send, spine queue words", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/CloudIdentity.swift");
  assert.ok(mac.includes("Cloud relay — tasks from your phone"));
  assert.ok(mac.includes("Accessibility + Screen Recording"));
  const ios = read("apps/ios/App/CloudIdentity.swift");
  assert.ok(ios.includes("Send task to my Mac"));
  assert.ok(ios.includes("/api/relay/tasks"));
  assert.ok(read("apps/ios/App/SettingsView.swift").includes("CloudRelayTaskView()"));
  const main = read("packages/control-plane/src/main.ts");
  assert.ok(main.includes("startCloudRelay(relayDeps())"));
  assert.ok(main.includes("needs-approval"));
});
