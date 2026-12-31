import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  CREW_PAIR_CONTRACT, parseCrewPairPaste, extractMintedKey,
  redeemCrewPair, keysHealth,
} from "../../packages/control-plane/src/crew-pair.js";

const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.45 build 122 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.45"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.45"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.45;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 122;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.45"').length - 1, 2);
});

test("paste parsing: bare, labelled, masked refused", () => {
  assert.equal(parseCrewPairPaste("abc12345XYZ"), "abc12345XYZ");
  assert.equal(parseCrewPairPaste("Invite code: abc12345XYZ\nvalid 15 min"), "abc12345XYZ");
  assert.equal(parseCrewPairPaste("********"), null);
  assert.equal(parseCrewPairPaste("hello there friend"), null);
  assert.equal(parseCrewPairPaste(""), null);
});

test("unverified contract refuses, sends nothing, stores nothing", async () => {
  assert.equal(CREW_PAIR_CONTRACT.redeemPath, null);
  let fetched = false; let stored = false;
  const r = await redeemCrewPair("abc12345XYZ", {
    stateDir: mkdtempSync(join(tmpdir(), "gus-cp-")), version: "0.100.45",
    vaultAdd: () => { stored = true; },
    fetchFn: (async () => { fetched = true; throw new Error("no"); }) as never,
  });
  assert.equal(r.ok, false);
  assert.equal(fetched, false); assert.equal(stored, false);
  assert.match(r.detail, /not burned/);
  assert.ok(!r.detail.includes("abc12345XYZ"));
});

test("redeem flow with a contract: vault, hello, no echo", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-cp-"));
  const saved: Record<string, string> = {};
  const calls: string[] = [];
  const board = {
    me: async () => ({ actor: "GUS", scopes: ["read", "dispatch"] }),
    listDispatch: async () => [{ id: 7, title: "hello" }],
    dispatchAck: async (id: unknown) => { calls.push(`ack${id}`); },
    dispatchReply: async (id: unknown) => { calls.push(`reply${id}`); },
    dispatchDone: async (id: unknown) => { calls.push(`done${id}`); },
  };
  const r = await redeemCrewPair("Invite code: abc12345XYZ", {
    stateDir: dir, version: "0.100.45",
    vaultAdd: (n, v) => { saved[n] = v; },
    contract: { redeemPath: "/crew_pair/redeem", codeField: "code",
      agentCardField: "agent_card", expiryField: "expiry", expiryValue: "longest" },
    fetchFn: (async (_url: string, init: { body: string }) => {
      const body = JSON.parse(init.body);
      assert.equal(body.expiry, "longest");
      return new Response(JSON.stringify({ result: {
        api_key: "minted-key-value-123", expires_at: "2027-12-31T00:00:00Z",
        actor: "GUS", scopes: ["read", "dispatch"], dispatch_id: 7 } }),
        { status: 200, headers: { "content-type": "application/json" } });
    }) as never,
    boardForKey: () => board as never,
  });
  assert.equal(r.ok, true);
  assert.equal(saved["startek-portal-token"], "minted-key-value-123");
  assert.deepEqual(calls, ["ack7", "reply7", "done7"]);
  assert.ok(!r.detail.includes("minted-key-value-123"));
  assert.ok(!r.detail.includes("abc12345XYZ"));
  const health = keysHealth({ stateDir: dir, vaultHas: () => true });
  assert.equal(health[0].present, true);
  assert.equal(health[0].expiresAt, "2027-12-31T00:00:00Z");
  assert.equal(health[0].refreshDue, false);
});

test("409 governor and expired invite are honest", async () => {
  const base = {
    stateDir: mkdtempSync(join(tmpdir(), "gus-cp-")), version: "0.100.45",
    vaultAdd: () => { throw new Error("must not store"); },
    contract: { redeemPath: "/x", codeField: "code",
      agentCardField: null, expiryField: null, expiryValue: null },
  };
  const r409 = await redeemCrewPair("abc12345XYZ", { ...base,
    fetchFn: (async () => new Response("{}", { status: 409 })) as never });
  assert.match(r409.detail, /governor/);
  const r410 = await redeemCrewPair("abc12345XYZ", { ...base,
    fetchFn: (async () => new Response("{}", { status: 410 })) as never });
  assert.match(r410.detail, /expired/);
});

test("envelope extraction tolerates wrappers", () => {
  assert.equal(extractMintedKey({ data: { token: "tok-value-123" } }).key, "tok-value-123");
  assert.equal(extractMintedKey({ ok: true }).key, null);
});

test("surfaces: panel routes operator-only, Mac paste, one sign-in board, iOS parity", () => {
  const server = read("packages/panel/src/server.ts");
  assert.ok(server.includes('"/api/crew-pair/redeem"'));
  assert.ok(server.includes('"/api/keys-health"'));
  assert.ok(!server.includes('path === "/api/crew-pair/redeem") return true'));
  const mac = read("hosts/mac-app/Sources/GusApp/CloudIdentity.swift");
  assert.ok(mac.includes("CrewPairKeysView"));
  assert.ok(mac.includes("Paste Crew Pair invite"));
  assert.ok(mac.includes("Keys & connections"));
  // CrewPairKeysView sits inside CloudIdentity.swift after the status view.
  assert.ok(mac.indexOf("CrewPairKeysView()") < mac.indexOf("struct CrewPairKeysView"));
  const board = read("hosts/mac-app/Sources/GusApp/BoardView.swift");
  assert.ok(board.includes("oneSignInSurface"));
  assert.ok(board.includes("Show web board anyway"));
  assert.ok(board.includes("doesn't accept your Google session yet"));
  const ios = read("apps/ios/App/BoardView.swift");
  assert.ok(ios.includes("Crew Pair (board tools key) pairs on the Mac"));
});
