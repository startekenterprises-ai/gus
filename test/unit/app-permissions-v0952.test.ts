/**
 * v0.96.1: App permissions — Mail/Messages/Notes Off / Read only /
 * Read and interact, mirroring Muse's File system access > App
 * permissions. Default Off, persisted in policy.json
 * (mac.appPermissions), enforced in the policy classifier.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  PolicyStore, DEFAULT_POLICY, parseAppPermissions, appPermissionTarget,
} from "../../packages/control-plane/src/policy.js";

const read = (p: string) => readFileSync(p, "utf8");

function storeWith(perms: unknown): PolicyStore {
  const dir = mkdtempSync(join(tmpdir(), "gus-appperm-"));
  const path = join(dir, "policy.json");
  writeFileSync(path, JSON.stringify({ ...DEFAULT_POLICY, mac: { workDirs: ["/work"], shellAllowlist: [], appPermissions: perms } }));
  return new PolicyStore(path);
}

test("defaults are off, share forced false while messages off", () => {
  assert.deepEqual(parseAppPermissions(undefined), { mail: "off", messages: "off", notes: "off", shareNewMessages: false });
  assert.equal(parseAppPermissions({ messages: "off", shareNewMessages: true }).shareNewMessages, false);
  assert.equal(parseAppPermissions({ messages: "bogus" }).messages, "off");
  assert.equal(parseAppPermissions({ messages: "read", shareNewMessages: true }).shareNewMessages, true);
});

test("off denies app tools and opening the app", () => {
  const store = storeWith({ mail: "off", messages: "off", notes: "off", shareNewMessages: false });
  assert.equal(store.classify({ tool: "imessage_send", declaredClass: "external-send", args: {} }).action, "deny");
  assert.equal(store.classify({ tool: "mac.open_app", declaredClass: "write", args: { app: "Messages" } }).action, "deny");
  assert.equal(store.classify({ tool: "notes_read", declaredClass: "read", args: {} }).action, "deny");
});

test("read only allows reads, blocks sends/changes", () => {
  const store = storeWith({ mail: "read", messages: "read", notes: "read", shareNewMessages: false });
  assert.notEqual(store.classify({ tool: "notes_read", declaredClass: "read", args: {} }).action, "deny");
  assert.equal(store.classify({ tool: "imessage_send", declaredClass: "external-send", args: {} }).action, "deny");
  assert.equal(store.classify({ tool: "mac.open_app", declaredClass: "write", args: { app: "Mail.app" } }).action, "allow");
});

test("interact falls through to normal approval, gmail untouched", () => {
  const store = storeWith({ mail: "off", messages: "interact", notes: "off", shareNewMessages: true });
  assert.equal(store.classify({ tool: "imessage_send", declaredClass: "external-send", args: {} }).action, "needs-approval");
  assert.equal(appPermissionTarget("gmail_send", {}), null);
});

test("writeAppPermissions persists and reloads", () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-appperm-"));
  const store = new PolicyStore(join(dir, "policy.json"));
  store.writeAppPermissions({ mail: "read", messages: "interact", notes: "off", shareNewMessages: true });
  assert.deepEqual(store.load().mac.appPermissions, { mail: "read", messages: "interact", notes: "off", shareNewMessages: true });
});

test("surfaces pin the rows, endpoint, help, honest status", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift");
  for (const t of ["App permissions", "Mail.app", "Messages.app", "Notes.app", "Read only", "Read and interact", "Share new messages with GUS", "not connected yet"]) {
    assert.ok(mac.includes(t), t);
  }
  assert.ok(read("packages/panel/src/server.ts").includes("/api/app-permissions"));
  assert.ok(read("packages/panel/src/help.ts").includes('id: "app-permissions"'));
  assert.ok(read("apps/ios/App/SettingsView.swift").includes("App permissions (Mail, Messages, Notes"));
});

test("version spots read 0.96.1", () => {
  assert.ok(read("package.json").includes('"version": "0.96.1"'));
  assert.ok(read("packages/shared/src/version.ts").includes("0.96.1"));
  assert.equal(read("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.96.1;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.96.1"').length - 1, 2);
});
