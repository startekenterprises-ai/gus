/**
 * v0.100.4 "Communications" (Glenn 2026-12-24, board row 19270):
 * Gmail under Productivity gets a real setup pane — guided OAuth,
 * fields straight to vault, multi-account + default send-from,
 * per-account Once/Always/Never permissions, background sync,
 * disconnect one / disconnect all with names. Hard lines stated
 * and enforced: deletes/bulk/first-time recipient always prompt
 * (policy.ts), Never refuses in the service, no credential =
 * not connected and zero requests.
 * NOTE: pin tests pin source text — they do not typecheck Swift.
 * Glenn's Mac archive is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  GmailAccountStore, GmailDirectory, GmailService, MockGmailTransport,
  GMAIL_HARD_LINES, defaultGmailPermissions, gmailAccountId,
  gmailPermissionForTool, gmailVaultNameFor,
} from "../../packages/control-plane/src/gmail.js";

const read = (p: string) => readFileSync(p, "utf8");

test("version 0.100.4 in every spot, build 81", () => {
  assert.ok(read("package.json").includes('"version": "0.100.4"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.4"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.4;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 81;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.4"').length - 1, 2);
});

test("gmail row is a real setup flow, not a gray label", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift");
  assert.ok(!mac.includes("Set up on this Mac"));
  assert.ok(mac.includes('section: "Productivity"'));
  assert.ok(mac.includes("GmailSection(model: model,"));
  assert.ok(mac.includes("onGmailSetup"));
  // Guided steps in plain words.
  for (const s of ["Gmail API", "In production", "Desktop app",
                   "gmail.modify", "never shown back"]) {
    assert.ok(mac.includes(s), s);
  }
  // Fields straight to vault, cleared on send.
  const model = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
  assert.ok(model.includes('act("/api/gmail/accounts"'));
  assert.ok(model.includes('gmailClientSecret = ""'));
});

test("multi-account, permissions, disconnect surfaces exist", () => {
  const mac = read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift");
  for (const s of ["Default send-from", "Make default", "Test connection",
                   "Disconnect all Gmail accounts", "Background sync",
                   "Read", "Write / delete", '"Once"', '"Always"', '"Never"',
                   "readDrafts", "searchEmails", "sendEmails", "moveTrash",
                   "unsubscribeEmails", "markRead", "importEmails"]) {
    assert.ok(mac.includes(s), s);
  }
  const server = read("packages/panel/src/server.ts");
  for (const s of ["/api/gmail/accounts", "/api/gmail/disconnect-all",
                   "gmailAddAccount", "gmailDisconnect", "gmailSetPermissions"]) {
    assert.ok(server.includes(s), s);
  }
  const main = read("packages/control-plane/src/main.ts");
  assert.ok(main.includes("gmail-receipts.jsonl"));
  assert.ok(main.includes("transportForAccount"));
  assert.ok(read("packages/panel/src/help.ts").includes('id: "gmail-accounts"'));
});

test("account registry: ids, vault names, default, resolve, remove", () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-gmail-"));
  const store = new GmailAccountStore(join(dir, "gmail-accounts.json"));
  assert.equal(gmailAccountId("StarTek"), "startek");
  assert.equal(gmailAccountId("floridahousewares@gmail.com"), "floridahousewares");
  assert.equal(gmailVaultNameFor("startek"), "gmail-oauth-startek");
  const mk = (id: string, label: string) => ({
    id, label, vaultName: gmailVaultNameFor(id),
    permissions: defaultGmailPermissions(), backgroundSync: false,
  });
  store.upsert(mk("startek", "StarTek"), true);
  store.upsert(mk("floridahousewares", "Florida Housewares"), false);
  assert.equal(store.resolve()?.id, "startek");
  assert.equal(store.resolve("Florida Housewares")?.id, "floridahousewares");
  const { removed, data } = store.remove("startek");
  assert.equal(removed?.label, "StarTek");
  assert.equal(data.defaultAccountId, "floridahousewares");
});

test("permission mapping + hard lines", () => {
  assert.equal(gmailPermissionForTool("gmail_send"), "sendEmails");
  assert.equal(gmailPermissionForTool("gmail_delete"), "moveTrash");
  assert.equal(gmailPermissionForTool("gmail_search"), "searchEmails");
  const lines = GMAIL_HARD_LINES.join(" ");
  assert.ok(lines.includes("Deletes always prompt"));
  assert.ok(lines.includes("Bulk actions always prompt"));
  assert.ok(lines.includes("first-time recipient always prompts"));
  assert.ok(lines.includes("receipt naming the account"));
});

test("service: no credential = refused, zero transport calls", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-gmail-"));
  const transport = new MockGmailTransport();
  const svc = new GmailService(transport, {
    directory: new GmailDirectory(join(dir, "dir.json")),
    accounts: new GmailAccountStore(join(dir, "accounts.json")),
    vault: { has: () => false } as never,
  });
  const r = await svc.execute("job1", "gmail_search", { query: "x" });
  assert.equal(r.ok, false);
  assert.ok(r.summary.includes("not connected"));
  assert.equal(transport.sent.length, 0);
});

test("service: Never refuses; account named in outcome", async () => {
  const dir = mkdtempSync(join(tmpdir(), "gus-gmail-"));
  const store = new GmailAccountStore(join(dir, "accounts.json"));
  const perms = defaultGmailPermissions();
  perms.sendEmails = "never";
  store.upsert({
    id: "startek", label: "StarTek", email: "a@example.com",
    vaultName: "gmail-oauth-startek", permissions: perms,
    backgroundSync: false,
  }, true);
  const transport = new MockGmailTransport();
  const svc = new GmailService(transport, {
    directory: new GmailDirectory(join(dir, "dir.json")),
    accounts: store,
    transportForAccount: () => transport,
  });
  const refused = await svc.execute("job2", "gmail_send",
    { to: ["b@example.com"], subject: "hi", body: "hello" });
  assert.equal(refused.ok, false);
  assert.ok(refused.summary.includes("Never"));
  assert.equal(transport.sent.length, 0);
  const draft = await svc.execute("job3", "gmail_draft",
    { to: ["b@example.com"], subject: "hi", body: "hello" });
  assert.equal(draft.ok, true);
  assert.ok(draft.summary.startsWith("[Gmail account: StarTek"));
});

test("CallView body split for Swift type-checker (archive fix)", () => {
  const c = read("apps/ios/App/CallView.swift");
  // body is a thin NavigationStack; stage/lifecycle/presentation
  // are distinct sub-expressions so no single expression carries
  // the whole modifier chain (v0.100.1 archive timeout at :522).
  assert.ok(c.includes("NavigationStack {\n            callScreen\n        }"));
  assert.ok(c.includes("private var callStage: some View"));
  assert.ok(c.includes("private func callLifecycle<Content: View>"));
  assert.ok(c.includes("private func callPresentationPartOne<Content: View>"));
  assert.ok(c.includes("private func callPresentationPartTwo<Content: View>"));
  // Captions publish observers survive the split.
  assert.ok(c.includes("WatchBridge.shared.publishPhoneCall("));
  assert.ok(c.includes(".onChange(of: call.liveReplyText)"));
});

test("board decode tolerant: envelope, flexible fields, plain error", () => {
  for (const p of ["hosts/mac-app/Sources/GusApp/BoardView.swift",
                   "apps/ios/App/BoardView.swift"]) {
    const c = read(p);
    assert.ok(c.includes("case endeavors, result, data, items, rows"), p);
    assert.ok(c.includes("flexInt(c, .id)"), p);
    assert.ok(c.includes("flexInt(c, .priority)"), p);
    assert.ok(c.includes("flexInt(c, .parent_id)"), p);
    assert.ok(c.includes('split(separator: ",")'), p); // owners string
    assert.ok(c.includes("case badShape(String)"), p);
    assert.ok(c.includes("board data shape wasn't recognized"), p);
    assert.ok(c.includes("top-level keys: "), p);
    assert.ok(!c.includes("return try JSONDecoder().decode(["), p);
  }
});

test("Mac Board promoted to main rail section, full-size portals", () => {
  const root = read("hosts/mac-app/Sources/GusApp/RootView.swift");
  assert.ok(root.includes('label: "Board"'));
  assert.ok(root.includes("model.section != .board")); // sidebar stands down
  const sidebar = read("hosts/mac-app/Sources/GusApp/SidebarView.swift");
  assert.ok(!sidebar.includes("BoardTabView()")); // not buried in 304pt rail
  const board = read("hosts/mac-app/Sources/GusApp/BoardView.swift");
  assert.ok(board.includes(".frame(maxWidth: .infinity, maxHeight: .infinity)"));
  assert.ok(board.includes("onDisable"));
});
