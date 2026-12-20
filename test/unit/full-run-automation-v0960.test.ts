/**
 * v0.96.0: watch graphic export crash fix (inline preview, no
 * sheet from the filtered list), Presenter self-recording +
 * auto-playing Full run, and the morning-brief automation
 * (EventKit read-only, confirm-before-create, receipt).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");
const watch = read("apps/ios/App/WatchFaceView.swift");
const presenter = read("apps/ios/App/PresenterView.swift");
const brief = read("apps/ios/App/MorningBriefView.swift");
const plist = read("apps/ios/Info.plist");

test("watch face preview is inline — no sheet door from the list", () => {
  assert.ok(!watch.includes(".sheet("));
  assert.ok(watch.includes("Inline preview (v0.96.0"));
  assert.ok(watch.includes('boardImageBreadcrumb("face-preview-'));
  assert.ok(watch.includes('boardImageBreadcrumb("face-save-start-'));
  assert.ok(watch.includes("Task.detached"));
});

test("presenter records itself and shares the clip", () => {
  assert.ok(presenter.includes("import ReplayKit"));
  assert.ok(presenter.includes("RPScreenRecorder.shared()"));
  assert.ok(presenter.includes("recorder.isAvailable"));
  assert.ok(presenter.includes("stopRecording(withOutput:"));
  assert.ok(presenter.includes("ShareLink(item: recordedURL)"));
  assert.ok(presenter.includes("post it to TikTok") || presenter.includes("posts it to TikTok"));
});

test("full run chains qa, persona, shield, automation, receipt", () => {
  assert.ok(presenter.includes('id: "full-run"'));
  for (const stage of [".qa", ".avatar", ".shieldSample", ".automation", ".receipt"]) {
    assert.ok(presenter.includes(`stage: ${stage}`), stage);
  }
  assert.ok(presenter.includes("autoPlaying"));
  assert.ok(presenter.includes("MorningBriefView()"));
});

test("morning brief is read-only plus one confirmed write", () => {
  assert.ok(brief.includes("requestFullAccessToEvents"));
  assert.ok(brief.includes("requestFullAccessToReminders"));
  assert.ok(brief.includes("predicateForEvents"));
  assert.ok(brief.includes("predicateForIncompleteReminders"));
  assert.ok(brief.includes("confirmReminder()"));
  assert.ok(brief.includes("Create reminder"));
  assert.ok(brief.includes("Automation receipt"));
  assert.ok(brief.includes("openSettingsURLString"));
  assert.ok(!brief.includes("MFMessageCompose"));
});

test("usage descriptions ship in the bundle plist", () => {
  for (const key of ["NSCalendarsFullAccessUsageDescription",
                     "NSRemindersFullAccessUsageDescription"]) {
    assert.ok(plist.includes(key), key);
  }
});

test("version spots read 0.96.0", () => {
  assert.ok(read("package.json").includes('"version": "0.96.0"'));
  assert.ok(read("packages/shared/src/version.ts").includes('"0.96.0"'));
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.96\.0;/g) ?? []).length, 8);
});
