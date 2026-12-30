import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  acceleratorMayWrite, buildLoopGraph, decideAllowance, deriveLoopPlan,
  eligibleForAccelerator, loopDue, parseDefcon, renderLoopGraphText,
  rowFingerprint,
} from "../../packages/control-plane/src/defcon.js";
const read = (p: string) => readFileSync(p, "utf8");
const row = (o: Record<string, unknown>) => ({ id: 1, title: "Thing", status: "Active", ...o }) as never;

test("all endeavors loop default ON: P1 daily recurring, others weekly event", () => {
  const cfg = parseDefcon(null);
  assert.equal(cfg.loop_default_on, true);
  assert.equal(cfg.loop_graph_enabled, true);
  const p1 = deriveLoopPlan(row({ priority: 1, owners: ["Steven"] }), 5, cfg);
  assert.equal(p1.enabled, true); assert.equal(p1.mode, "recurring");
  assert.equal(p1.cadence_minutes, 1440); assert.equal(p1.may_write, false);
  const p3 = deriveLoopPlan(row({ priority: 3, owners: ["Steven"] }), 5, cfg);
  assert.equal(p3.enabled, true); assert.equal(p3.mode, "event");
  assert.equal(p3.cadence_minutes, 10080);
  assert.equal(eligibleForAccelerator(row({ priority: 3 }), 5), true);
});
test("explicit off / manual / kill switch respected", () => {
  assert.equal(deriveLoopPlan(row({ loop_enabled: false }), 5).enabled, false);
  assert.equal(deriveLoopPlan(row({ auto_action: false }), 5).enabled, false);
  assert.equal(deriveLoopPlan(row({ loop_mode: "manual" }), 5).mode, "manual");
  assert.equal(loopDue(row({ loop_mode: "manual" }),
    deriveLoopPlan(row({ loop_mode: "manual" }), 5), undefined).due, false);
  const killed = parseDefcon({ kill_switch: true });
  assert.equal(deriveLoopPlan(row({ priority: 1 }), 5, killed).enabled, false);
});
test("hard gates approval-gated; exceptions never at any level", () => {
  for (const title of ["BLOCKER: decide", "DECISION: pick", "Pay the invoice", "Delete old data", "Sign contract"])
    assert.equal(deriveLoopPlan(row({ title, priority: 1 }), 5).mode, "approval-gated", title);
  for (const action of ["spend","delete","legal","secret","client-confidential","bulk-spam"] as const)
    for (const level of [5,4,3,2,1] as const)
      assert.equal(decideAllowance({ level, action, directed: true }).shield_state, "never");
  assert.equal(eligibleForAccelerator(row({ title: "Pay invoice", priority: 1 }), 5), false);
});
test("cadence/event due logic + no-change stop receipted once", () => {
  const now = Date.parse("2026-12-26T12:00:00Z");
  const p1 = row({ priority: 1 }); const plan1 = deriveLoopPlan(p1, 5);
  assert.equal(loopDue(p1, plan1, undefined, now).outcome, "first-check");
  const ev = row({ priority: 3 }); const planEv = deriveLoopPlan(ev, 5);
  const first = loopDue(ev, planEv, undefined, now);
  assert.equal(first.due, false); assert.equal(first.outcome, "scheduled-weekly-fallback");
  const prev = { round: 1, fingerprint: rowFingerprint(ev), unchanged: 0,
    stopped: false, next_due_at: first.next_due_at };
  assert.equal(loopDue(ev, planEv, prev, now + 3600_000).due, false);
  const changed = row({ priority: 3, next_todo: "new step" });
  assert.equal(loopDue(changed, planEv, prev, now + 3600_000).outcome, "event-change");
  const stopped = { ...prev, stopped: true, stopped_receipted: false };
  assert.equal(loopDue(ev, planEv, stopped, now).due, true);
  assert.equal(loopDue(ev, planEv, { ...stopped, stopped_receipted: true }, now).due, false);
});
test("graph view optional: nodes, modes, parent/next-owner edges", () => {
  const g = buildLoopGraph([
    row({ id: 10, title: "Parent", priority: 1, todo_owner: "GUS" }),
    row({ id: 11, title: "Child", priority: 3, parent_id: 10, todo_owner: "Steven", claimed_by: "GUS" }),
  ] as never[], 5);
  assert.equal(g.nodes.length, 2);
  assert.equal(g.nodes[0].mode, "recurring"); assert.equal(g.nodes[1].mode, "event");
  assert.ok(g.edges.some((e) => e.kind === "parent" && e.to === "#10"));
  assert.ok(renderLoopGraphText(g).includes("loop graph: 2 endeavor(s)"));
  assert.equal(acceleratorMayWrite(row({ todo_owner: "GUS" })), true);
  assert.equal(acceleratorMayWrite(row({ todo_owner: "Steven" })), false);
});
test("wiring pins: poller loops, graph tool both catalogs, UI words", () => {
  const svc = read("packages/control-plane/src/board-service.ts");
  assert.ok(svc.includes("ALL endeavors loop default ON"));
  assert.ok(svc.includes('"loop-check"') && svc.includes("board_loop_graph"));
  assert.ok(svc.includes("no-change x3 or round cap"));
  const prov = read("packages/control-plane/src/providers.ts");
  assert.ok(prov.split("board_loop_graph").length - 1 >= 2);
  assert.ok(read("packages/control-plane/src/policy.ts").includes("board_loop_graph"));
  assert.ok(read("hosts/mac-app/Sources/GusApp/SettingsSections.swift")
    .includes("All endeavors loop by default"));
  assert.ok(read("apps/ios/App/SettingsView.swift").includes("All endeavors loop by default"));
});
test("version 0.100.40 build 101 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.40"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.40"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.40;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 117;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.40"').length - 1, 2);
});

