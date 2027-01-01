// GUS v0.37.0 — Watch mode, live vision calls. The Swift
// cannot be compiled on this machine, so the call screen's
// contract is pinned from source (the established pattern
// of the ios-*.test.ts files): the Watch toggle exists and
// never starts itself, the on-device explanation is the
// plain-words line, the sampler cadence is 12 s, frames
// refresh at turn end, backgrounding suspends the camera,
// the capture is a real AVCaptureSession (single + multi
// cam) with a torch and a perceptual hash, and the core's
// watch routes exist and are wired.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const callView = read("apps/ios/App/CallView.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const watchCapture = read("apps/ios/Shared/WatchCapture.swift");
const gusClient = read("apps/ios/Shared/GUSClient.swift");
const panelServer = read("packages/panel/src/server.ts");
const controlMain = read("packages/control-plane/src/main.ts");

test("Watch toggle: video icon beside Camera, filled while watching, operator-tapped only", () => {
  // v0.50.0: the toggle's resting label is the
  // plain-language rename — "Live Vision" (roadmap
  // item 25); v0.80.0 shortens it to the one word
  // "Vision". "Watching" remains its on-state.
  assert.match(callView, /title: call\.watchOn \? "Watching" : "Vision"/);
  assert.match(callView, /systemImage: "video\.fill"/);
  assert.match(callView, /\{ call\.setWatch\(on: !call\.watchOn\) \}/);
  // The toggle is the ONLY watch starter on the call
  // screen: nothing in the view turns Watch on by itself.
  // v0.100.39: the caretaker-locked dock's Vision on/off
  // is the second, deliberate operator tap.
  // v0.100.52: trainer Form check tap is the third deliberate starter.
  assert.equal(callView.match(/setWatch\(on:/g)?.length, 3);
  // start-in-call (v0.36.0) does not start Watch: the
  // session's startCall only ever stops a leftover watch.
  const startCall = callSession.slice(
    callSession.indexOf("func startCall()"),
    callSession.indexOf("func startCall()") + 3000
  );
  assert.match(startCall, /if watchOn \{ stopWatch\(announce: false\) \}/);
  assert.doesNotMatch(startCall, /startWatch\(\)/);
});

test("Watch layout: the stage dominates, the camera is the PiP, with the on-air pill (v0.81.0)", () => {
  // Through v0.80.1 the persona shrank to a 104 tile
  // beside a wide camera tile. Glenn's redesign: Gus
  // stays big (stageSide; the size contract is pinned
  // in ios-call-transcript-layout.test.ts) and the
  // camera rides as the draggable picture-in-picture.
  assert.match(callView, /personaFaceButton\(side: stageSide\)/);
  assert.match(callView, /private var cameraPiP: some View/);
  assert.match(callView, /DragGesture\(minimumDistance: 0\)/);
  assert.match(callView, /WatchPreviewHost\(view: call\.watchPreviewView\)/);
  assert.match(callView, /Text\("Watching"\)/);
  assert.match(callView, /frames aren't saved/);
  assert.match(callView, /private struct WatchPreviewHost: UIViewRepresentable/);
});

test("Watch controls: flip, both (only when supported), and torch (only when usable)", () => {
  assert.match(callView, /arrow\.triangle\.2\.circlepath\.camera/);
  assert.match(callView, /if call\.watchBothSupported/);
  assert.match(callView, /rectangle\.split\.2x1/);
  assert.match(callView, /flashlight\.on\.fill/);
  assert.match(callView, /\.disabled\(!call\.watchTorchUsable\)/);
});

test("on-device Watch: its own door since v0.63.0; the Core door is unchanged", () => {
  // Through v0.62.0 an on-device toggle got the
  // plain-words explanation and no capture at all.
  // v0.63.0 gives the phone its own seeing (the full
  // contract is pinned in ios-ondevice-watch.test.ts);
  // what this file still holds: startWatch routes the
  // local transport to that door FIRST, and the Core
  // path below it — session guard, core told first,
  // beginWatch — is exactly the v0.37.0 shape.
  const startWatch = callSession.slice(
    callSession.indexOf("private func startWatch()"),
    callSession.indexOf("private func watchPermissionDenied()")
  );
  assert.match(startWatch, /if transport == \.local \{\s+startLocalWatch\(\)\s+return\s+\}/);
  assert.match(startWatch, /guard let id = sessionId else/);
  assert.match(startWatch, /beginWatch\(sessionId: id\)/);
});

test("sampling: 12 s baseline, fresh frame first at turn end, frames small with a hash", () => {
  assert.match(callSession, /watchSampleSeconds: UInt64 = 12/);
  // Both Core dispatch paths await the fresh frame before
  // the transcript, so the turn is grounded in the current
  // view; the baseline sampler marks its frames ordinary.
  assert.equal(
    callSession.match(/await self\.uploadWatchFrames\(turnRefresh: true\)/g)?.length,
    2
  );
  assert.match(callSession, /uploadWatchFrames\(turnRefresh: false\)/);
  assert.match(watchCapture, /maxLongEdge: CGFloat = 768/);
  assert.match(watchCapture, /jpegQuality: CGFloat = 0\.4/);
  assert.match(watchCapture, /String\(format: "%016llx", bits\)/);
});

test("backgrounding: the camera suspends away and resumes on return; the call does not", () => {
  assert.match(callSession, /UIApplication\.didEnterBackgroundNotification/);
  assert.match(callSession, /UIApplication\.willEnterForegroundNotification/);
  assert.match(callSession, /watchCapture\.suspend\(\)/);
  assert.match(callSession, /watchCapture\.resume\(\)/);
  // Ending the call stops the watch first — the camera
  // never outlives the call it belongs to.
  const endCall = callSession.slice(
    callSession.indexOf("func endCall()"),
    callSession.indexOf("func endCall()") + 1200
  );
  assert.match(endCall, /stopWatch\(announce: false\)/);
});

test("capture: real AVCaptureSession, multi-cam when supported, torch on the back camera", () => {
  assert.match(watchCapture, /AVCaptureMultiCamSession\(\)/);
  assert.match(watchCapture, /AVCaptureMultiCamSession\.isMultiCamSupported/);
  assert.match(watchCapture, /AVCaptureVideoDataOutput\(\)/);
  assert.match(watchCapture, /setSampleBufferDelegate/);
  assert.match(watchCapture, /device\.hasTorch/);
  assert.match(watchCapture, /device\.torchMode = on \? \.on : \.off/);
  // Programmatic frames only — the system picker is the
  // still camera's tool, never Watch's.
  assert.doesNotMatch(watchCapture, /UIImagePickerController/);
});

test("client + routes: the watch calls exist on both ends and are wired to the session", () => {
  assert.match(gusClient, /func voiceSessionWatch\(/);
  assert.match(gusClient, /func voiceSessionWatchFrame\(/);
  assert.match(gusClient, /"\/api\/voice\/session\/watch"/);
  assert.match(gusClient, /"\/api\/voice\/session\/watch-frame"/);
  assert.match(panelServer, /"\/api\/voice\/session\/watch"/);
  assert.match(panelServer, /"\/api\/voice\/session\/watch-frame"/);
  assert.match(controlMain, /voiceSessions\.submitWatch\(/);
  assert.match(controlMain, /voiceSessions\.submitWatchFrame\(/);
});

test("transcript: ambient observations are labelled as GUS looking, never as speech", () => {
  assert.match(callView, /turn\.watch == true/);
  assert.match(callView, /GUS LOOKED — LIVE VISION/);
  assert.match(callSession, /Watching on — GUS can see what the/);
  assert.match(callSession, /note: "Watching off\."/);
});

test("Watch portrait rotation: front camera turns 0, back 90 (v0.71.5)", () => {
  // Field reports 2026-12-06/07: with the phone held
  // vertical, the rear camera stood upright at 90 but
  // the front camera failed at every other value —
  // head-left at 90, head-right at 270 (v0.71.3),
  // upside down at 180 (v0.71.4) — so the front's
  // upright angle is 0: its buffer arrives already
  // upright. The angle is per-camera, never one
  // hardcoded 90. Since v0.71.6 this table is the
  // fallback for a camera with no rotation
  // coordinator; the coordinator owns the angles.
  assert.match(
    watchCapture,
    /portraitRotationAngle\(for slot: WatchCameraSlot\) -> CGFloat/);
  assert.match(watchCapture, /slot == \.front \? 0 : 90/);
  assert.doesNotMatch(watchCapture, /videoRotationAngle = 90/);
  assert.doesNotMatch(watchCapture, /isVideoRotationAngleSupported\(90\)/);
});

test("Watch rotation follows the phone: coordinator per camera (v0.71.6)", () => {
  // Field report 2026-12-07: portrait stood upright on
  // both cameras, but turning the phone horizontal
  // turned the picture with it — the angles were set
  // once, for portrait, at build time. Now each camera
  // gets a rotation coordinator that recomputes the
  // angles as the phone turns, and both angle changes
  // are observed and applied.
  assert.match(
    watchCapture,
    /AVCaptureDevice\.RotationCoordinator\(\s*device: device, previewLayer: layer\)/);
  assert.match(
    watchCapture,
    /\\AVCaptureDevice\.RotationCoordinator\.videoRotationAngleForHorizonLevelPreview/);
  assert.match(
    watchCapture,
    /\\AVCaptureDevice\.RotationCoordinator\.videoRotationAngleForHorizonLevelCapture/);
  // The capture angle lands on the data-output
  // connection (the frames the brain sees); the
  // preview angle lands on the preview connection.
  assert.match(
    watchCapture,
    /captureConnections\[slot\] \{\s*setAngle\(coordinator\.videoRotationAngleForHorizonLevelCapture/);
  assert.match(
    watchCapture,
    /previewConnections\[slot\] \{\s*setAngle\(coordinator\.videoRotationAngleForHorizonLevelPreview/);
  // Every assignment goes through the one guarded
  // setter, and teardown stops the observations.
  assert.equal(
    watchCapture.match(/connection\.videoRotationAngle = angle/g)?.length,
    1);
  assert.match(
    watchCapture, /connection\.isVideoRotationAngleSupported\(angle\)/);
  assert.match(
    watchCapture, /rotationObservations\.forEach \{ \$0\.invalidate\(\) \}/);
});
