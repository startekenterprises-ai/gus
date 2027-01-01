import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  AI_EVIDENCE_LINE, AI_REVIEWER_LINE,
  aiEvidence, loadAccessReview, stampAccessReview,
} from "../../packages/control-plane/src/ai-evidence.js";

const read = (p: string) => readFileSync(p, "utf8");
const tmp = () => mkdtempSync(join(tmpdir(), "gus-ai-ev-"));

test("version 0.100.52 build 129 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.52"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.52"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.52;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 129;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.52"').length - 1, 2);
});

test("approved list comes from the actual configured brain + tools", () => {
  const ev = aiEvidence({
    stateDir: tmp(),
    provider: { provider: "gemini", model: "gemini-3.5-flash" },
    tools: ["mac.observe", "gmail_send"],
  });
  assert.deepEqual(ev.approvedModels,
    ["gemini / gemini-3.5-flash (configured brain on this Mac core)"]);
  assert.deepEqual(ev.approvedTools, ["mac.observe", "gmail_send"]);
  assert.equal(ev.lastAccessReview, null);
  assert.equal(ev.evidenceLine, "SOC 2 and HIPAA audit readiness");
  assert.equal(ev.reviewerLine,
    "Who reviews outputs: the owner approves spend, legal, "
    + "delete, bulk and secrets; directed sends are receipted.");
});

test("offline stub is named honestly, never an approved model", () => {
  const ev = aiEvidence({
    stateDir: tmp(),
    provider: { provider: "stub", model: "stub-v0" },
    tools: [],
  });
  assert.ok(ev.approvedModels[0].includes("No real model configured"));
  assert.ok(ev.approvedModels[0].includes("offline stub: stub-v0"));
});

test("Review now stamp persists locally and reads back", () => {
  const dir = tmp();
  assert.equal(loadAccessReview(dir), null);
  const at = stampAccessReview(dir, new Date("2026-12-31T20:00:00Z"));
  assert.equal(at, "2026-12-31T20:00:00.000Z");
  assert.equal(loadAccessReview(dir), at);
  const ev = aiEvidence({
    stateDir: dir,
    provider: { provider: "ollama", model: "qwen2.5vl:3b" },
    tools: [],
  });
  assert.equal(ev.lastAccessReview, at);
  // Corrupt stamp reads as never recorded, never invented.
  writeFileSync(join(dir, "ai-access-review.json"), "not json");
  assert.equal(loadAccessReview(dir), null);
});

test("panel routes + core wiring use configured provider and fixed tools", () => {
  const server = read("packages/panel/src/server.ts");
  assert.ok(server.includes('"/api/ai-evidence"'));
  assert.ok(server.includes('"/api/ai-evidence/review"'));
  const main = read("packages/control-plane/src/main.ts");
  assert.ok(main.includes("provider: loadProviderConfig(stateDir)"));
  assert.ok(main.includes("tools: NATIVE_TOOLS.map((t) => t.tool)"));
  assert.ok(main.includes("stampAccessReview(stateDir)"));
  assert.ok(main.includes("ai-evidence-receipts.jsonl"));
});

test("Mac Keys & connections gains the AI evidence section", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/CloudIdentity.swift");
  const section = mac.slice(mac.indexOf("struct AiEvidenceView"));
  assert.ok(mac.includes("AiEvidenceView()"));
  assert.ok(section.includes('Text("AI evidence")'));
  assert.ok(section.includes("Approved AI models (configured on this Mac core):"));
  assert.ok(section.includes("Approved AI tools"));
  assert.ok(section.includes("On-device phone brains are chosen on the phone and are not in this list."));
  assert.ok(section.includes("Last access review:"));
  assert.ok(section.includes("never recorded on this Mac"));
  assert.ok(section.includes('"Review now"'));
  assert.ok(section.includes('PanelClient().get("/api/ai-evidence"'));
  assert.ok(section.includes('PanelClient().post("/api/ai-evidence/review"'));
  assert.ok(section.includes(AI_REVIEWER_LINE));
  assert.ok(section.includes(`Text("${AI_EVIDENCE_LINE}")`));
  // Core down: nothing listed rather than guessing.
  assert.ok(section.includes("nothing is listed rather than guessing"));
});

test("iOS parity words point at the Mac list", () => {
  const ios = read("apps/ios/App/SettingsView.swift");
  const at = ios.indexOf("AI evidence parity words");
  assert.ok(at > 0);
  const section = ios.slice(at, at + 1200);
  assert.ok(section.includes("Keys & connections lists the approved AI tools/models"));
  assert.ok(section.includes("last access-review date, with Review now to stamp it"));
  assert.ok(section.includes(AI_REVIEWER_LINE));
  assert.ok(section.includes(`Text("${AI_EVIDENCE_LINE}")`));
});

test("evidence copy never claims a status beyond audit readiness", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/CloudIdentity.swift");
  const macSection = mac.slice(mac.indexOf("struct AiEvidenceView"));
  const ios = read("apps/ios/App/SettingsView.swift");
  const iosAt = ios.indexOf("AI evidence parity words");
  const iosSection = ios.slice(iosAt, iosAt + 1200);
  const core = read("packages/control-plane/src/ai-evidence.ts");
  for (const surface of [macSection, iosSection, core]) {
    const lower = surface.toLowerCase();
    assert.ok(!lower.includes("compliant"), "no compliant claim");
    assert.ok(!lower.includes("certified"), "no certified claim");
    // The one exact line may say "readiness"; no "ready" claim.
    assert.ok(!lower.replaceAll("audit readiness", "").includes("ready"),
      "no ready claim beyond the exact line");
  }
});
