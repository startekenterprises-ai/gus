/**
 * v0.100.21 Endeavor board + intake portal in GUS.
 * Pins: per-user token only (never baked in), no credential =
 * no data, named User-Agent, tenant never assumed client-side,
 * glance derivation, receipted writes, toggle-gated tabs on
 * both apps, embedded portal + browser fallback, version/build.
 * NOTE: pin tests pin source text — they do not typecheck
 * Swift. Glenn's archive is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  BoardClient, BoardNotConnected, deriveGlance, BOARD_USER_AGENT,
} from "../../packages/control-plane/src/board.js";

const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.21 in every spot, build 87", () => {
  assert.ok(read("package.json").includes('"version": "0.100.59"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.59"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.59;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 136;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.59"').length - 1, 2);
});

test("no credential = no data, no request", async () => {
  let called = false;
  const client = new BoardClient(() => null, {
    fetchFn: (async () => { called = true; throw new Error("must not fetch"); }) as any,
  });
  assert.equal(client.connected, false);
  await assert.rejects(() => client.glance(), BoardNotConnected);
  await assert.rejects(() => client.claim([1]), BoardNotConnected);
  assert.equal(called, false);
});

test("requests carry named UA + per-user bearer, no tenant assumed", async () => {
  let seen: any = null;
  const client = new BoardClient(() => ({ kind: "token", token: "user-token" }), {
    fetchFn: (async (url: string, init: any) => {
      seen = { url, init };
      return { ok: true, status: 200, text: async () => JSON.stringify({ endeavors: [] }) };
    }) as any,
  });
  await client.listRows({ status: "Active" });
  assert.equal(seen.init.headers["user-agent"], BOARD_USER_AGENT);
  assert.equal(seen.init.headers.authorization, "Bearer user-token");
  assert.equal(seen.init.redirect, "error");
  assert.ok(!seen.url.includes("tenant"), "client never sends a tenant id");
});

test("glance: blockers/decisions + waiting-on-you, due-sorted", () => {
  const rows = [
    { id: 3, title: "DECISION: pricing", status: "Active", priority: 2, todo_owner: "Steven", due_date: "2027-01-10" },
    { id: 1, title: "BLOCKER: Apple renewal", status: "Active", priority: 1, todo_owner: "Steven", due_date: "2027-01-05" },
    { id: 2, title: "Ordinary work", status: "Active", priority: 3, todo_owner: "Nova" },
    { id: 4, title: "BLOCKER: done thing", status: "Completed", priority: 1 },
  ] as any;
  const g = deriveGlance(rows, "Steven");
  assert.deepEqual(g.blockers.map((r) => r.id), [1, 3]);
  assert.deepEqual(g.waitingOnYou.map((r) => r.id), [1, 3]);
});

test("writes are receipted with Shield verdict, never the token", async () => {
  const receipts: any[] = [];
  const client = new BoardClient(() => ({ kind: "token", token: "sekrit" }), {
    onReceipt: (r) => receipts.push(r),
    fetchFn: (async () => ({
      ok: true, status: 200,
      text: async () => JSON.stringify({
        ok: true, result: { id: 42 },
        shield: { verdict: "no_signals", receipt_id: "rcpt_x" },
      }),
    })) as any,
  });
  const { id, receipt } = await client.addBlockerOrDecision({
    kind: "BLOCKER", title: "thing", parentId: 25,
  });
  assert.equal(id, 42);
  assert.equal(receipt.shieldVerdict, "no_signals");
  assert.equal(receipt.serverReceiptId, "rcpt_x");
  assert.equal(receipts.length, 1);
  assert.ok(!JSON.stringify(receipts).includes("sekrit"));
});

test("apps: toggle-gated Board tab, Google sign-in, embedded portal", () => {
  const root = read("apps/ios/App/RootView.swift");
  assert.ok(root.includes('@AppStorage("gus.board.enabled")'));
  assert.ok(root.includes("if boardEnabled"));
  assert.ok(root.includes("BoardView()"));
  const ios = read("apps/ios/App/BoardView.swift");
  assert.ok(!ios.includes("gus.board.token")); assert.ok(ios.includes("validJWT()"));
  assert.ok(ios.includes("WKWebView"));
  assert.ok(ios.includes("Open full board in Safari"));
  assert.ok(ios.includes("Sign in with Google"));
  const mac = read("hosts/mac-app/Sources/GusApp/BoardView.swift");
  assert.ok(!mac.includes("gus.board.token")); assert.ok(mac.includes("freshJWT()"));
  assert.ok(mac.includes("WKWebView"));
  assert.ok(mac.includes("Open in browser"));
  const macRoot = read("hosts/mac-app/Sources/GusApp/RootView.swift");
  assert.ok(macRoot.includes("if boardEnabled"));
  assert.ok(macRoot.includes("BoardTabView("));
  assert.ok(macRoot.includes("model.section = .board"));
  // No baked credential anywhere in the new surfaces.
  for (const src of [ios, mac, read("packages/control-plane/src/board.ts")]) {
    assert.ok(!/Bearer [A-Za-z0-9_-]{16,}/.test(src), "no baked bearer token");
  }
});
