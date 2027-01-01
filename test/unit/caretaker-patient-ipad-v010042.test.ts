/** v0.100.46/build 121: patient iPad pairing demo.
 * Family admin mints deviceId+credential on web; paste
 * once in Settings Cloud account; /auth/refresh proves
 * it, JWT claims set patient identity, Keychain stores
 * credential. No Google on Mom's iPad. Check-in date
 * reads createdAt; wants-contact alert honest queued. */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const cloud = read("apps/ios/App/CloudIdentity.swift");
test("pairing: refresh, claims, keychain, no google", () => {
  assert.ok(cloud.includes("func pairPatientDevice("));
  assert.ok(cloud.includes('Self.backendBase + "/auth/refresh"'));
  assert.ok(cloud.includes('"deviceCredential": credential'));
  assert.ok(cloud.includes('jwtClaim(reply.jwt, "role")'));
  assert.ok(cloud.includes('email: "Patient iPad"'));
  assert.ok(cloud.includes('Text("Patient iPad pairing")'));
  assert.ok(cloud.includes('SecureField("Device credential"'));
  assert.ok(cloud.includes("no Google password on this iPad"));
  assert.ok(cloud.includes("pairing was refused"));
});
test("history date + honest alert", () => {
  assert.ok(cloud.includes('plainString(row["createdAt"])'));
  assert.ok(cloud.includes('plainString(row["alertStatus"])'));
  assert.ok(cloud.includes("no text was sent"));
});
test("version 0.100.46 build 121 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.54"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.54;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 131;").length - 1, 8);
});
test("patientPairing inside CloudIdentityView struct (archive fix)", () => {
  const start = cloud.indexOf("struct CloudIdentityView");
  const pair = cloud.indexOf("private var patientPairing");
  const family = cloud.indexOf("struct FamilyCheckInsView");
  assert.ok(start >= 0 && pair > start && family > pair);
  assert.ok(cloud.slice(pair, family).includes("\n}\n"));
});
