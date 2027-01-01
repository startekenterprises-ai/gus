import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  CREW_PAIR_CONTRACT, CREW_PAIR_REFRESH_REMINDER_DAYS,
  parseCrewPairPaste, extractMintedKey, redeemCrewPair, keysHealth,
} from "../../packages/control-plane/src/crew-pair.js";

const read = (p: string) => readFileSync(p, "utf8");
const CODE = "abc12345XYZ";
const KEY = "minted-key-value-123";

test("version 0.100.46 build 123 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.52"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.52"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.52;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 129;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.52"').length - 1, 2);
});

test("contract paths are the exact Portal contract", () => {
  assert.deepEqual(CREW_PAIR_CONTRACT, {
    redeemPath: "/pair/redeem",
    connectTestPath: "/connect/test",
    helloPath: "/pair/hello",
    dispatchPath: "/dispatch",
    ackPath: "/ack_dispatch",
    replyPath: "/reply_dispatch",
    donePath: "/done_dispatch",
  });
  assert.equal(CREW_PAIR_REFRESH_REMINDER_DAYS, 30);
  const board = read("packages/control-plane/src/board.ts");
  for (const p of ['"/connect/test"', '"/pair/hello"', '"/dispatch"',
    '"/ack_dispatch"', '"/reply_dispatch"', '"/done_dispatch"'])
    assert.ok(board.includes(p), p);
  assert.ok(board.includes("{ dispatch_id: id }"));
  assert.ok(board.includes("{ dispatch_id: id, text }"));
  assert.ok(!board.includes('"/dispatch_ack"'));
});

test("paste parsing: bare, labelled, masked refused", () => {
  assert.equal(parseCrewPairPaste(CODE), CODE);
  assert.equal(parseCrewPairPaste(`Invite code: ${CODE}\nvalid 15 min`), CODE);
  assert.equal(parseCrewPairPaste("********"), null);
  assert.equal(parseCrewPairPaste("hello there friend"), null);
  assert.equal(parseCrewPairPaste(""), null);
});

test("full redeem: exact requests, vault, receipt, no echo", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-cp-"));
  const saved: Record<string, string> = {};
  const calls: { url: string; method: string; headers: any; body: any }[] = [];
  const fetchFn = async (url: string, init: any) => {
    const body = init.body ? JSON.parse(init.body) : null;
    calls.push({ url, method: init.method, headers: init.headers, body });
    const reply = (obj: unknown) => new Response(JSON.stringify(obj),
      { status: 200, headers: { "content-type": "application/json" } });
    if (url.endsWith("/api/pair/redeem")) return reply({
      ok: true, invite_id: 9, actor: "GUS", role: "specialist",
      scopes: ["read", "dispatch"], granular_scopes: ["dispatch:ack"],
      allowlist: [36], budget: null, key: KEY,
      expires_at: "2027-12-31T00:00:00Z", tenant: "startek",
      hello_dispatch_id: 1, shield: { verdict: "clean" },
      receipt: { entry_hash: "abc" }, next: [] });
    if (url.endsWith("/api/connect/test")) return reply({ ok: true, actor: "GUS" });
    if (url.endsWith("/api/pair/hello")) return reply({ ok: true });
    if (url.endsWith("/api/dispatch")) return reply({ items: [{ id: 1, title: "hello" }] });
    return reply({ ok: true });
  };
  const r = await redeemCrewPair(`Invite code: ${CODE}`, {
    stateDir: dir, version: "0.100.46",
    vaultAdd: (n, v) => { saved[n] = v; },
    fetchFn: fetchFn as never,
  });
  assert.equal(r.ok, true, r.detail);
  assert.equal(saved["startek-portal-token"], KEY);
  assert.deepEqual(calls.map((c) => `${c.method} ${c.url}`), [
    "POST https://portal.startekenterprises.com/api/pair/redeem",
    "GET https://portal.startekenterprises.com/api/connect/test",
    "POST https://portal.startekenterprises.com/api/pair/hello",
    "GET https://portal.startekenterprises.com/api/dispatch",
    "POST https://portal.startekenterprises.com/api/ack_dispatch",
    "POST https://portal.startekenterprises.com/api/reply_dispatch",
    "POST https://portal.startekenterprises.com/api/done_dispatch",
  ]);
  // Redeem: named UA, no auth, exact body shape.
  assert.ok(calls[0].headers["user-agent"].includes("StarTek-Portal-Agent/1.0"));
  assert.equal(calls[0].headers.authorization, undefined);
  assert.deepEqual(calls[0].body, { code: CODE, agent_card: {
    name: "GUS", provider: "GUS", capabilities: [], tools: [] } });
  // Every later call carries the minted key as Bearer + named UA.
  for (const c of calls.slice(1)) {
    assert.equal(c.headers.authorization, `Bearer ${KEY}`);
    assert.ok(c.headers["user-agent"].includes("StarTek-Portal-Agent/1.0"));
  }
  assert.deepEqual(calls[2].body.capabilities, []);
  assert.ok(typeof calls[2].body.doing === "string" && calls[2].body.doing.length > 0);
  assert.deepEqual(calls[4].body, { dispatch_id: 1 });
  assert.equal(calls[5].body.dispatch_id, 1);
  assert.ok(calls[5].body.text.includes("GUS"));
  assert.deepEqual(calls[6].body, { dispatch_id: 1 });
  // Receipt: actor/scopes/expiry/hello only, never code or key.
  assert.match(r.detail, /Actor GUS \(specialist\)/);
  assert.match(r.detail, /expires 2027-12-31/);
  assert.match(r.detail, /hello dispatch 1/);
  assert.match(r.detail, /connect test passed; hello posted; dispatch 1 acked, replied and done/);
  assert.ok(!r.detail.includes(KEY));
  assert.ok(!r.detail.includes(CODE));
  const meta = readFileSync(join(dir, "crew-pair.json"), "utf8");
  assert.ok(!meta.includes(KEY) && !meta.includes(CODE));
  const health = keysHealth({ stateDir: dir, vaultHas: () => true });
  assert.equal(health[0].present, true);
  assert.equal(health[0].expiresAt, "2027-12-31T00:00:00Z");
  assert.equal(health[0].refreshDue, false);
});