import { aggregateTokenBurn, assessTokenBurn, renderTokenBurnText }
  from "../../packages/control-plane/src/defcon.js";
test("token caps: breach pauses + taps Glenn, only breach taps", () => {
  const cfg = parseDefcon(null);
  assert.equal(cfg.loop_token_cap_per_endeavor_day, 50000);
  const breach = assessTokenBurn({ tokensToday: 50000, costTodayUsd: 0, unchanged: 0, progress: true, cfg });
  assert.equal(breach.action, "tap-glenn-cap-breach");
  assert.ok(breach.reason.includes("only cap breach taps Glenn"));
  assert.equal(assessTokenBurn({ tokensToday: 10, costTodayUsd: 0.6, unchanged: 0, progress: true, cfg }).action,
    "tap-glenn-cap-breach");
  assert.equal(assessTokenBurn({ tokensToday: 100, costTodayUsd: 0, unchanged: 1, progress: false, cfg }).action,
    "continue");
});
test("ROI burn vs progress downgrades cadence/model, progress continues", () => {
  assert.equal(assessTokenBurn({ tokensToday: 1000, costTodayUsd: 0.1, unchanged: 2, progress: false }).action,
    "downgrade-cadence");
  assert.equal(assessTokenBurn({ tokensToday: 1000, costTodayUsd: 0.3, unchanged: 1, progress: false }).action,
    "downgrade-model");
  assert.equal(assessTokenBurn({ tokensToday: 1000, costTodayUsd: 0.1, unchanged: 0, progress: true }).action,
    "continue");
  assert.equal(assessTokenBurn({ tokensToday: 0, costTodayUsd: 0, unchanged: 3, progress: false }).action,
    "pause");
});
test("burn aggregate by endeavor/agent/model + deterministic $0", () => {
  const burn = aggregateTokenBurn([
    { endeavor_id: 36, actor: "GUS", model: null, tokens_in: 0, tokens_out: 0, cost_usd: 0, free_tier: true, round_outcome: "no-change" },
    { endeavor_id: 36, actor: "GUS", model: "muse-spark-1.3", tokens_in: 100, tokens_out: 50, cost_usd: 0.01, free_tier: false, round_outcome: "progress" },
    { endeavor_id: 24, actor: "Nova", model: "gemini-3.5-flash", tokens_in: 200, tokens_out: 20, cost_usd: 0, free_tier: true, round_outcome: "actionable" },
  ] as never);
  assert.equal(burn.length, 3);
  const text = renderTokenBurnText(burn);
  assert.ok(text.includes("token burn by endeavor/agent/model"));
  assert.ok(text.includes("100 in / 50 out"));
  const svc = read("packages/control-plane/src/board-service.ts");
  assert.ok(svc.includes("deterministic check first ($0, no"));
  assert.ok(svc.includes("board_token_burn") && svc.includes("paused-cap"));
});
