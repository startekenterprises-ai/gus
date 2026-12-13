/**
 * v0.90.7: the Mac camera pipeline — Watching comes
 * to the DMG builds (iMac built-in, MacBook, external,
 * Continuity), with the self-view PiP and eye
 * reflection parity with the phone, frames riding the
 * existing watch routes as the "front" slot. Swift
 * cannot compile on this machine; pinned from source,
 * the established pattern — the Mac build is the
 * Swift gate.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const camera = read("hosts/mac-app/Sources/GusApp/MacCamera.swift");
const chatView = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const model = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");
const client = read("hosts/mac-app/Sources/GusApp/PanelClient.swift");
const plist = read("hosts/mac-app/Resources/Info.plist");
const help = read("packages/panel/src/help.ts");

test("capture session mirrors the iPhone's single-camera shape", () => {
  assert.match(camera, /AVCaptureSession\(\)/);
  assert.match(camera, /canSetSessionPreset\(\.hd1280x720\)/);
  assert.match(camera, /AVCaptureDeviceInput\(device: device\)/);
  assert.match(camera, /AVCaptureVideoDataOutput\(\)/);
  assert.match(camera, /kCVPixelFormatType_32BGRA/);
  assert.match(camera, /alwaysDiscardsLateVideoFrames = true/);
  assert.match(camera, /AVCaptureVideoPreviewLayer\(session: newSession\)/);
  assert.match(camera, /layer\.videoGravity = \.resizeAspectFill/);
  // Self-view mirrors; the brain's frames do not.
  assert.match(camera, /connection\.isVideoMirrored = true/);
  // Latest frame only, throttled, downscaled to 768.
  assert.match(camera, /timeIntervalSince\(last\) < 0\.4/);
  assert.match(camera, /if longest > 768/);
  assert.match(camera, /CMSampleBufferGetImageBuffer\(sampleBuffer\)/);
});

test("discovery covers built-in, external, and Continuity; pick persists", () => {
  assert.match(camera, /AVCaptureDevice\.DiscoverySession\(/);
  assert.match(camera, /\.builtInWideAngleCamera/);
  assert.match(camera, /\.external/);
  assert.match(camera, /\.continuityCamera/);
  assert.match(camera, /"gus\.camera\.deviceID"/);
  // Picker only when there is a choice.
  assert.match(chatView, /if camera\.devices\.count > 1/);
  assert.match(chatView, /Text\("System default"\)\.tag\(""\)/);
});

test("permission flow: prompt first, plain-words denial with the pane", () => {
  assert.match(camera, /AVCaptureDevice\.authorizationStatus\(for: \.video\)/);
  assert.match(camera, /AVCaptureDevice\.requestAccess\(for: \.video\)/);
  assert.match(camera, /Camera access is off for GUS — grant it in System Settings → Privacy & Security → Camera/);
  assert.match(chatView, /Privacy_Camera/);
  assert.match(chatView, /Open Camera settings/);
  // No camera at all is also said in words.
  assert.match(camera, /This Mac has no camera GUS can use/);
});

test("bundle carries the camera usage description", () => {
  assert.match(plist, /<key>NSCameraUsageDescription<\/key>/);
  assert.match(plist, /only when you turn it on/);
  assert.match(plist, /never saved/);
});

test("frames ride the existing watch routes as the front slot", () => {
  assert.match(client, /"\/api\/voice\/session\/watch"/);
  assert.match(client, /"\/api\/voice\/session\/watch-frame"/);
  assert.match(model, /cameras: on \? \["front"\] : \[\]/);
  assert.match(model, /camera: "front"/);
  // Baseline sampler + first frame + turn refresh,
  // the iPhone's beat.
  assert.match(model, /withTimeInterval: 12, repeats: true/);
  assert.match(model, /withTimeInterval: 0\.75, repeats: false/);
  assert.match(model, /uploadCameraFrame\(turnRefresh: true\)/);
  // JPEG q0.4 + aHash, the encoder contract.
  assert.match(camera, /\.compressionFactor: 0\.4/);
  assert.match(camera, /averageHash\(of: frame\)/);
});

test("camera never outlives its call", () => {
  const teardown = model.slice(model.indexOf("private func teardownVoice"));
  assert.match(teardown, /camera\.turnOff\(\)/);
  // Stopped before the session id clears, so the core
  // is told to drop the eyes.
  assert.ok(
    teardown.indexOf("camera.turnOff()") <
      teardown.indexOf("voiceSessionId = nil"));
});

test("self-view PiP: draggable, click to resize, controls float on it", () => {
  assert.match(chatView, /private var cameraPiP: some View/);
  assert.match(chatView, /width: pipLarge \? 232 : 148/);
  assert.match(chatView, /onTapGesture \{ pipLarge\.toggle\(\) \}/);
  assert.match(chatView, /pipOffset = CGSize\(/);
  assert.match(chatView, /title: "Camera off"/);
  assert.match(chatView, /camera\.turnOff\(\)/);
});

test("eye reflection parity: same key, default off, pair drags, click resizes", () => {
  assert.match(chatView, /@AppStorage\("gus\.camera\.eyeReflection"\) private var eyeReflection = false/);
  assert.match(chatView, /private var eyeReflectionActive: Bool \{\s*\n\s*eyeReflection && camera\.isOn && !avatarHidden/);
  const pair = chatView.slice(chatView.indexOf("eyeReflectionPair"));
  assert.equal((pair.match(/eyeReflectionCircle\(diameter: diameter\)/g) ?? []).length, 2);
  assert.match(pair, /DragGesture\(\)/);
  assert.match(pair, /eyeOffset = CGSize\(/);
  assert.match(pair, /onTapGesture \{ eyeLarge\.toggle\(\) \}/);
  assert.match(chatView, /clipShape\(Circle\(\)\)/);
  // Reflection mirrors the feed; frames from the
  // latest-frame store, no second session.
  assert.match(chatView, /scaleEffect\(x: -1, y: 1\)/);
  assert.match(camera, /func eyeReflectionImage\(\) -> NSImage\?/);
  // Toggle not offered with the avatar hidden.
  assert.match(chatView, /if !avatarHidden \{\s*\n\s*cameraMiniButton\(\s*\n\s*title: "Eye reflection"/);
});

test("no-avatar with camera on fills the stage; help tells the new truth", () => {
  assert.match(chatView, /private var fullStageCamera: some View/);
  assert.doesNotMatch(help, /no camera pipeline/);
  assert.match(help, /since v0\.90\.7 so does the camera itself/);
  assert.match(help, /Eye reflection works here too/);
  assert.doesNotMatch(chatView, /no camera pipeline/);
});
