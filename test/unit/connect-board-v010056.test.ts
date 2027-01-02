import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { connectBoardWithGoogle, CONNECT_GOOGLE_PATH } from "../../packages/control-plane/src/crew-pair.js";
const read = (p: string) => readFileSync(p, "utf8");
const JWT = "aaa.bbb.ccc";

test("v0.100.56 connect board naming + search synonyms", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/CloudIdentity.swift");
  assert.ok(mac.includes("Connect GUS to board"));
  assert.ok(!mac.includes("Advanced: paste invite")); assert.ok(mac.includes("One Connect area for every agent")); assert.ok(mac.includes("deeper trust tier"));
  assert.ok(!mac.includes('Text("Crew Pair + Keys'));
  const settings = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
  for (const w of ["cloud", "crew", "pair", "board", "connect", "google"])
    assert.ok(settings.includes(w), w);
});

test("one-tap google connect honest 404 fallback, no jwt echo", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-connect-"));
  const r = await connectBoardWithGoogle(JWT, {
    stateDir: dir, version: "0.100.56", vaultAdd: () => {},
    fetchFn: async (url: any) => {
      assert.ok(String(url).endsWith(CONNECT_GOOGLE_PATH));
      return new Response(JSON.stringify({ error: "not_found" }), { status: 404 });
    },
  });
  assert.equal(r.ok, false);
  assert.ok(r.detail.includes("Google sign-in already opens the board"));
  assert.ok(!r.detail.includes(JWT));
});

test("one-tap google connect success vaults key", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-connect-"));
  let vaulted = "";
  const r = await connectBoardWithGoogle(JWT, {
    stateDir: dir, version: "0.100.56",
    vaultAdd: (_n, v) => { vaulted = v; },
    fetchFn: async (url: any, init: any) => {
      if (String(url).includes("connect-google")) {
        assert.equal(init.headers.authorization, `Bearer ${JWT}`);
        return new Response(JSON.stringify({ ok: true, key: "minted-key-123456", actor: "GUS", role: "specialist", scopes: ["board:read"] }), { status: 200 });
      }
      return new Response(JSON.stringify({ ok: true }), { status: 200 });
    },
  });
  assert.equal(r.ok, true);
  assert.equal(vaulted, "minted-key-123456");
  assert.ok(!r.detail.includes("minted-key"));
});

test("no jwt refuses plainly", async () => {
  const r = await connectBoardWithGoogle("", {
    stateDir: tmpdir(), version: "0.100.56", vaultAdd: () => {},
    fetchFn: async () => { throw new Error("must not fetch"); },
  });
  assert.equal(r.ok, false);
  assert.ok(r.detail.includes("Sign in with Google first"));
});
