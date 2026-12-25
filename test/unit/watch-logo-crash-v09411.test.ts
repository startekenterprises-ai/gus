/**
 * v0.94.18: Watch display-logo crash (Glenn
 * 2026-12-18: "Display logo button on iPhone for
 * watch still crashes when trying to launch").
 * Suspects hardened end to end: the picker no
 * longer presents from a filtered List section
 * (own sheet + PhotosPicker view), the codec caps
 * at 512 px / 1.5 MB out, and the wrist sanitizes
 * board-image data on load and on receipt —
 * bounded ImageIO thumbnail or nothing — instead
 * of decoding stored bytes in the board view body.
 * No force unwraps in the path.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const face = read("apps/ios/App/WatchFaceView.swift");
const model = read("apps/ios/Watch/WatchCommunicatorModel.swift");
const bridge = read("apps/ios/App/WatchBridge.swift");

test("picker is inline row, no sheet/modifier on section (v0.96.6)", () => {
  assert.ok(face.includes("struct BoardImagePickerRow: View"));
  assert.ok(!face.includes(".photosPicker(isPresented:"));
  assert.doesNotMatch(face, /\.sheet\(isPresented: \$boardImagePicker\)/);
  assert.equal((face.match(/\.sheet\(/g) ?? []).length, 0) // v0.96.1 inline preview;
});

test("codec bounds: 512 px, 1.5 MB out, 25 MB in", () => {
  assert.match(face, /kCGImageSourceThumbnailMaxPixelSize: 512/);
  assert.match(face, /jpeg\.count <= 1_500_000/);
  assert.match(face, /maxRawBytes = 25_000_000/);
});

test("wrist sanitizes board image on load and receipt", () => {
  assert.match(model, /static func sanitizedBoardImage/);
  assert.match(model, /kCGImageSourceThumbnailMaxPixelSize: 512/);
  assert.match(model, /data\.count <= 25_000_000/);
  assert.match(model, /jpeg\.count <= 1_500_000/);
  const uses = model.split("sanitizedBoardImage(").length - 1;
  assert.ok(uses >= 3, "definition + load + receipt");
});

test("no force unwraps in the logo path", () => {
  for (const src of [face, model, bridge]) {
    assert.doesNotMatch(src, /[a-zA-Z0-9_)\]]!(?!=)/);
  }
});

test("version 0.100.14 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.14"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.14"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.14;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.14"').length - 1, 2);
});
