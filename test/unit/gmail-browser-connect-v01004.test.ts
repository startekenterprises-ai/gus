/**
 * v0.100.4 Gmail browser connect (Glenn): Add an account
 * pops the browser to Google's account chooser — OAuth
 * authorization-code + PKCE, loopback redirect, refresh
 * token exchanged server-side into the vault. One-time
 * StarTek OAuth client in Advanced; manual paste stays
 * as fallback. Behavior tests with a mocked exchange.
 * NOTE: pin tests do not typecheck Swift.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import {
  GmailOAuthFlow, exchangeGmailCode, gmailAuthUrl,
  parseOAuthCallback, pkcePair,
} from "../../packages/control-plane/src/gmail-oauth.js";

const read = (p: string) => readFileSync(p, "utf8");
const b64url = (b: Buffer) => b.toString("base64")
  .replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");

test("PKCE: challenge is S256 of verifier", () => {
  const { verifier, challenge } = pkcePair("test-verifier-0123456789");
  assert.equal(challenge,
    b64url(createHash("sha256").update(verifier).digest()));
  assert.ok(pkcePair().verifier.length >= 43);
});

test("auth URL: chooser + consent + offline + scopes, no secret", () => {
  const url = gmailAuthUrl({
    clientId: "cid.apps.googleusercontent.com",
    redirectUri: "http://127.0.0.1:54321/callback",
    state: "st", challenge: "ch",
  });
  const u = new URL(url);
  assert.equal(u.origin + u.pathname,
    "https://accounts.google.com/o/oauth2/v2/auth");
  assert.equal(u.searchParams.get("prompt"), "select_account consent");
  assert.equal(u.searchParams.get("access_type"), "offline");
  assert.equal(u.searchParams.get("code_challenge_method"), "S256");
  assert.ok(u.searchParams.get("scope")!.includes("gmail.modify"));
  assert.ok(u.searchParams.get("scope")!.includes("openid email"));
  assert.ok(!url.includes("secret"));
});

test("callback parsing: state enforced, errors plain", () => {
  assert.deepEqual(
    parseOAuthCallback("/callback?code=abc&state=st", "st"),
    { ok: true, code: "abc" });
  assert.equal(parseOAuthCallback("/callback?code=abc&state=xx", "st").ok, false);
  assert.equal(parseOAuthCallback("/callback?state=st", "st").ok, false);
  const denied = parseOAuthCallback("/callback?error=access_denied&state=st", "st");
  assert.ok(!denied.ok && denied.detail.includes("declined"));
});

test("exchange: mocked Google, verifier sent, email read", async () => {
  const calls: { url: string; body?: string }[] = [];
  const fetchImpl = async (url: string, init?: any) => {
    calls.push({ url, body: init?.body });
    if (url.includes("oauth2.googleapis.com/token")) {
      return { ok: true, status: 200, json: async () => ({
        access_token: "at", refresh_token: "rt" }) };
    }
    return { ok: true, status: 200, json: async () => ({
      email: "Glenn@StarTek.example" }) };
  };
  const out = await exchangeGmailCode({
    code: "c", verifier: "v", redirectUri: "http://127.0.0.1:1/callback",
    clientId: "cid", clientSecret: "shh", fetchImpl,
  });
  assert.equal(out.refreshToken, "rt");
  assert.equal(out.email, "glenn@startek.example");
  assert.ok(calls[0].body!.includes("code_verifier=v"));
  assert.ok(calls[0].body!.includes("grant_type=authorization_code"));
});

test("exchange: no refresh token = loud refusal, nothing stored", async () => {
  const fetchImpl = async () => ({ ok: true, status: 200,
    json: async () => ({ access_token: "at" }) });
  await assert.rejects(exchangeGmailCode({
    code: "c", verifier: "v", redirectUri: "http://127.0.0.1:1/callback",
    clientId: "cid", clientSecret: "shh", fetchImpl,
  }), /no refresh token/);
});

test("loopback flow end-to-end with mocked exchange", async () => {
  let connected: any = null;
  const fetchImpl = async (url: string) => url.includes("token")
    ? { ok: true, status: 200, json: async () => ({
        access_token: "at", refresh_token: "rt" }) }
    : { ok: true, status: 200, json: async () => ({
        email: "a@b.example" }) };
  const flow = new GmailOAuthFlow({
    clientId: "cid", clientSecret: "shh", fetchImpl,
    onConnected: async (x) => { connected = x; return "connected a@b.example"; },
  });
  const authUrl = await flow.start();
  const u = new URL(authUrl);
  const redirect = u.searchParams.get("redirect_uri")!;
  assert.ok(redirect.startsWith("http://127.0.0.1:"));
  const cb = await fetch(
    `${redirect}?code=abc&state=${u.searchParams.get("state")}`);
  assert.equal(cb.status, 200);
  assert.equal(flow.state, "done");
  assert.equal(connected.email, "a@b.example");
  assert.ok(!(await cb.text()).includes("rt"));
});

test("wiring pins: routes, vault client, chooser UI, fallback", () => {
  const server = read("packages/panel/src/server.ts");
  assert.ok(server.includes("/api/gmail/oauth/start"));
  assert.ok(server.includes("/api/gmail/oauth/client"));
  const main = read("packages/control-plane/src/main.ts");
  assert.ok(main.includes("GMAIL_OAUTH_CLIENT_SECRET"));
  assert.ok(main.includes("oauthClientConfigured"));
  const mac = read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift");
  assert.ok(mac.includes("choose in browser"));
  assert.ok(mac.includes("Advanced — one-time OAuth client"));
  assert.ok(mac.includes("Advanced — manual paste fallback"));
  const model = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
  assert.ok(model.includes("NSWorkspace.shared.open(url)"));
  assert.ok(model.includes("gmailPollOAuth"));
});
