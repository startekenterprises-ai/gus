/** v0.100.46/build 121: Mac device-code linking + cloud
 * chat history. Backend chat tenant+user scoped, caps;
 * Mac approves via /device, credential Keychain only. */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const mac = read("hosts/mac-app/Sources/GusApp/CloudIdentity.swift");
test("mac device-code link + chat history", () => {
  assert.ok(mac.includes('"/auth/device/start"'));
  assert.ok(mac.includes('"/auth/device/poll"'));
  assert.ok(mac.includes("id.startekenterprises.com/device"));
  assert.ok(mac.includes("MacBoardKeychain.write(credentialKeychain"));
  assert.ok(mac.includes('"/api/chat/conversations"'));
  assert.ok(mac.includes("local-only chats never upload"));
  assert.ok(mac.includes("5MB cap"));
});
test("version 0.100.46 build 121 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.48"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.48;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 125;").length - 1, 8);
});
