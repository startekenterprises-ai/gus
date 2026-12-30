/**
 * v0.100.21 Gmail setup scroll (Glenn field): Mac 100.2
 * Gmail row was no longer gray, but Set up opened the
 * section below the catalog off-screen — click looked
 * dead. Set up/Manage and Add an account now scroll to
 * the Gmail section/setup form and flash a highlight.
 * Audit: other rows jump to their own Settings section
 * or are plain "Coming" text — Gmail was the only
 * below-the-fold opener.
 * NOTE: pin tests pin source text — they do not
 * typecheck Swift. Glenn's Mac build is the Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");
const conn = () =>
  read("hosts/mac-app/Sources/GusApp/SettingsConnectors.swift");

test("version 0.100.21 in every spot, build 87", () => {
  assert.ok(read("package.json").includes('"version": "0.100.38"'));
  assert.ok(
    read("packages/shared/src/version.ts").includes(
      'GUS_VERSION = "0.100.38"',
    ),
  );
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.38;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 115;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.38"').length - 1, 2);
});

test("gmail Set up/Manage scrolls to section with highlight", () => {
  const s = conn();
  assert.ok(s.includes("ScrollViewReader { proxy in"));
  assert.ok(s.includes("model.gmailShowSetup = true\n                                scrollToGmail(proxy)"));
  assert.ok(s.includes(".id(Self.gmailSectionID)"));
  assert.ok(s.includes("proxy.scrollTo(setup ? Self.gmailSetupID"));
  assert.ok(s.includes("gmailHighlighted = true"));
  assert.ok(s.includes("highlighted: gmailHighlighted"));
});

test("Add an account scrolls to the setup form", () => {
  const s = conn();
  assert.ok(s.includes("if model.gmailShowSetup { onSetupOpened?() }"));
  assert.ok(s.includes("scrollToGmail(proxy, setup: true)"));
  assert.ok(s.includes(".id(SettingsConnectorsView.gmailSetupID)"));
});

test("audit: other rows jump sections or say Coming", () => {
  const s = conn();
  for (const target of [".telegram", ".phone", ".provider",
                        ".delegates", ".orchestration"]) {
    assert.ok(s.includes(`setupSection: ${target}`), target);
  }
  assert.equal(s.split('setupLabel: "Coming"').length - 1, 2);
  assert.ok(s.includes("the only row opening content below the fold"));
});
