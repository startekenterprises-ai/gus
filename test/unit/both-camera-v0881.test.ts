// GUS Both-camera — v0.88.3 revert pin.
// Glenn's 2026-12-12 field shots showed Both black /
// single-feed, and v0.88.1 rewired multi-cam
// port-by-port. That rewiring broke two archives
// (v0.88.1, v0.88.2: invented
// canAddInputWithNoConnections — no such API on
// AVCaptureSession or AVCaptureMultiCamSession; SDK
// header truth is addInputWithNoConnections gated by
// plain canAddInput). Glenn then field-confirmed the
// split WORKS on v0.88.0, so v0.88.3 reverts the
// wiring to v0.88.0 exactly and keeps only
// observational guards (hardware budget, never-
// started) that route failures into the out-loud
// fallback. Priority: an IPA that builds.

import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();
const read = (rel: string) => readFileSync(join(root, rel), "utf8");
const capture = read("apps/ios/Shared/WatchCapture.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");

test("multi-cam wiring is the field-proven v0.88.0 shape", () => {
  assert.match(capture, /newSession\.canAddInput\(input\)/);
  assert.match(capture, /newSession\.addInput\(input\)/);
  assert.match(capture, /guard newSession\.canAddOutput\(output\)/);
  assert.match(capture, /newSession\.addOutput\(output\)/);
  // Preview path: manual port -> preview layer.
  assert.match(capture, /inputPort: port, videoPreviewLayer: layer\)/);
  // The invented API from the two failed archives
  // stays gone, in every form.
  assert.doesNotMatch(capture, /\.canAdd(Input|Output)WithNoConnections\(/);
  assert.doesNotMatch(capture, /add(Input|Output)WithNoConnections\(/);
});

test("observational guards fall back out loud, never black", () => {
  assert.match(capture, /multi\.hardwareCost > 1\.0/);
  assert.match(capture, /running = newSession\.isRunning/);
  assert.match(capture, /if !running, mode == \.both/);
  assert.match(capture, /onEffectiveModeChange\?\(fallback\)/);
});

test("vision still receives both frames stitched on-device", () => {
  assert.match(callSession, /stitchSideBySide\(frames\)/);
  assert.match(callSession, /frames\.count == watchMode\.slots\.count/);
});
