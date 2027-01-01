/**
 * v0.95.1 (Glenn): Orchestration becomes the governance
 * view — Shield as the SMB control tower. "Every AI in
 * your company, one screen, receipts for everything."
 * Each agent row: owner (editable, persisted),
 * permissions in plain words, real Shield switch, and
 * receipts/last activity only where real local data
 * exists (iOS ShieldReceiptLog, Mac core timeline);
 * everyone else honestly says "No receipts yet".
 * Workflow definitions remain definitions — no fake
 * execution. Fold-ins: GLB export button removed
 * (makeGLB code stays), avatar-only PiP tap resizes the
 * PiP only and never toggles controls.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const ios = read("apps/ios/App/SettingsView.swift");
const mac = read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift");
const creator = read("apps/ios/App/AvatarCreatorView.swift");
const call = read("apps/ios/App/CallView.swift");

test("governance header: control-tower positioning on both platforms", () => {
  for (const src of [ios, mac]) {
    assert.ok(src.includes(
      "Every AI in your company, one screen, receipts for everything."));
    assert.match(src, /governance view/i);
    assert.match(src, /who owns each agent, what it can reach/);
  }
  assert.match(ios, /shelfHeader\("Governance", "shield\.fill"\)/);
  assert.match(ios, /Agents — owner, permissions, Shield/);
});

test("agent rows: owner editable+persisted, permissions, Shield switch", () => {
  for (const src of [ios, mac]) {
    for (const name of ["Muse", "Dots", "Grokbot", "Hermes",
                        "OpenClaw", "Cowork", "GUS delegates (MCP)"]) {
      assert.ok(src.includes(name), name);
    }
    assert.match(src, /gus\.orchestration\.owner\./);
    assert.match(src, /gus\.orchestration\.shield\./);
    assert.match(src, /"Owner"/);
    assert.match(src, /Permissions: /);
    assert.match(src, /No tools or files granted yet — not connected\./);
  }
  // Split row views keep bodies small for the type checker.
  assert.match(ios, /struct GovernanceAgentRow: View/);
  assert.match(ios, /struct GovernanceReceiptRow: View/);
  assert.match(mac, /struct GovernanceAgentCard: View/);
  assert.match(mac, /struct GovernanceReceiptLine: View/);
});

test("receipts are real local data, capped, newest first", () => {
  // iOS: the real on-device Shield log, same as Shield tab.
  assert.match(ios, /ShieldReceiptLog\.shared\.allReceipts\(\)\.reversed\(\)/);
  assert.match(ios, /receipts\.prefix\(20\)/);
  assert.match(ios, /Receipts — newest first/);
  // GUS's own iOS switch is the real Shield setting.
  assert.match(ios, /ShieldSettings\.enabled = value/);
  // Mac: the real core timeline scan entries.
  assert.match(mac, /\/api\/watch\/timeline/);
  assert.match(mac, /categoryKey == "scan" \|\| \$0\.receiptId != nil/);
  assert.match(mac, /receipts\.prefix\(20\)/);
  assert.match(mac, /Receipts — newest first/);
  // Mac Governor caps are the core's real caps, labeled company-wide.
  assert.match(mac, /model\.status\?\.settings\.caps/);
  assert.match(mac, /Governor cap \(company-wide, set in Spend caps\)/);
  assert.match(mac, /GusFormat\.usdCap\(caps\.maxUsdPerTask\)/);
  // Mac GUS row carries no copied/fake Shield toggle.
  assert.match(mac, /showShieldToggle: agent\.id != "gus"/);
  assert.match(mac, /Protection owns that switch/);
});

test("honest empty states: no invented activity or receipts", () => {
  for (const src of [ios, mac]) {
    assert.match(src, /No receipts yet — nothing has run through Shield for this agent/);
    assert.match(src, /No receipts yet\./);
  }
  assert.match(ios, /receipts appear here when Shield scans/);
  assert.match(mac, /the core didn't answer/);
  assert.match(mac, /won't invent them/);
});

test("no fake execution: workflows remain definitions", () => {
  for (const src of [ios, mac]) {
    assert.match(src, /gus\.orchestration\.workflows/);
    assert.match(src, /Save workflow/);
    assert.match(src, /runner.*coming|coming.*runner/i);
    assert.match(src, /does not run anything/);
    assert.doesNotMatch(src, /Run workflow|Execute workflow/);
  }
});

test("GLB export button gone, makeGLB code stays", () => {
  assert.ok(!creator.includes("Export .glb"));
  assert.ok(!creator.includes("exportGLBURL"));
  assert.ok(!creator.includes("AvatarCreator.makeGLB"));
  assert.ok(read("apps/ios/App/AvatarCreator.swift")
    .includes("static func makeGLB"));
  assert.ok(creator.includes("Export .vrm"));
});

test("avatar-only PiP tap resizes PiP only, avatar tap toggles controls", () => {
  const pip = call.slice(call.indexOf("private var cameraPiP"),
                         call.indexOf("private func eyeReflectionPair"));
  assert.match(pip, /\.highPriorityGesture\(/);
  assert.match(pip, /DragGesture\(minimumDistance: 0\)/);
  assert.match(pip, /pipLarge\.toggle\(\)/);
  assert.doesNotMatch(pip, /\.onTapGesture \{ pipLarge\.toggle\(\) \}/);
  // Avatar tap in avatar-only toggles controls, not framing.
  assert.match(call, /guard !avatarOnly, !caretakerBare else \{ return \}/);
  assert.match(call, /avatarOnlyControls\.toggle\(\)/);
  // Captions/hint never swallow the avatar tap.
  assert.ok((call.match(/\.allowsHitTesting\(false\)/g) ?? []).length >= 2);
});

test("version 0.100.21 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.54"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.54"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.54;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.54"').length - 1, 2);
});
