// GUS v0.66.0 — Live Vision quality: a Quick / Balanced
// / Detailed pick for on-device Watch looks. Glenn's
// field note on v0.64.1 was "works, a tad slow" — the
// tiers trade speed for detail on the three levers that
// cost time (frame size, the prompt's ask, the pace
// between looks), and Balanced is byte-for-byte the
// behavior Watch shipped with in v0.63.0. The Swift
// cannot be compiled on this machine, so the contract
// is pinned from source, the established pattern.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const pacing = read("apps/ios/Shared/WatchLookPacing.swift");
const visionEngine = read("apps/ios/Shared/VisionEngine.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const callView = read("apps/ios/App/CallView.swift");
const settings = read("apps/ios/App/SettingsView.swift");

// The WatchQuality enum's own slice of the pacing file
// (bounded at the schedule type that follows it).
const qualityEnum = pacing.slice(
  pacing.indexOf("enum WatchQuality"),
  pacing.indexOf("struct WatchLookSchedule")
);

const localWatch = callSession.slice(
  callSession.indexOf("// MARK: - On-device Watch (v0.63.0)"),
  callSession.indexOf("private func beginWatch(sessionId id: String)")
);

test("the setting: three tiers, persisted under gus.watch.quality, Balanced the default", () => {
  assert.match(pacing, /enum WatchQuality: String, CaseIterable, Identifiable/);
  assert.match(qualityEnum, /case quick/);
  assert.match(qualityEnum, /case balanced/);
  assert.match(qualityEnum, /case detailed/);
  assert.match(qualityEnum, /static let defaultsKey = "gus\.watch\.quality"/);
  // An absent or unreadable value falls back to
  // Balanced — the shipped behavior, never a surprise.
  assert.match(qualityEnum, /\?\? \.balanced/);
  assert.match(
    qualityEnum,
    /set \{ UserDefaults\.standard\.set\(newValue\.rawValue, forKey: defaultsKey\) \}/
  );
  // The control's words.
  assert.match(qualityEnum, /case \.quick: return "Quick"/);
  assert.match(qualityEnum, /case \.balanced: return "Balanced"/);
  assert.match(qualityEnum, /case \.detailed: return "Detailed"/);
});

test("lever 1 — frame size: Quick 448, Balanced 640, Detailed 768 (v0.100.19 crash caps)", () => {
  assert.match(qualityEnum, /case \.quick: return 448/);
  assert.match(qualityEnum, /case \.balanced: return 640/);
  assert.match(qualityEnum, /case \.detailed: return 768/);
  // Balanced's cap IS the engine's standard cap — the
  // standard look cannot drift from the tier.
  assert.match(visionEngine, /static let maxLongEdge: CGFloat = 640/);
});

test("lever 2 — the ask: Quick a phrase, Balanced the shipped prompt verbatim, Detailed a few sentences", () => {
  assert.match(
    qualityEnum,
    /return "Name the main thing you see in this photo in one short phrase\."/
  );
  // Byte-identical to the prompt Watch and chat shipped
  // with — the standard look's words do not drift.
  assert.match(
    qualityEnum,
    /return "Describe what you see in this photo, briefly\."/
  );
  assert.match(
    qualityEnum,
    /return "Describe what you see in this photo in a few sentences — the main subjects, what they are doing, and anything notable in the scene\."/
  );
});

test("lever 3 — pace: Quick rests more, Detailed rests less, Balanced is the shipped pace", () => {
  assert.match(qualityEnum, /case \.quick: return 0\.6/);
  assert.match(qualityEnum, /case \.balanced: return 0\.35/);
  assert.match(qualityEnum, /case \.detailed: return 0\.2/);
  assert.match(qualityEnum, /case \.quick: return 4/);
  assert.match(qualityEnum, /case \.balanced: return 2/);
  assert.match(qualityEnum, /case \.detailed: return 1/);
  assert.match(qualityEnum, /case \.quick: return 20/);
  assert.match(qualityEnum, /case \.balanced: return 12/);
  assert.match(qualityEnum, /case \.detailed: return 8/);
  // Balanced's numbers are the WatchLookPacing statics
  // themselves — one spelling of the standard pace.
  assert.match(pacing, /static let paceFactor: TimeInterval = 0\.35/);
  assert.match(pacing, /static let minPaceSeconds: TimeInterval = 2/);
  assert.match(pacing, /static let maxPaceSeconds: TimeInterval = 12/);
  // The quality pace computes from the tier's constants.
  assert.match(
    pacing,
    /min\(max\(duration \* quality\.paceFactor, quality\.minPaceSeconds\),\s+quality\.maxPaceSeconds\)/
  );
});

test("the change threshold is NOT a lever: six bits at every tier", () => {
  assert.match(pacing, /static let changeThresholdBits = 6/);
  // The tier carries no threshold of its own…
  assert.doesNotMatch(qualityEnum, /[Tt]hreshold/);
  // …and the quality schedule gates on the same
  // constant, with the same first-frame rule.
  const due = pacing.slice(pacing.indexOf("func lookDue(now: Date, frameHash: String, quality: WatchQuality)"));
  assert.match(due, />= WatchLookPacing\.changeThresholdBits/);
  assert.match(due, /WatchLookPacing\.pace\(afterLookDuration: lastLookDuration,\s+quality: quality\)/);
});

test("the engine takes a cap: the protocol grows a capped spelling, the chat door is unchanged", () => {
  // The capped requirement and its forwarding default
  // (a conformer without a cap answers at its standard
  // size — no other conformer had to change).
  assert.match(
    visionEngine,
    /func describe\(image: Data, prompt: String,\s+modelURL: URL, projectorURL: URL,\s+maxLongEdge: CGFloat\) async -> Result<String, VisionError>/
  );
  // LlamaVisionEngine threads the caller's cap through
  // the blocking work into the downscale.
  assert.match(visionEngine, /maxLongEdge: maxLongEdge\)\)/);
  assert.match(
    visionEngine,
    /private static func downscaledJPEG\(_ data: Data, maxLongEdge: CGFloat\) -> Data\?/
  );
  // The plain spelling — chat's door — forwards at the
  // standard cap, so photo turns are untouched.
  assert.match(visionEngine, /maxLongEdge: Self\.maxLongEdge\)/);
});

