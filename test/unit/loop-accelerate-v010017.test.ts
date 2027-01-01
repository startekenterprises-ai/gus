/** v0.100.21 loop/accelerate: tool-routing force, secret-guard
 * redact-and-continue, board/dispatch tools + polling, iMessage
 * nudges config, reply budget. Synthetic only, no external sends. */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { egressRedacted } from "../../packages/shared/src/secret-guard.js";
import { detectIntents, routingViolation } from "../../packages/control-plane/src/tool-routing.js";
import { BoardService, loadNudgeConfig, NUDGE_SETUP_PROMPT } from "../../packages/control-plane/src/board-service.js";
import { BoardClient } from "../../packages/control-plane/src/board.js";
import { DEFAULT_MAX_TOKENS } from "../../packages/control-plane/src/providers.js";

const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.21 build 94", () => {
  assert.ok(read("package.json").includes('"version": "0.100.53"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.53;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 130;").length - 1, 8);
});

test("secret-guard egress redacts and continues, class shown, value gone", () => {
  const fake = "AKIA" + "1234567890ABCDEF";
  const r = egressRedacted(`Draft sent. Key was ${fake} and receipt ok.`);
  assert.ok(r.text.includes("Draft sent."));
  assert.ok(r.text.includes("aws_key"));
  assert.ok(!r.text.includes(fake));
  assert.deepEqual(r.classes, ["aws_key"]);
  assert.equal(egressRedacted("all clean").text, "all clean");
  const host = read("packages/control-plane/src/channel-host.ts");
  assert.ok(!host.includes("withheld by secret-guard"));
  assert.ok(host.includes("egressRedacted"));
});

test("tool-routing: shell improvisation refused for email/board, right tools pass", () => {
  const email = detectIntents("find my Gmail draft to Jared and send it");
  assert.ok(routingViolation("mac.shell.run", email)?.includes("gmail_*"));
  assert.equal(routingViolation("gmail_list_drafts", email), null);
  const board = detectIntents("poll dispatch queue row 36 ack reply done");
  assert.ok(routingViolation("mac.observe", board)?.includes("board_*"));
  assert.equal(routingViolation("dispatch_list", board), null);
  assert.equal(routingViolation("mac.shell.run", detectIntents("git status")), null);
  const comm = read("packages/control-plane/src/comm-server.ts");
  assert.ok(comm.includes("routingViolation"));
  const prov = read("packages/control-plane/src/providers.ts");
  for (const t of ["board_me", "dispatch_list", "dispatch_ack", "ONE STEP AT A TIME"]) assert.ok(prov.includes(t), t);
});

test("board service: dispatch ack/reply/done via API, receipted", async () => {
  const calls: string[] = [];
  const client = new BoardClient(() => ({ kind: "token", token: "t" }), {
    fetchFn: (async (url: string, init: any) => {
      calls.push(`${init.method} ${url}`);
      return { ok: true, text: async () => JSON.stringify({ ok: true, result: { id: 1 }, shield: { verdict: "no_signals", receipt_id: "r1" } }) };
    }) as any,
  });
  const svc = new BoardService(client);
  assert.ok((await svc.execute("j", "dispatch_ack", { id: 1 })).ok);
  assert.ok((await svc.execute("j", "dispatch_reply", { id: 1, text: "GUS online" })).ok);
  assert.ok((await svc.execute("j", "dispatch_done", { id: 1 })).ok);
  assert.equal(calls.length, 3);
  const off = new BoardService(new BoardClient(() => null));
  assert.ok((await off.execute("j", "board_me", {})).summary.includes("not connected"));
});

test("poller + nudges wired, default off, setup prompt exact", () => {
  const main = read("packages/control-plane/src/main.ts");
  assert.ok(main.includes("startDispatchPoller"));
  assert.ok(main.includes("boardService"));
  const cfg = loadNudgeConfig("/nonexistent-gus-state");
  assert.equal(cfg.enabled, false);
  assert.ok(NUDGE_SETUP_PROMPT.includes("Automation prompt"));
  const svc = read("packages/control-plane/src/board-service.ts");
  assert.ok(svc.includes("60_000") && svc.includes("300_000"));
  assert.ok(svc.includes("maxPerDay"));
});

test("reply budget raised, retry escalates", () => {
  assert.ok(DEFAULT_MAX_TOKENS >= 4096);
  const prov = read("packages/control-plane/src/providers.ts");
  assert.ok(prov.includes("attempts < 3"));
});
