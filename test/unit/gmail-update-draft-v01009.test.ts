/**
 * v0.100.14 (Glenn field, 2026-12-24): GUS found the Jared draft
 * but had no draft-edit tool, so the closing disclosure line
 * ("Sent by GUS, my AI agent employee assistant, on my behalf.")
 * could not be added and the draft sat unsent. Pins:
 *  - gmail_update_draft in BOTH brain catalogs + disclosure flow
 *    guidance (update, then send_draft).
 *  - appendText edits in place, recipients/subject preserved,
 *    verified, receipt; then send_draft sends the edited draft.
 *  - body replace + subject change work; ambiguous/no change,
 *    unknown draft refuse, changing nothing.
 *  - attachments / HTML drafts refuse loudly naming why —
 *    an edit must never silently drop a resume.
 *  - Shield-blocked existing content refuses; secret-guard
 *    refuses a bad append.
 *  - policy: write class, parks with exact change; approval
 *    summary shows the exact appended text.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  GmailDirectory, GmailService, MockGmailTransport, isGmailTool,
  gmailPermissionForTool, GMAIL_TOOL_CLASSES, appendToRawMessage,
} from "../../packages/control-plane/src/gmail.js";
import { NATIVE_TOOLS } from "../../packages/control-plane/src/providers.js";
import { PolicyStore } from "../../packages/control-plane/src/policy.js";
import { describeAction } from "../../packages/control-plane/src/approvals.js";

const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const DISCLOSURE = "Sent by GUS, my AI agent employee assistant, on my behalf.";

test("version 0.100.14 build 87", () => {
  assert.ok(read("package.json").includes('"version": "0.100.14"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.14;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 91;").length - 1, 8);
});

test("catalogs + guidance carry gmail_update_draft", () => {
  assert.ok(NATIVE_TOOLS.map((t) => t.tool).includes("gmail_update_draft"));
  assert.ok(isGmailTool("gmail_update_draft"));
  assert.equal(GMAIL_TOOL_CLASSES.gmail_update_draft, "write");
  assert.equal(gmailPermissionForTool("gmail_update_draft"), "draftEmails");
  const providers = read("packages/control-plane/src/providers.ts");
  assert.ok(providers.includes('- gmail_update_draft {"draftId"'));
  assert.ok(providers.split("gmail_update_draft with appendText, then gmail_send_draft").length - 1 >= 2);
});

function svc() {
  const transport = new MockGmailTransport();
  const directory = new GmailDirectory(join(mkdtempSync(join(tmpdir(), "gus-")), "dir.json"));
  return { transport, svc: new GmailService(transport, { directory }) };
}

async function draftIdOf(s: GmailService): Promise<string> {
  const list = await s.execute("j", "gmail_list_drafts", { query: "" });
  return /draftId=(\S+)/.exec(list.summary)![1];
}

test("append disclosure -> verified receipt -> send edited draft", async () => {
  const { transport, svc: s } = svc();
  await s.execute("j", "gmail_draft", {
    to: ["jml2442@gmail.com"], subject: "Resumes for a look",
    body: "Jared — two versions for your critique. Thanks!",
  });
  const draftId = await draftIdOf(s);
  const edited = await s.execute("j", "gmail_update_draft", { draftId, appendText: DISCLOSURE });
  assert.equal(edited.ok, true, edited.summary);
  assert.match(edited.summary, /updated and verified/);
  assert.match(edited.summary, /receipt:/);
  assert.ok(edited.summary.includes("jml2442@gmail.com"));
  assert.equal(transport.sent.length, 0, "edit alone sends nothing");
  const sent = await s.execute("j", "gmail_send_draft", {
    draftId, to: ["jml2442@gmail.com"], subject: "Resumes for a look",
  });
  assert.equal(sent.ok, true, sent.summary);
  assert.equal(transport.sent.length, 1);
  assert.ok(transport.sent[0].body.includes("two versions for your critique"));
  assert.ok(transport.sent[0].body.trimEnd().endsWith(DISCLOSURE));
  assert.equal(transport.sent[0].subject, "Resumes for a look");
});

test("replace body + subject; refusals change nothing", async () => {
  const { transport, svc: s } = svc();
  await s.execute("j", "gmail_draft", { to: ["a@example.com"], subject: "Old", body: "old body" });
  const draftId = await draftIdOf(s);
  for (const args of [
    { draftId, appendText: "x", body: "y" },   // ambiguous
    { draftId },                                // no change
    { draftId: "nope", appendText: "x" },       // unknown
    { appendText: "x" },                        // no draftId
  ]) {
    const r = await s.execute("j", "gmail_update_draft", args);
    assert.equal(r.ok, false, JSON.stringify(args));
    assert.equal(r.refused, true);
  }
  const r = await s.execute("j", "gmail_update_draft", {
    draftId, body: "new body", subject: "New subject",
  });
  assert.equal(r.ok, true, r.summary);
  const after = await transport.getDraft(draftId);
  assert.equal(after?.body, "new body");
  assert.equal(after?.subject, "New subject");
  assert.deepEqual(after?.to, ["a@example.com"]);
});

test("attachment append preserves files; body replace + HTML refuse", async () => {
  const { transport, svc: s } = svc();
  const made = await transport.createDraft({ to: ["jml2442@gmail.com"], subject: "Resumes", body: "hi Jared" });
  const stored = (transport as unknown as { messages: Map<string, Record<string, unknown>> })
    .messages.get(made.messageId)!;
  stored.attachments = ["resume-v1.pdf", "resume-v2.pdf"];
  const ok = await s.execute("j", "gmail_update_draft", { draftId: made.draftId, appendText: DISCLOSURE });
  assert.equal(ok.ok, true, ok.summary);
  assert.ok(ok.summary.includes("resume-v1.pdf") && ok.summary.includes("preserved"));
  const after = await transport.getDraft(made.draftId);
  assert.ok(after?.body.trimEnd().endsWith(DISCLOSURE));
  assert.deepEqual(after?.attachments, ["resume-v1.pdf", "resume-v2.pdf"]);
  const bad = await s.execute("j", "gmail_update_draft", { draftId: made.draftId, body: "replace all" });
  assert.equal(bad.ok, false);
  assert.match(bad.summary, /only an appendText edit can preserve/);

  const made2 = await transport.createDraft({ to: ["a@example.com"], subject: "Hi", body: "hello" });
  const stored2 = (transport as unknown as { messages: Map<string, Record<string, unknown>> })
    .messages.get(made2.messageId)!;
  stored2.hasHtml = true;
  const html = await s.execute("j", "gmail_update_draft", { draftId: made2.draftId, appendText: DISCLOSURE });
  assert.equal(html.ok, false);
  assert.match(html.summary, /HTML body an edit cannot preserve safely/);
  assert.equal((await transport.getDraft(made2.draftId))?.body, "hello");
});

test("raw MIME append: attachment part byte-identical, html alternative refused", () => {
  const attB64 = Buffer.from("PDFBYTES-resume").toString("base64");
  const raw = [
    "To: jml2442@gmail.com", "Subject: Resumes", "MIME-Version: 1.0",
    'Content-Type: multipart/mixed; boundary="BB"', "",
    "--BB", 'Content-Type: text/plain; charset="UTF-8"', "",
    "hi Jared", "",
    "--BB", 'Content-Type: application/pdf; name="resume.pdf"',
    'Content-Disposition: attachment; filename="resume.pdf"',
    "Content-Transfer-Encoding: base64", "", attB64, "",
    "--BB--", "",
  ].join("\r\n");
  const edited = appendToRawMessage(raw, DISCLOSURE);
  assert.ok(edited.includes(attB64), "attachment bytes untouched");
  assert.ok(edited.includes('filename="resume.pdf"'));
  const plainPart = edited.split("--BB")[1];
  const decoded = Buffer.from(plainPart.split("\r\n\r\n")[1].replace(/\s+/g, ""), "base64").toString("utf8");
  assert.ok(decoded.includes("hi Jared") && decoded.trimEnd().endsWith(DISCLOSURE));
  assert.throws(() => appendToRawMessage(
    raw.replace("multipart/mixed", "multipart/alternative"), DISCLOSURE), /not safely editable/);
});

test("shield-blocked existing content and secret append refuse", async () => {
  const transport = new MockGmailTransport();
  const directory = new GmailDirectory(join(mkdtempSync(join(tmpdir(), "gus-")), "dir.json"));
  const shield = {
    scanSurface: async () => ({ action: "block" as const, scanned: true, detail: "blocked" }),
  };
  const s = new GmailService(transport, { directory, shield });
  const made = await transport.createDraft({ to: ["a@example.com"], subject: "Hi", body: "hello" });
  const r = await s.execute("j", "gmail_update_draft", { draftId: made.draftId, appendText: DISCLOSURE });
  assert.equal(r.ok, false);
  assert.match(r.summary, /Agent-Shield/);
  assert.equal((await transport.getDraft(made.draftId))?.body, "hello");

  const open = new GmailService(transport, { directory });
  const bad = await open.execute("j", "gmail_update_draft", {
    draftId: made.draftId, appendText: "key: sk-ant-api03-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA",
  });
  assert.equal(bad.ok, false, bad.summary);
  assert.match(bad.summary, /secret-guard/);
  assert.equal((await transport.getDraft(made.draftId))?.body, "hello");
});

test("policy parks write with exact change; approval shows it", () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-"));
  const store = new PolicyStore(join(dir, "policy.json"));
  const c = store.classify({
    tool: "gmail_update_draft", declaredClass: "write",
    args: { draftId: "d1", appendText: DISCLOSURE },
  });
  assert.equal(c.action, "needs-approval");
  assert.equal(c.effectiveClass, "write");
  assert.ok(c.reason.includes(DISCLOSURE), c.reason);
  const summary = describeAction("gmail_update_draft", { draftId: "d1", appendText: DISCLOSURE });
  assert.ok(summary.includes("d1") && summary.includes(DISCLOSURE), summary);
});