test("the look spends the tier: CallSession reads the pick fresh and hands the engine the tier's ask and cap", () => {
  const maybe = localWatch.slice(
    localWatch.indexOf("private func maybeStartWatchLook()"),
    localWatch.indexOf("private func startWatchLook(")
  );
  assert.match(maybe, /let quality = WatchQuality\.current/);
  assert.match(maybe, /startWatchLook\(frame: frame, hash: hash, quality: quality\)/);
  const look = localWatch.slice(localWatch.indexOf("private func startWatchLook("));
  assert.match(look, /private func startWatchLook\(frame: CGImage, hash: String, quality: WatchQuality\)/);
  // v0.82.0: the tier's ask rides through the vision
  // mode's scoping (Look/Listen pass it through verbatim).
  assert.match(look, /qualityPrompt: quality\.observationPrompt/);
  assert.match(look, /prompt: lookPrompt/);
  assert.match(look, /maxLongEdge: quality\.frameMaxLongEdge/);
});

test("frozen at every tier: one look at a time, held turns outrank, nothing queues", () => {
  // The in-flight flag still gates the capped call.
  const look = localWatch.slice(localWatch.indexOf("private func startWatchLook("));
  assert.match(look, /watchLookInFlight = true/);
  assert.ok(
    look.indexOf("watchLookInFlight = true") < look.indexOf("engine!.describe("),
    "the flag is set before the capped engine call"
  );
  // The held-turn guard still stands before the telling.
  assert.ok(
    look.indexOf("self.watchHeldTurn == nil") <
      look.indexOf("self.speakWatchObservation(text)"),
    "a held turn still outranks the observation at any tier"
  );
  // No queue appeared with the tiers.
  assert.doesNotMatch(callSession, /watchFrameQueue|pendingWatchFrames|lookQueue/);
});

test("the control lives where the user is: the call screen's Watch rows and a Settings mirror", () => {
  // In-call: a segmented pick under the Watch controls,
  // on-device calls only (Core-mode Watch is untouched),
  // writing the one persisted preference.
  assert.match(callView, /private var watchQualityRow: some View/);
  assert.match(callView, /private var unifiedCallControlsMenu: some View \{[\s\S]*?visionModeRow[\s\S]*?watchQualityRow/); // v0.100.19 unified menu, quality no longer gated
  const row = callView.slice(callView.indexOf("private var watchQualityRow"));
  assert.match(row, /Picker\("Look quality", selection: Binding\(/);
  assert.match(row, /get: \{ WatchQuality\.current \}/);
  assert.match(row, /set: \{ WatchQuality\.current = \$0 \}/);
  assert.match(row, /\.pickerStyle\(\.segmented\)/);
  assert.match(row, /How carefully GUS looks: Quick faster, Detailed more detail\./);
  // Settings: the same pick beside the vision switch,
  // in plain words.
  assert.match(settings, /@State private var watchQuality: WatchQuality = WatchQuality\.current/);
  assert.match(settings, /Picker\("Vision quality", selection: \$watchQuality\)/);
  assert.match(settings, /WatchQuality\.current = newValue/);
  assert.match(settings, /Quick: faster looks, less detail\. Balanced: the standard look\. Detailed: slower looks that take in more of the scene\./);
});
