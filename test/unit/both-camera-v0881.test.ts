// GUS v0.88.1 — Both-camera split preview fix
// (Glenn's field shots, 2026-12-12): Both selected,
// stage black, then a single feed full-screen. Root
// cause: the multi-cam session took plain
// addInput/addOutput, which auto-connect only the
// first camera's path; the second preview/data path
// never existed, and the preview connection failure
// was silently swallowed so the fallback note never
// fired. Multi-cam is now wired port-by-port with
// no-connection adds, every step can fail the build
// into the out-loud fallback, and a session that
// builds but never starts falls back too.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (rel: string) => readFileSync(join(root, rel), "utf8");
const capture = read("apps/ios/Shared/WatchCapture.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");

test("multi-cam inputs/outputs added with no connections, wired by port", () => {
  assert.match(capture, /canAddInputWithNoConnections\(input\)/);
  assert.match(capture, /addInputWithNoConnections\(input\)/);
  assert.match(capture, /canAddOutputWithNoConnections\(output\)/);
  assert.match(capture, /addOutputWithNoConnections\(output\)/);
  // Data path: manual port -> output connection.
  assert.match(capture, /AVCaptureConnection\(\s*\n\s*inputPorts: \[port\], output: output\)/);
  // Preview path: manual port -> preview layer.
  assert.match(capture, /inputPort: port, videoPreviewLayer: layer\)/);
});

test("every multi-cam wiring failure fails the build into the fallback", () => {
  // No silent swallow: the old `if canAddConnection`
  // shape is gone; guards set complete = false.
  assert.doesNotMatch(capture, /if newSession\.canAddConnection\(connection\) \{/);
  const guards = capture.match(/guard newSession\.canAddConnection\(/g) ?? [];
  assert.equal(guards.length, 2, "data + preview connections both guarded");
  // Hardware budget and never-started both fall back.
  assert.match(capture, /multi\.hardwareCost > 1\.0/);
  assert.match(capture, /running = newSession\.isRunning/);
  assert.match(capture, /if !running, mode == \.both/);
  assert.match(capture, /onEffectiveModeChange\?\(fallback\)/);
});

test("multi-cam format support checked per device", () => {
  assert.match(capture, /device\.activeFormat\.isMultiCamSupported/);
  assert.match(capture, /\$0\.isMultiCamSupported/);
});

test("vision still receives both frames stitched on-device", () => {
  assert.match(callSession, /stitchSideBySide\(frames\)/);
  assert.match(callSession, /frames\.count == watchMode\.slots\.count/);
});

test("v0.88.2 compile fix: no-connections API called on multi-cam subclass", () => {
  // Glenn's v0.88.1 archive failed: newSession is typed
  // AVCaptureSession, which has no canAddInputWithNoConnections;
  // and the data connection init takes inputPorts: [port].
  assert.match(capture, /let multi = newSession as\? AVCaptureMultiCamSession,\s*\n\s*multi\.canAddInputWithNoConnections/);
  assert.match(capture, /multi\.canAddOutputWithNoConnections/);
  assert.doesNotMatch(capture, /newSession\.canAdd(Input|Output)WithNoConnections/);
  assert.doesNotMatch(capture, /inputPort: port, output: output\)/);
});
