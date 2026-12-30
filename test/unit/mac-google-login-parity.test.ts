/**
 * Mac Google login parity (v0.100.43 prep; no version bump in
 * this change): the web login at id.startekenterprises.com is
 * live and the iPhone signs in against the same account, but
 * the service has no app-redirect callback for the Mac bundle,
 * so the Mac cannot complete the sign-in in-app yet. The pins
 * hold the honest shape: "Continue with Google" on the Mac
 * login screen and in Settings → Devices & identity opens the
 * live login page in the default browser, says plainly that
 * the web sign-in does not yet link a session to this Mac app
 * (Mac session linking is next), shows the locally stored
 * cloud-account status if present with role/tenant left blank
 * until linked, offers a paste-free re-check, and never
 * invents a synthetic account, embeds an OAuth client id,
 * stores a credential, or lifts the local launch gate.
 * Apple/SSO stay disabled. iOS and the backend are untouched.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const cloud = read("hosts/mac-app/Sources/GusApp/CloudIdentity.swift");
const login = read("hosts/mac-app/Sources/GusApp/LoginView.swift");
const settings = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
const desktop = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");

test("google opens the live web login in the default browser", () => {
  assert.ok(cloud.includes(
    'static let loginURLString = "https://id.startekenterprises.com/login"'));
  assert.ok(cloud.includes("NSWorkspace.shared.open(url)"));
  assert.ok(cloud.includes('Text("Continue with Google")'));
  // A failed browser open is said out loud, never implied away.
  assert.ok(cloud.includes("Could not open your browser"));
  assert.ok(cloud.includes("Nothing was changed"));
});

test("honest words: web sign-in is not a linked Mac session", () => {
  for (const words of [
    "sign in on web/iPhone with the same Google account",
    "does not yet link a session to this Mac app",
    "Mac session linking is next",
    "Not linked on this Mac yet",
    "no synthetic/demo account is shown as yours",
    "Nothing to paste",
  ]) {
    assert.ok(cloud.includes(words), words);
  }
  // No stale claim that Google is unconfigured, on either Mac
  // surface that used to say it.
  assert.ok(!login.includes("Google, Apple, and SSO sign-in aren't configured"));
  assert.ok(login.includes("Apple and SSO sign-in aren't configured in this build yet."));
  assert.ok(settings.includes("Google sign-in is live on the web at id.startekenterprises.com"));
});

test("status is locally stored display fields only, role/tenant honest", () => {
  for (const key of [
    "gus.cloudIdentity.email",
    "gus.cloudIdentity.displayName",
    "gus.cloudIdentity.role",
    "gus.cloudIdentity.tenant",
  ]) {
    assert.ok(cloud.includes(key), key);
  }
  assert.ok(cloud.includes("— not known on this Mac yet"));
  assert.ok(cloud.includes('SettingsRow(title: "Role"'));
  assert.ok(cloud.includes('SettingsRow(title: "Tenant"'));
  // Blank reads as absent; role/tenant alone never imply linked.
  assert.ok(cloud.includes("var isLinked: Bool { email != nil }"));
  // Paste-free re-check re-reads local status only.
  assert.ok(cloud.includes('Button("Check again")'));
  assert.ok(cloud.includes("cannot see your browser's session"));
});

test("no fake in-app flow: no client id, credential, or auth session", () => {
  // The iOS OAuth client id and its reversed scheme belong to
  // the iOS bundle; embedding either here would invite a flow
  // that cannot complete on the Mac.
  assert.ok(!cloud.includes("721303561877"));
  assert.ok(!cloud.includes("apps.googleusercontent.com"));
  assert.ok(!cloud.includes("ASWebAuthenticationSession("));
  assert.ok(!/idToken|accessToken|refreshToken|clientSecret/.test(cloud));
  assert.ok(!cloud.includes("cloudIdentity.token"));
  // The browser handoff never lifts the local launch gate:
  // the gate readout and its conditions are untouched, and
  // the cloud block calls no local login.
  assert.ok(desktop.includes('return s.provider == "local-password" && !s.signedIn'));
  assert.ok(!cloud.includes("loginContinueOnThisMac"));
  assert.ok(!cloud.includes("/api/identity/login"));
});

test("both Mac surfaces share the one block; apple/sso stay disabled", () => {
  assert.ok(login.includes("CloudIdentityStatusView(compact: true)"));
  assert.ok(settings.includes("CloudIdentityStatusView(compact: false)"));
  assert.ok(login.includes('ForEach(["Apple", "Enterprise SSO"], id: \\.self)'));
  assert.ok(!login.includes('ForEach(["Google", "Apple", "Enterprise SSO"]'));
  // The taller login screen scrolls instead of clipping its
  // sign-in buttons in a short window.
  assert.ok(login.includes("ScrollView {"));
});
