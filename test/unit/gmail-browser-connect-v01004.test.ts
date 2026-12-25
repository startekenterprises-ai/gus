/**
 * v0.100.13 Gmail browser connect (Glenn): Add an account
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
  GmailOAuthFlow, describeTokenExchangeError, exchangeGmailCode,
  gmailAuthUrl, parseOAuthCallback, pkcePair,
  validateOAuthClientSecret,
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
  assert.ok(model.includes("NSWorkspace.shared.open(url, configuration:"));
  assert.ok(model.includes("accounts.google.com"));
  assert.ok(model.includes("gmailConnectError"));
  assert.ok(model.includes("gmailPollOAuth"));
});

test("asterisk secret refused before save (Glenn field test)", () => {
  const bad = validateOAuthClientSecret("****************wxyz");
  assert.ok(bad && bad.includes("asterisks") && bad.includes("copy icon"));
  assert.ok(validateOAuthClientSecret("short")!.includes("too short"));
  assert.ok(validateOAuthClientSecret("has spaces in it here ok")!.includes("spaces"));
  assert.equal(validateOAuthClientSecret("GOCSPX-0123456789abcdefghij"), null);
});

test("invalid_client surfaces exact fix, receipted via onError", async () => {
  const detail = describeTokenExchangeError(401, "invalid_client");
  assert.ok(detail.includes("invalid_client"));
  assert.ok(detail.includes("copy icon"));
  assert.ok(detail.includes("asterisks"));
  const fetchImpl = async () => ({ ok: false, status: 401,
    json: async () => ({ error: "invalid_client" }) });
  await assert.rejects(exchangeGmailCode({
    code: "c", verifier: "v", redirectUri: "http://127.0.0.1:1/callback",
    clientId: "cid", clientSecret: "****", fetchImpl,
  }), /copy icon/);
  // Flow: failure detail kept on flow + onError receipt hook.
  let receipted = "";
  const flow = new GmailOAuthFlow({
    clientId: "cid", clientSecret: "****", fetchImpl,
    onConnected: async () => "never",
    onError: (d) => { receipted = d; },
  });
  const u = new URL(await flow.start());
  const cb = await fetch(
    `${u.searchParams.get("redirect_uri")}?code=abc&state=${u.searchParams.get("state")}`);
  assert.equal(cb.status, 502);
  assert.equal(flow.state, "error");
  assert.ok(flow.detail.includes("invalid_client"));
  assert.equal(receipted, flow.detail);
  assert.ok(!flow.detail.includes("****"));
});

test("wiring pins: validation + receipt + pane error + copy icon", () => {
  const main = read("packages/control-plane/src/main.ts");
  assert.ok(main.includes("validateOAuthClientSecret"));
  assert.ok(main.includes("connect-browser-failed"));
  const mac = read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift");
  assert.ok(mac.includes("gmailConnectError"));
  assert.ok(mac.includes("copy icon"));
  assert.ok(mac.includes("masked asterisks"));
});
