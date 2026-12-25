/**
 * v0.92.12: watch polish deferred from v0.92.11.
 *
 * Glenn, on the wrist: the display board worn as
 * jewelry should be able to stay showing (always-on
 * toggle, battery cost named); the communicator mic
 * button should be a Mute toggle, not push-to-talk;
 * the bottom three buttons sat slightly off-center.
 *
 * Honest watchOS limit, pinned in copy: no app can
 * force the screen bright or stop the wrist-down dim.
 * Keep-showing is a frontmost extended-runtime session
 * (self-care, renewed while shown) plus full contrast
 * through the dimmed-luminance state.
 *
 * Swift is text-pinned (the local suite does not compile
 * Swift; Glenn's archive is that gate).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const view = read("apps/ios/Watch/WatchCommunicatorView.swift");
const model = read("apps/ios/Watch/WatchCommunicatorModel.swift");

test("display board keep-showing: toggle persisted, default off, honest battery copy", () => {
  assert.match(view, /Toggle\("Keep showing", isOn: \$model\.boardAlwaysOn\)/);
  assert.match(
    view,
    /watchOS still dims the screen on its own schedule — no app can force it bright\. Uses more battery\./,
    "the toggle names the watchOS limit and the battery cost");
  assert.match(model, /@Published var boardAlwaysOn: Bool/);
  assert.match(model, /WatchLink\.boardAlwaysOnDefaultsKey/);
  assert.match(
    read("apps/ios/WatchShared/WatchCommunicator.swift"),
    /static let boardAlwaysOnDefaultsKey = "gus\.watch\.boardAlwaysOn"/);
  // Default off: bool(forKey:) reads false when unset.
  assert.match(model, /\.bool\(forKey: WatchLink\.boardAlwaysOnDefaultsKey\) \?\? false/);
});

test("keep-showing runs a frontmost extended-runtime session only while the board is shown", () => {
  assert.match(view, /\.onAppear \{ model\.boardAppeared\(\) \}/);
  assert.match(view, /\.onDisappear \{ model\.boardDisappeared\(\) \}/);
  assert.match(model, /let session = WKExtendedRuntimeSession\(\)/);
  assert.match(model, /session\.delegate = self/);
  assert.match(model, /session\.start\(\)/);
  assert.match(model, /boardSession\?\.invalidate\(\)/);
  // Renewal before expiry, invalidation in plain words.
  assert.match(model, /extendedRuntimeSessionWillExpire/);
  assert.match(model, /watchOS ended keep-showing/);
  assert.match(model, /WKExtendedRuntimeSessionDelegate/);
  // The background mode rides a merge-base plist at
  // apps/ios/ (outside the Watch synchronized group);
  // INFOPLIST_KEY_WKBackgroundModes would be dropped.
  const plist = read("apps/ios/WatchInfo.plist");
  assert.match(plist, /<key>WKBackgroundModes<\/key>/);
  assert.match(plist, /<string>self-care<\/string>/);
  const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal((pbxproj.match(/INFOPLIST_FILE = WatchInfo\.plist;/g) ?? []).length, 2,
    "Watch Debug+Release merge the background mode");
  assert.ok(!pbxproj.includes("INFOPLIST_KEY_WKBackgroundModes"),
    "no silently-dropped build setting");
});

test("keep-showing holds full contrast through the wrist-down dim", () => {
  assert.match(view, /@Environment\(\\\.isLuminanceReduced\)/);
  assert.match(view, /model\.boardAlwaysOn \? \.white : \.primary/);
  assert.match(view, /luminanceReduced && !model\.boardAlwaysOn \? 0\.8 : 1/);
});

test("mic button is a Mute toggle: stops recording, clear state, unmute resumes", () => {
  assert.match(view, /model\.muted \? "mic\.slash\.fill" : "mic\.fill"/);
  assert.match(view, /tint: model\.muted \? \.red : \.orange/);
  assert.match(view, /label: model\.muted \? "Unmute" : "Mute"/);
  assert.match(view, /model\.toggleMute\(\)/);
  assert.ok(!view.includes('label: "Talk"'), "push-to-talk Talk button is gone");
  // Clear muted state: pill + status line.
  assert.match(view, /if model\.muted \{/);
  assert.match(view, /Text\("Muted"\)/);
  assert.match(model, /Muted — tap the mic to talk/);
  assert.match(view, /model\.errorLine \?\? model\.statusLabel/);
  // Muting stops the recorder; listening never starts muted.
  assert.match(model, /func toggleMute\(\) \{/);
  assert.match(model, /muted\.toggle\(\)/);
  assert.match(model, /guard callActive, !muted else \{ return \}/);
  assert.match(model, /guard let self, !self\.muted, let persona = self\.callPersona/);
  // Unmute resumes a live idle call; End/fail reset mute.
  assert.match(model, /\} else if callActive && phase == \.idle \{\s*\n\s*beginListening\(\)/);
  assert.equal((model.match(/muted = false/g) ?? []).length, 3,
    "endCall and fail both clear mute");
  // End/Chat unchanged.
  assert.match(view, /systemName: "phone\.down\.fill", tint: \.red, label: "End call"/);
  assert.match(view, /systemName: "bubble\.left\.fill", tint: \.blue, label: "Chat"/);
});

test("bottom three buttons centered exactly", () => {
  assert.match(view, /\.frame\(maxWidth: \.infinity, alignment: \.center\)/);
});

test("help copy matches: Mute button, keep-showing limit named", () => {
  const entry = HELP_ENTRIES.find((e) => e.id === "watch-communicator");
  assert.ok(entry);
  assert.match(entry!.tip, /Call, Chat, and Mute/);
  assert.match(entry!.body, /mic button is push-to-talk/);
  assert.match(entry!.body, /no app can force it bright/);
  assert.match(entry!.body, /dead-center/);
});

test("version 0.100.15 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.15"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.15/);
  assert.equal((read("site-facts.json").match(/0\.100\.15/g) ?? []).length, 2);
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.100\.15/g) ?? []).length, 8);
});

test("board Image mode: picked on iPhone, synced by revision, full-screen on wrist", () => {
  const face = read("apps/ios/App/WatchFaceView.swift");
  assert.match(face, /import PhotosUI/);
  assert.match(face, /struct BoardImagePickerRow: View/); // v0.96.6 inline row
  assert.match(face, /Display board image — pick photo or logo/);
  assert.match(face, /Remove display board image/);
  assert.match(face, /kCGImageSourceThumbnailMaxPixelSize: 512/, "downscaled to wrist size (v0.93.8 ImageIO)");
  assert.match(face, /WatchBridge\.shared\.syncBoardImage/);
  const bridge = read("apps/ios/App/WatchBridge.swift");
  assert.match(bridge, /func syncBoardImage\(revision: Int, jpeg: Data\?, force: Bool = false\)/);
  assert.match(bridge, /WatchLink\.boardImageFileKind/);
  assert.match(read("apps/ios/App/WatchSnapshotBuilder.swift"), /syncBoardImage\(/);
  assert.match(view, /case image = "Image"/);
  assert.match(view, /model\.boardImageData/);
  assert.match(view, /Pick a board image on iPhone: Settings → Watch face/);
  assert.match(model, /kind == WatchLink\.boardImageFileKind/);
  assert.match(model, /sanitizedBoardImage\(raw\)/,
    "empty data at a newer revision removes it");
});

test("tap-to-talk toggles: defaults double-tap on, long-press off, chirp on; persisted", () => {
  assert.match(model, /doubleTapCall = defaults\?\.object\(forKey: WatchLink\.doubleTapCallDefaultsKey\) as\? Bool \?\? true/);
  assert.match(model, /longPressCall = defaults\?\.object\(forKey: WatchLink\.longPressCallDefaultsKey\) as\? Bool \?\? false/);
  assert.match(model, /chirpOnCallStart = defaults\?\.object\(forKey: WatchLink\.chirpDefaultsKey\) as\? Bool \?\? true/);
  for (const key of ["doubleTapCallDefaultsKey", "longPressCallDefaultsKey", "chirpDefaultsKey"]) {
    assert.match(model, new RegExp(`groupDefaults\\?\\.set\\(\\w+, forKey: WatchLink\\.${key}\\)`));
  }
  // Watch Settings page carries each toggle.
  assert.match(view, /struct WatchSettingsView/);
  assert.match(view, /Toggle\("Double-tap to call", isOn: \$model\.doubleTapCall\)/);
  assert.match(view, /Toggle\("Long-press to call", isOn: \$model\.longPressCall\)/);
  assert.match(view, /Toggle\("Call tones", isOn: \$model\.chirpOnCallStart\)/);
  assert.match(read("apps/ios/Watch/GUSWatchApp.swift"), /WatchSettingsView\(model: communicator\)/);
  // Crown long-press is Siri's, said plainly, never claimed.
  assert.match(view, /Holding the Digital Crown is Siri's/);
});

test("double-tap and long-press start a call on avatar and board, gated by toggles", () => {
  assert.match(view, /\.onTapGesture\(count: 2\) \{/); assert.match(view, /else if model\.doubleTapCall \{/);
  assert.match(view, /\.onLongPressGesture\(minimumDuration: 0\.6\) \{\s*\n\s*if model\.longPressCall, !model\.callActive/);
  assert.match(view, /TapGesture\(count: 2\)\.onEnded/);
  assert.match(view, /LongPressGesture\(minimumDuration: 0\.6\)\.onEnded/);
  assert.match(read("apps/ios/Watch/GUSWatchApp.swift"), /WatchDisplayBoardView\(\s*\n\s*model: communicator,/);
});

test("chirp is synthesized in code, no audio asset, mic opens after it", () => {
  assert.match(model, /private func playChirp\(\)/);
  assert.match(model, /playTones\(\[1_500, 2_200\]\)/, "call tones");
  assert.match(model, /AVAudioPlayer\(data: wav\)/);
  assert.match(model, /Synthesized in code, no asset,/);
  assert.match(model, /if chirpOnCallStart \{/);
});
