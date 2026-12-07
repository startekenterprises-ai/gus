/**
 * v0.58.1: About moves to the bottom of Settings, and
 * the download trail surfaces there.
 *
 * Glenn's direction (2026-12-04, with Perplexity's
 * Settings as the model): About lives inside Settings at
 * the bottom — support/diagnostic rows first, a centered
 * version line at the very end. And the Smarter-brain
 * download that keeps dying at "checking it over" is
 * still undiagnosed after two code audits, so the stage
 * breadcrumb file v0.56.2 started writing
 * (download-trail.txt, DownloadTrail in
 * ModelDownloader.swift) gets a readout on that same
 * About surface: the next crash becomes a screenshot,
 * the About-log loop this project already uses for
 * voice diagnostics.
 *
 * What is pinned here:
 *  - AboutSection is the Settings form's FINAL section:
 *    its call site sits after the Sign out section, and
 *    no further Section stands between it and the form's
 *    navigation title.
 *  - The centered version line at the section's foot is
 *    built from the bundle's short version — never a
 *    hardcoded string (the ui-copy-versions pins guard
 *    the same rule from the other side).
 *  - The old About door is GONE: ChatView carries no
 *    About sheet, no About state, no About label, and no
 *    AboutSection() — Settings is the only path.
 *  - The Download log block reads the trail through
 *    DownloadTrail.recentLines, renders the tail
 *    monospaced under its plain caption, and shows the
 *    empty-state line when no trail exists yet.
 *  - Both log reads happen on appear — the section never
 *    shows a cached value.
 *  - The voice record's behavior is preserved verbatim:
 *    same log, same last-six-lines treatment, read on
 *    appear.
 *
 * v0.60.0: the photo path's record joins the section —
 * the Vision log block, the Download log's twin: the
 * vision trail's tail (vision-trail.txt, VisionTrail in
 * VisionEngine.swift) monospaced under its plain
 * caption, its own empty state, read on appear like the
 * others. Vision's field failure through v0.59.0 left
 * no trace anywhere; now a refused or failed photo turn
 * names its stage here.
 *
 * v0.71.1: the Version row returns to the section's
 * head, above Build — the same bundleVersion value the
 * centered foot line shows. v0.62.0 had cut the row as
 * a duplicate; in the field, checking the installed
 * build meant scrolling past all three logs to the
 * very bottom, so the row is back and the foot line
 * stays as it was.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const settingsView = read("apps/ios/App/SettingsView.swift");
const chatView = read("apps/ios/App/ChatView.swift");
const downloader = read("apps/ios/Shared/ModelDownloader.swift");
const visionEngine = read("apps/ios/Shared/VisionEngine.swift");

const aboutAt = settingsView.indexOf("struct AboutSection: View");
const about = settingsView.slice(aboutAt);

test("about: the FINAL section of Settings, after Sign out", () => {
  assert.ok(aboutAt >= 0, "AboutSection lives in SettingsView");
  const callAt = settingsView.indexOf("AboutSection()");
  const signOutAt = settingsView.indexOf('Text("Sign out")');
  assert.ok(callAt >= 0 && signOutAt >= 0, "both landmarks exist");
  assert.ok(callAt > signOutAt,
    "the About call site stands after the Sign out section");
  const tail = settingsView.slice(callAt, settingsView.indexOf('.navigationTitle("Settings")'));
  assert.ok(!tail.includes("Section {"),
    "no section follows About before the form's navigation title");
  assert.ok(callAt < aboutAt,
    "the call site precedes the section's own definition");
});

test("about: centered version line at the very bottom, bundle-sourced", () => {
  assert.ok(about.includes('Text("GUS v\\(bundleVersion)")'),
    "the footer's version line names the app and the version");
  assert.ok(about.includes(".multilineTextAlignment(.center)"),
    "the version line is centered, Perplexity-style");
  assert.ok(about.includes('Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")'),
    "the version comes from the bundle, never a literal");
  assert.ok(about.includes('Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion")'),
    "the Build row still reads the bundle too");
});

test("about: the Version row stands first, above Build, bundle-sourced (v0.71.1)", () => {
  const versionAt = about.indexOf('Text("Version")');
  const buildAt = about.indexOf('Text("Build")');
  assert.ok(versionAt >= 0 && buildAt > versionAt,
    "Version is the section's first row, Build below it — no scroll to check the build");
  assert.ok(about.includes("Text(bundleVersion)"),
    "the row shows the same bundleVersion the centered footer line uses");
});

test("about: Chat carries no About path anymore — one door only", () => {
  assert.ok(!chatView.includes("AboutSection()"),
    "Chat no longer presents the About section");
  assert.ok(!chatView.includes("showAbout"), "no About sheet state");
  assert.ok(!chatView.includes('Label("About", systemImage: "info.circle")'),
    "no About row in the drawer or anywhere in Chat");
  assert.ok(!chatView.includes(".sheet(isPresented: $showAbout)"),
    "no About sheet presentation");
});

test("download log: the trail's tail, monospaced, under its plain caption", () => {
  assert.ok(about.includes('Text("Download log")'), "the block is titled");
  assert.ok(about.includes(
    "If a brain download stops or the app closes, the last line here shows how far it got."),
    "the plain caption rides with the block");
  assert.ok(about.includes('Text("No downloads yet on this iPhone.")'),
    "the empty state covers a phone with no trail file yet");
  assert.ok(about.includes(".font(.caption2.monospaced())"),
    "the trail lines render monospaced, like a log");
  assert.ok(about.includes("downloadLogLines.enumerated()"),
    "the block renders the lines it read");
});

test("download log: DownloadTrail reads download-trail.txt and returns its tail", () => {
  assert.ok(downloader.includes("static func recentLines(limit: Int) -> [String]"),
    "the trail has a reader beside its writer");
  const reader = downloader.slice(downloader.indexOf("static func recentLines"));
  assert.ok(reader.includes('appendingPathComponent("download-trail.txt")'),
    "the reader opens the same file the writer appends to");
  assert.ok(reader.includes("lines.suffix(limit)"),
    "the reader returns the tail, not the whole file");
});

test("vision log: the trail's tail, monospaced, under its plain caption", () => {
  assert.ok(about.includes('Text("Vision log")'), "the block is titled");
  assert.ok(about.includes(
    "If a photo doesn't get an answer, the last line here shows how far looking at it got."),
    "the plain caption rides with the block");
  assert.ok(about.includes('Text("No photos have been looked at on this iPhone yet.")'),
    "the empty state covers a phone with no trail file yet");
  assert.ok(about.includes("visionLogLines.enumerated()"),
    "the block renders the lines it read");
});

test("vision log: VisionTrail reads vision-trail.txt and returns its tail", () => {
  assert.ok(visionEngine.includes("static func recentLines(limit: Int) -> [String]"),
    "the trail has a reader beside its writer");
  const reader = visionEngine.slice(visionEngine.indexOf("enum VisionTrail"));
  assert.ok(reader.includes('appendingPathComponent("vision-trail.txt")'),
    "the reader opens the same file the writer appends to");
  assert.ok(reader.includes("lines.suffix(limit)"),
    "the reader returns the tail, not the whole file");
});

test("about: all three logs are read on appear — nothing cached", () => {
  assert.ok(about.includes("voiceLogLines = VoiceFailureLog.shared.recentLines"),
    "the voice record is read on appear, as before");
  assert.ok(about.includes("downloadLogLines = DownloadTrail.recentLines(limit: 12)"),
    "the trail is read on appear, capped at the last dozen lines");
  assert.ok(about.includes("visionLogLines = VisionTrail.recentLines(limit: 12)"),
    "the vision trail is read on appear, capped at the last dozen lines");
  // The voice block's treatment is unchanged: last six
  // lines, shown only when there are lines to show.
  assert.ok(about.includes("voiceLogLines.suffix(6)"),
    "the voice record still shows its last six lines");
});
