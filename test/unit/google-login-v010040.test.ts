/**
 * v0.100.46 prep: iOS Google cloud identity — direct
 * Google OAuth (iOS client, PKCE S256, no secret) via
 * ASWebAuthenticationSession, id_token to the identity
 * backend, device credential + JWT in Keychain, refresh,
 * role/tenant/email in Login + Settings, honest board
 * status (JWT ready, Portal does not accept it yet),
 * Watch follows with role/tenant words only.
 * No version bump in prep.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const cloud = read("apps/ios/App/CloudIdentity.swift");
const login = read("apps/ios/App/LoginView.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const board = read("apps/ios/App/BoardView.swift");
const snapshot = read("apps/ios/WatchShared/WatchSnapshot.swift");
const builder = read("apps/ios/App/WatchSnapshotBuilder.swift");
const watchRoot = read("apps/ios/Watch/WatchRootView.swift");
const plist = read("apps/ios/Info.plist");

test("google oauth: iOS client, PKCE S256, reversed scheme, no secret", () => {
  assert.ok(cloud.includes(
    "721303561877-s8gv1fprbemrs92d8t3rs3bi2nnb0rgo.apps.googleusercontent.com"));
  assert.ok(cloud.includes(
    "com.googleusercontent.apps.721303561877-s8gv1fprbemrs92d8t3rs3bi2nnb0rgo"));
  assert.ok(plist.includes(
    "com.googleusercontent.apps.721303561877-s8gv1fprbemrs92d8t3rs3bi2nnb0rgo"));
  assert.ok(cloud.includes("ASWebAuthenticationSession"));
  assert.ok(cloud.includes("presentationContextProvider"));
  assert.ok(cloud.includes("ASWebAuthenticationPresentationContextProviding"));
  assert.ok(cloud.includes('"code_challenge_method", value: "S256"'));
  assert.ok(cloud.includes("SHA256.hash"));
  assert.ok(cloud.includes("SecRandomCopyBytes"));
  assert.ok(cloud.includes("https://oauth2.googleapis.com/token"));
  assert.ok(cloud.includes('"grant_type": "authorization_code"'));
  assert.ok(!cloud.includes("client_secret"));
  assert.ok(cloud.includes('value("state") == state'));
});

test("backend exchange, keychain storage, refresh, me", () => {
  assert.ok(cloud.includes("https://id.startekenterprises.com"));
  assert.ok(cloud.includes('"/auth/google/ios"'));
  assert.ok(cloud.includes('"idToken": idToken'));
  assert.ok(cloud.includes('"deviceName": UIDevice.current.name'));
  assert.ok(cloud.includes('"/auth/refresh"'));
  assert.ok(cloud.includes('"deviceCredential": credential'));
  assert.ok(cloud.includes('"/api/me"'));
  assert.ok(cloud.includes('"Bearer \\(bearer)"'));
  // Existing Keychain helper, three separate entries.
  assert.ok(cloud.includes('Keychain.write(Keys.deviceCredential'));
  assert.ok(cloud.includes('Keychain.write(Keys.jwt'));
  assert.ok(cloud.includes('Keychain.write(Keys.identity'));
  assert.ok(cloud.includes("gus.cloud.deviceCredential"));
  // Flexible id decoding (string or number).
  assert.ok(cloud.includes("FlexibleString"));
  // Sign-out is cloud-only and reversible.
  assert.ok(cloud.includes("func signOutCloudIdentity()"));
  assert.ok(cloud.includes("Sign out cloud identity"));
  assert.ok(cloud.includes("separate from signing out of your core"));
});

test("login enables google, apple/sso stay disabled honest", () => {
  assert.ok(login.includes("CloudIdentityView()"));
  assert.ok(login.includes('["Apple", "Enterprise SSO"]'));
  assert.ok(login.includes(
    "Apple and enterprise SSO sign-in aren't configured in this build."));
  assert.ok(!login.includes('["Google", "Apple", "Enterprise SSO"]'));
  assert.ok(cloud.includes('"Continue with Google"'));
  assert.ok(cloud.includes("identity.summaryLine"));
});

test("settings cloud account section, separate from core sign out", () => {
  assert.ok(settings.includes('Text("Cloud account")'));
  assert.ok(settings.includes("CloudIdentityView(showFamilyCheckIns: true)"));
  assert.ok(settings.includes("Separate from your core sign-in below"));
  assert.ok(settings.includes("Task { await model.signOut() }"));
});

test("board: Google sign-in carries data, pasted token removed v0.100.58", () => {
  assert.ok(board.includes("cloudBoardSection"));
  assert.ok(board.includes("Board access rides your Google sign-in"));
  assert.ok(!board.includes("Portal doesn't accept it yet"));
  assert.ok(!board.includes("still uses your pasted Portal token"));
  assert.ok(!board.includes("BoardSettings.token"));
  assert.ok(!board.includes("Google sign-in replaces this"));
  // No claim board data flows via JWT.
  assert.ok(!board.includes("board data via JWT works"));
});

test("watch follows phone: role/tenant only, no credential", () => {
  assert.ok(snapshot.includes("let cloudRole: String?"));
  assert.ok(snapshot.includes("let cloudTenantId: String?"));
  assert.ok(snapshot.includes("decodeIfPresent(String.self, forKey: .cloudRole)"));
  assert.ok(builder.includes(
    "cloudRole: CloudIdentityStore.shared.identity?.role"));
  assert.ok(builder.includes(
    "cloudTenantId: CloudIdentityStore.shared.identity?.tenantId"));
  assert.ok(watchRoot.includes("snapshot.cloudRole"));
  for (const src of [snapshot, builder, watchRoot]) {
    assert.ok(!src.includes("deviceCredential"));
    assert.ok(!src.includes("gus.cloud.jwt"));
  }
});

test("wellness skin line for caretaker/trainer, synthetic note", () => {
  assert.ok(cloud.includes("wellnessSkinLine"));
  assert.ok(cloud.includes('personaID == "caretaker"'));
  assert.ok(cloud.includes('personaID == "personal-trainer"'));
  assert.ok(cloud.includes("Wellness skin: AI Caretaker"));
  assert.ok(cloud.includes("Wellness skin: Personal Trainer"));
  assert.ok(cloud.includes("Synthetic/demo data only"));
});

test("version parity (bumped since prep)", () => {
  assert.ok(read("package.json").includes('"version": "0.100.58"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.58;").length - 1, 8);
});
