/**
 * v0.100.6 (Glenn field, 2026-12-24): "Find my Gmail draft to
 * Jared about my resumes and send it now" died on mac.observe —
 * Accessibility not granted. Root cause: the brain's tool
 * catalog (TOOL_PROTOCOL + NATIVE_TOOLS) carried NO gmail_*
 * tools at all, so the model improvised with the screen; and
 * no draft list/send tool existed. Pins:
 *  - gmail_* tools are in BOTH brain catalogs with the hard
 *    email-routing rule (never mac.observe for email).
 *  - gmail_list_drafts -> gmail_send_draft sends an existing
 *    draft, verified in SENT, receipt in the summary.
 *  - send_draft refuses recipient mismatch / unnamed
 *    recipients / unknown draft, sending nothing.
 *  - policy: list = read allow; send_draft parks (first-time
 *    recipient hard line), approval summary names draft+to.
 *  - Mac connector preflight pins (popup + deep link +
 *    recheck on become-active) in SettingsConnectors.swift.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  GmailDirectory, GmailService, MockGmailTransport, isGmailTool,
} from "../../packages/control-plane/src/gmail.js";
import { NATIVE_TOOLS } from "../../packages/control-plane/src/providers.js";
import { PolicyStore } from "../../packages/control-plane/src/policy.js";
import { describeAction } from "../../packages/control-plane/src/approvals.js";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");

test("version 0.100.21 build 87", () => {
  assert.ok(read("package.json").includes('"version": "0.100.39"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.39;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 116;").length - 1, 8);
});

test("brain catalogs carry gmail tools + hard email routing", () => {
  const native = NATIVE_TOOLS.map((t) => t.tool);
  for (const tool of ["gmail_search", "gmail_list_drafts", "gmail_send_draft",
    "gmail_read", "gmail_send", "gmail_reply", "gmail_draft"]) {
    assert.ok(native.includes(tool), `NATIVE_TOOLS missing ${tool}`);
    assert.ok(isGmailTool(tool), `${tool} not a gmail tool`);
  }
  const providers = read("packages/control-plane/src/providers.ts");
  assert.ok(providers.includes("EMAIL ROUTING (hard rule)"));
  assert.ok(providers.includes("NEVER use mac.shell.run, mac.observe"));
  assert.ok(providers.includes("gmail_list_drafts first, then gmail_send_draft"));
  // text protocol lists them too
  assert.ok(providers.includes('- gmail_send_draft {"draftId"'));
});

function svcWithDraft() {
  const transport = new MockGmailTransport();
  const directory = new GmailDirectory(
    join(mkdtempSync(join(tmpdir(), "gus-")), "dir.json"));
  const svc = new GmailService(transport, { directory });
  return { transport, svc };
}

test("draft find -> send existing draft, verified + receipt", async () => {
  const { transport, svc } = svcWithDraft();
  const made = await svc.execute("j", "gmail_draft", {
    to: ["jared@example.com"], subject: "Resumes for a look",
    body: "Two versions attached for your critique.",
  });
  assert.equal(made.ok, true, made.summary);
  const list = await svc.execute("j", "gmail_list_drafts", { query: "Jared resume" });
  assert.equal(list.ok, true, list.summary);
  const draftId = /draftId=(\S+)/.exec(list.summary)?.[1];
  assert.ok(draftId, list.summary);
  assert.ok(list.summary.includes("jared@example.com"));
  const sent = await svc.execute("j", "gmail_send_draft", {
    draftId, to: ["jared@example.com"], subject: "Resumes for a look",
  });
  assert.equal(sent.ok, true, sent.summary);
  assert.match(sent.summary, /sent and verified/);
  assert.match(sent.summary, /receipt:/);
  assert.equal(transport.sent.length, 1);
  const after = await svc.execute("j", "gmail_list_drafts", { query: "" });
  assert.ok(!after.summary.includes(draftId!), "draft consumed by send");
});

test("send_draft refusals send nothing", async () => {
  const { transport, svc } = svcWithDraft();
  await svc.execute("j", "gmail_draft", {
    to: ["jared@example.com"], subject: "Resumes", body: "hi",
  });
  const list = await svc.execute("j", "gmail_list_drafts", { query: "" });
  const draftId = /draftId=(\S+)/.exec(list.summary)![1];
  for (const args of [
    { draftId, to: ["mallory@evil.test"] },       // mismatch
    { draftId },                                   // unnamed recipients
    { draftId: "nope", to: ["jared@example.com"] },// unknown draft
    { to: ["jared@example.com"] },                 // no draftId
  ]) {
    const r = await svc.execute("j", "gmail_send_draft", args);
    assert.equal(r.ok, false, JSON.stringify(args));
    assert.equal(r.refused, true);
  }
  assert.equal(transport.sent.length, 0);
});

test("policy: list allow, send_draft parks, approval names it", () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-"));
  const store = new PolicyStore(join(dir, "policy.json"));
  assert.equal(store.classify({
    tool: "gmail_list_drafts", declaredClass: "read", args: { query: "x" },
  }).action, "allow");
  const c = store.classify({
    tool: "gmail_send_draft", declaredClass: "external-send",
    args: { draftId: "d1", to: ["jared@example.com"] },
  });
  assert.equal(c.action, "needs-approval");
  const summary = describeAction("gmail_send_draft", {
    draftId: "d1", to: ["jared@example.com"], subject: "Resumes",
  });
  assert.ok(summary.includes("d1") && summary.includes("jared@example.com"));
});

test("connector permission preflight pins", () => {
  const swift = read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift");
  for (const pin of [
    "MacPermissionPreflight", "AXIsProcessTrustedWithOptions",
    "CGRequestScreenCaptureAccess", "Privacy_Accessibility",
    "Privacy_ScreenCapture", "didBecomeActiveNotification",
    "promptIfMissing()", "never the screen",
  ]) assert.ok(swift.includes(pin), `missing ${pin}`);
  // Gmail setup + Add an account trigger the popup
  assert.ok(swift.split("MacPermissionPreflight.promptIfMissing()").length - 1 >= 2);
  // stale-TCC guidance: toggle-on-but-untrusted => remove/re-add
  assert.ok(swift.includes("stale grant from a previous GUS build"));
  assert.ok(swift.includes("minus button to remove it"));
  assert.ok(swift.includes("com.startekenterprises.gus.machost"));
  const dmg = read("hosts/mac-app/build-dmg.sh");
  assert.ok(dmg.includes("GUS_CODESIGN_IDENTITY"));
  assert.ok(dmg.includes("Apple Development:"));
  assert.ok(dmg.includes("--identifier com.startekenterprises.gus.machost"));
  assert.ok(!dmg.includes("codesign --force --deep --sign -"));
  const helper = read("hosts/mac-app/Sources/GusMacHost/Accessibility.swift");
  assert.ok(helper.includes("AXIsProcessTrusted=false in GusMacHost"));
  assert.ok(helper.includes("click minus to remove it"));
});