test("partial states are honest when hello chain stalls", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-cp-"));
  const fetchFn = async (url: string) => {
    if (url.endsWith("/api/pair/redeem"))
      return new Response(JSON.stringify({ ok: true, actor: "GUS",
        scopes: ["read"], key: KEY, expires_at: "2027-12-31T00:00:00Z",
        hello_dispatch_id: 5 }), { status: 200 });
    if (url.endsWith("/api/dispatch"))
      return new Response(JSON.stringify({ items: [] }), { status: 200 });
    return new Response("{}", { status: 503 });
  };
  const r = await redeemCrewPair(CODE, {
    stateDir: dir, version: "0.100.46",
    vaultAdd: () => {}, fetchFn: fetchFn as never,
  });
  assert.equal(r.ok, true);
  assert.match(r.detail, /connect test didn't answer yet/);
  assert.match(r.detail, /hello post didn't answer yet/);
  assert.match(r.detail, /hello dispatch 5 not in the dispatch list yet/);
  assert.ok(!r.detail.includes(KEY));
});

test("contract errors: code survives active-key 409 and Shield block", async () => {
  const base = {
    stateDir: mkdtempSync(join(tmpdir(), "gus-cp-")), version: "0.100.46",
    vaultAdd: () => { throw new Error("must not store"); },
  };
  const fail = (status: number, error: string) => (async () =>
    new Response(JSON.stringify({ error }), { status })) as never;
  const active = await redeemCrewPair(CODE, { ...base,
    fetchFn: fail(409, "agent_already_has_active_key_owner_must_revoke_first") });
  assert.match(active.detail, /revoke it first/);
  assert.match(active.detail, /NOT burned/);
  assert.match(active.detail, /same code again/);
  const shield = await redeemCrewPair(CODE, { ...base,
    fetchFn: fail(422, "shield_quarantined") });
  assert.match(shield.detail, /quarantined/);
  assert.match(shield.detail, /NOT burned/);
  const expired = await redeemCrewPair(CODE, { ...base,
    fetchFn: fail(410, "code_expired") });
  assert.match(expired.detail, /expired \(codes live 15 minutes\)/);
  const used = await redeemCrewPair(CODE, { ...base,
    fetchFn: fail(409, "code_already_used") });
  assert.match(used.detail, /already used/);
  const invalid = await redeemCrewPair(CODE, { ...base,
    fetchFn: fail(404, "invalid_code") });
  assert.match(invalid.detail, /doesn't recognize/);
  const required = await redeemCrewPair(CODE, { ...base,
    fetchFn: fail(400, "code_required") });
  assert.match(required.detail, /no code arrived/);
  for (const r of [active, shield, expired, used, invalid, required]) {
    assert.equal(r.ok, false);
    assert.ok(!r.detail.includes(CODE));
  }
});

test("envelope extraction: contract shape and wrappers", () => {
  const m = extractMintedKey({ ok: true, actor: "GUS", role: "specialist",
    scopes: ["read"], granular_scopes: ["read", "dispatch:ack"],
    key: KEY, expires_at: "2027-12-31T00:00:00Z", hello_dispatch_id: 1 });
  assert.equal(m.key, KEY);
  assert.equal(m.role, "specialist");
  assert.deepEqual(m.scopes, ["read", "dispatch:ack"]);
  assert.equal(m.helloDispatchId, "1");
  assert.equal(extractMintedKey({ data: { token: "tok-value-123" } }).key, "tok-value-123");
  assert.equal(extractMintedKey({ ok: true }).key, null);
});

test("keys health: refresh FYI 30 days before expiry", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-cp-"));
  const fetchFn = async (url: string) => url.endsWith("/api/pair/redeem")
    ? new Response(JSON.stringify({ ok: true, actor: "GUS", scopes: ["read"],
        key: KEY, expires_at: "2027-01-20T00:00:00Z" }), { status: 200 })
    : new Response(JSON.stringify({ items: [] }), { status: 200 });
  await redeemCrewPair(CODE, { stateDir: dir, version: "0.100.46",
    vaultAdd: () => {}, fetchFn: fetchFn as never,
    now: () => new Date("2026-12-31T00:00:00Z") });
  const soon = keysHealth({ stateDir: dir, vaultHas: () => true,
    now: new Date("2026-12-31T00:00:00Z") });
  assert.equal(soon[0].refreshDue, true);
  assert.match(soon[0].detail, /Refresh FYI due/);
  assert.match(soon[0].detail, /30 days before expiry, yearly otherwise/);
  const unpaired = keysHealth({ stateDir: mkdtempSync(join(tmpdir(), "gus-cp-")),
    vaultHas: () => false });
  assert.match(unpaired[0].detail, /key days to 365/);
});

test("surfaces: panel routes operator-only, Mac paste, 365/30-day wording, iOS parity", () => {
  const server = read("packages/panel/src/server.ts");
  assert.ok(server.includes('"/api/crew-pair/redeem"'));
  assert.ok(server.includes('"/api/keys-health"'));
  assert.ok(!server.includes('path === "/api/crew-pair/redeem") return true'));
  const mac = read("hosts/mac-app/Sources/GusApp/CloudIdentity.swift");
  assert.ok(mac.includes("CrewPairKeysView"));
  assert.ok(mac.includes("Paste Crew Pair invite"));
  assert.ok(mac.includes("Keys & connections"));
  assert.ok(mac.includes("set key days to 365"));
  assert.ok(mac.includes("reminds you 30 days before expiry (yearly FYI otherwise)"));
  assert.ok(mac.indexOf("CrewPairKeysView()") < mac.indexOf("struct CrewPairKeysView"));
  const board = read("hosts/mac-app/Sources/GusApp/BoardView.swift");
  assert.ok(board.includes("oneSignInBannerView"));
  assert.ok(!board.includes("Show web board anyway")); // v0.100.47 auto-show
  assert.ok(board.includes("doesn't accept your Google session yet"));
  const ios = read("apps/ios/App/BoardView.swift");
  assert.ok(ios.includes("Crew Pair (board tools key) pairs on the Mac"));
  assert.ok(ios.includes("365 days when minted"));
  assert.ok(ios.includes("refresh FYI 30 days before expiry"));
});
