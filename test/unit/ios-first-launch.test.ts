// GUS v0.80.0 — first launch: Gus wakes up. The spec
// (gus-v080-first-launch-spec-2026-12-09) is one theme:
// a fresh install's first launch is a moment, not a
// setup wizard — no login wall added, no signup, no
// model picker; the Seed-san stage wakes, a friendly
// pre-prompt explains the camera BEFORE the system ask,
// the look runs through Vision at the Balanced tier,
// and Gus greets the person with something specific he
// saw, in the British male voice. The Swift cannot be
// compiled on this machine, so the contract is pinned
// from source, the established pattern.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const firstLaunch = read("apps/ios/App/FirstLaunch.swift");
const rootView = read("apps/ios/App/RootView.swift");
const callView = read("apps/ios/App/CallView.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const settings = read("apps/ios/App/SettingsView.swift");

// The first-launch look's slice of the session: its own
// MARK to the held-turn dispatch that follows it.
const look = callSession.slice(
  callSession.indexOf("// MARK: - First-launch look (v0.80.0)"),
  callSession.indexOf("private func dispatchHeldWatchTurn()")
);

test("first launch: the steps are declared in the spec's order", () => {
  const steps = [
    "case wakeUp = 0",
    "case cameraPrePrompt",
    "case permissions",
    "case visionLook",
    "case greeting",
    "case callScreen",
  ];
  let last = -1;
  for (const step of steps) {
    const at = firstLaunch.indexOf(step);
    assert.ok(at > last, `step ${step} appears, in order`);
    last = at;
  }
  assert.match(firstLaunch, /enum FirstLaunchStep: Int, CaseIterable/);
});

test("first launch: once per install — the completion flag is the detection", () => {
  assert.ok(firstLaunch.includes('static let completedKey = "gus.firstLaunch.completed"'));
  assert.match(firstLaunch, /static var isPending: Bool \{\s+!UserDefaults\.standard\.bool\(forKey: completedKey\)\s+\}/);
  assert.ok(firstLaunch.includes("static func markCompleted()"));
  // RootView is the door: pending + not yet this process
  // → bootstrap + cover, ahead of start-in-call and the
  // brain sheet (the wake-up wins its one launch).
  const pendingAt = rootView.indexOf("if FirstLaunch.isPending && !didFirstLaunch");
  const startCallAt = rootView.indexOf("StartInCall.enabled && !didStartInCall");
  const brainSheetAt = rootView.indexOf("showBrainSetup = true");
  assert.ok(pendingAt >= 0 && pendingAt < startCallAt, "the wake-up branch precedes start-in-call");
  assert.ok(pendingAt < brainSheetAt, "the wake-up branch precedes the brain-setup sheet");
  assert.ok(rootView.includes("FirstLaunch.bootstrap()"));
  assert.ok(rootView.includes("CallView(autoStart: false, firstLaunch: true)"),
    "the cover presents the call screen in its first-launch shape");
  // And the call screen marks the completion the moment
  // the wake-up call is live — dismissing it uncalled
  // owes the moment again next launch.
  assert.ok(callView.includes("FirstLaunch.markCompleted()"));
});

test("first launch: defaults — Gus, the British male voice, Balanced tier", () => {
  assert.ok(firstLaunch.includes('static let personaID = "gus"'));
  assert.ok(firstLaunch.includes('static let voiceID = "bm_george"'),
    "the wake-up hello is the British male Kokoro voice");
  assert.match(firstLaunch, /static let greetingQuality: WatchQuality = \.balanced/,
    "the greeting look runs at the Balanced (medium) tier");
  // The voice lands through the operator's own overlay,
  // and only where no choice exists yet — a first launch
  // never overwrites an operator's voice assignment.
  assert.ok(firstLaunch.includes("PersonaVoiceAssignment.voiceID(forPersona: personaID) == nil"));
  assert.ok(firstLaunch.includes("PersonaVoiceAssignment.setVoiceID(voiceID, forPersona: personaID)"));
});

test("first launch: zero-choice bootstrap — the vision pair, silently, no picker", () => {
  assert.ok(firstLaunch.includes("ModelLibrary.shared.download(GUSModelManifest.brainVision)"),
    "the vision pair is fetched through the one library door");
  assert.ok(firstLaunch.includes("ModelStore.isPresent(GUSModelManifest.brainVision)"),
    "an install already holding the pair is never re-fetched");
  // No machinery is offered anywhere in the flow's own
  // file: no picker, no setup sheet, no brain names.
  for (const banned of ["Picker", "BrainSetupSheet", "BrainRowView", "Use this brain"]) {
    assert.ok(!firstLaunch.includes(banned), `FirstLaunch.swift never mentions ${banned}`);
  }
  // The call screen's first-run path holds no model
  // choice either: the wait for the bootstrap's download
  // is the only model-shaped thing in it, and it names
  // no model to the person.
  const begin = callView.slice(
    callView.indexOf("private func beginFirstLaunchCall()"),
    callView.indexOf("private func acceptFirstLaunchCamera()") > 0
      ? callView.indexOf("private func beginFirstLaunchCall()") + 2000
      : undefined
  );
  assert.ok(begin.includes("ActiveBrain.anyPresent"), "the wait is for ANY brain, never a chosen one");
  assert.ok(!callView.includes("firstLaunchBrainPicker"), "no first-launch picker exists");
});

test("first launch: the pre-prompt precedes the system ask, and explains the camera honestly", () => {
  assert.ok(firstLaunch.includes("static let cameraPrePrompt"),
    "the friendly pre-prompt copy lives in the flow's own file");
  assert.ok(firstLaunch.includes("nothing is recorded, and nothing leaves the iPhone"),
    "the privacy fact is stated up front, in plain words");
  assert.ok(callView.includes("Text(FirstLaunch.cameraPrePrompt)"),
    "the overlay shows the pre-prompt");
  assert.ok(callView.includes('Text("Let Gus see you")'), "the accept is one friendly button");
  assert.ok(callView.includes('Button("Not now")'), "the decline is one plain button");
  // The system ask happens inside the accept, AFTER the
  // pre-prompt step — the order is structural: the
  // overlay's cameraPrePrompt step is what sets
  // .permissions in motion.
  const accept = callView.slice(
    callView.indexOf("private func acceptFirstLaunchCamera()"),
    callView.indexOf("private func declineFirstLaunchCamera()")
  );
  assert.ok(accept.includes("AVCaptureDevice.requestAccess(for: .video)"),
    "the system camera ask is the accept's own act");
  assert.ok(accept.includes("call.prewarmFirstLaunchCamera()"),
    "a granted camera pre-warms while the call connects");
});

test("first launch: the stage is forced on, and the waking face is Seed-san's shape", () => {
  assert.ok(callView.includes("private var vrmStageActive: Bool { vrmAvatar || firstLaunch }"),
    "the 3D switch is effectively ON for the first-launch call, whatever the saved toggle says");
  // Gus is the settled persona and his shipped face is
  // the boy's — vrmModelFile resolves the male half of
  // the pair (seed.vrm) for it, as it does for every
  // male-voiced persona.
  assert.ok(callView.includes("LocalBrain.activeStarter?.avatarModelFile"),
    "the model derives from the persona — Gus wakes as Seed-san");
});

test("first-launch look: Balanced frame, person prompt, greeting as a stage direction", () => {
  assert.ok(look.includes("func runFirstLaunchLook()"), "the look has one door");
  assert.ok(look.includes("FirstLaunch.greetingQuality.frameMaxLongEdge"),
    "the look's frame cap IS the Balanced tier's — the promise and the engine share one source");
  assert.ok(look.includes("firstLaunchLookPrompt"), "the look asks about the PERSON");
  assert.ok(look.includes("Describe the person in this photo briefly"),
    "the ask names the specific detail the greeting needs");
  assert.ok(look.includes("firstLaunchGreetingInstruction(observation: text)"),
    "the engine's report becomes the greeting turn's stage direction");
  assert.ok(look.includes("beginLocalTurn("), "the greeting is generated as a turn, not canned");
  assert.ok(look.includes("transcript: nil"), "the greeting records no words in the person's mouth");
  // The swap discipline is the Watch look's: brain
  // dropped before the pair loads, the engine slot
  // marked owned so a mid-look spoken turn is held.
  assert.ok(look.includes("watchLookInFlight = true"));
  assert.ok(look.includes("localBrain = nil"));
  assert.ok(look.indexOf("localBrain = nil") < look.indexOf("engine!.describe("),
    "the brain is dropped BEFORE the engine runs");
  assert.ok(look.includes("dispatchHeldWatchTurn()"),
    "a turn held during the look dispatches on completion");
  // The look only starts into a quiet, listening call —
  // never over the connect greeting it follows.
  assert.ok(look.includes('self.corePhase == "listening"'),
    "the look waits for the greeting to finish");
  assert.ok(look.includes("latestFrame(for: .front)"), "the look uses the FRONT camera — it looks at the person");
});

test("first-launch look: every shut door lands on the graceful path, never a dead end", () => {
  assert.ok(look.includes("func noteFirstLaunchVisionOff()"), "the declined path has one recording door");
  assert.ok(look.includes("Vision stayed off for the first hello"),
    "the record says what didn't happen, in plain words");
  assert.ok(look.includes("from the Vision button on the call screen"),
    "the note names the way back in");
  // The doors are checked in startLocalWatch's order:
  // kill switch / pair presence, then the camera's own
  // permission states — each refusal the same note.
  assert.ok(look.includes("VisionSettings.enabled"), "the Settings kill switch is honored");
  assert.ok(look.includes("case .denied, .restricted:"), "a denied camera is a path, not an error");
  // CallView's side: declining the pre-prompt still
  // starts the call — the hello happens by voice.
  const decline = callView.slice(
    callView.indexOf("private func declineFirstLaunchCamera()"),
    callView.indexOf("private func beginFirstLaunchCall()")
  );
  assert.ok(decline.includes("firstLaunchVisionDenied = true"));
  assert.ok(decline.includes("beginFirstLaunchCall()"), "Not now starts the same call");
  // And a failed look is a note, not a silence.
  assert.ok(look.includes("Gus tried to look just now and couldn't"),
    "an engine failure leaves plain words behind");
});

test("first launch: the camera never outlives the call", () => {
  // stopWatch stops the capture on every call ending —
  // the first-launch wait task is cancelled there too,
  // beside the Watch look's own task.
  const stop = callSession.slice(
    callSession.indexOf("private func stopWatch(announce: Bool)"),
    callSession.indexOf("func setWatchMode(_ newMode: WatchCameraMode)")
  );
  assert.ok(stop.includes("firstLaunchLookTask?.cancel()"),
    "the wake-up look's wait dies with the call");
  assert.ok(stop.includes("watchCapture.stop()"), "the borrowed capture stops with the watch machinery");
  assert.ok(look.includes("func prewarmFirstLaunchCamera()"), "the pre-warm has one door");
  assert.ok(look.includes("AVCaptureDevice.authorizationStatus(for: .video) == .authorized"),
    "the pre-warm never starts a camera permission hasn't granted");
});

test("rename: the feature is Vision — one word — in the touched UI copy", () => {
  assert.ok(callView.includes('title: call.watchOn ? "Watching" : "Vision"'),
    "the dock's resting label is Vision");
  assert.ok(!callView.includes('"Live Vision"'), "no Live Vision string remains in the call screen");
  assert.ok(settings.includes('Picker("Vision quality", selection: $watchQuality)'),
    "Settings names the pick Vision quality");
  assert.ok(settings.includes("while Vision is on during an on-device call"),
    "the Settings caption uses the one word too");
  assert.ok(!settings.includes('"Live Vision'), "no Live Vision string remains in Settings");
  // The medium tier's own label is untouched: Balanced
  // was already the right word.
  const pacing = read("apps/ios/Shared/WatchLookPacing.swift");
  assert.ok(pacing.includes('case .balanced: return "Balanced"'), "Balanced stays Balanced");
});
