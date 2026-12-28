/**
 * v0.100.21 avatar light set (Glenn's low-priority asks):
 *  - "Avatar only" renamed "Avatar full screen" in CallView
 *    (button, hint, accessibility); exit is "Show call
 *    screen". Internal names/keys unchanged.
 *  - Library import: AvatarLibrarySection imports a .vrm
 *    straight into the library (named from filename, NOT
 *    made default, current avatar untouched), and each
 *    entry can be assigned to personas via AvatarAssignSheet
 *    — one avatar can serve many personas.
 *  - Creator import door: "Import a .vrm instead…" saves to
 *    the library and opens the assign sheet, with honest
 *    copy that sliders only tweak GUS-made avatars.
 *  - Full-screen eye auto-placement: raw eye-bone fractions
 *    are stored and converted through the full-bleed stage
 *    size, replacing the fixed 2.2x scale + -0.22h offset
 *    on the auto path (manual keeps the legacy placement).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p: string) => readFileSync(p, "utf8");
const call = read("apps/ios/App/CallView.swift");
const library = read("apps/ios/App/AvatarLibrary.swift");
const creator = read("apps/ios/App/AvatarCreatorView.swift");

test("rename: Avatar full screen in, Show call screen out, keys kept", () => {
  assert.ok(call.includes('Label("Avatar full screen"'));
  assert.ok(call.includes(
    'Text("Avatar full screen — tap once for controls, tap again to hide them")'));
  assert.ok(call.includes(
    '.accessibilityLabel("Avatar full screen — tap once to show controls, tap again to hide them")'));
  assert.ok(call.includes(
    '.accessibilityLabel("Avatar full screen — hide everything except the avatar; tap to restore")'));
  assert.ok(call.includes('Label("Show call screen"'));
  assert.ok(!call.includes('Label("Avatar only"'));
  assert.ok(!call.includes('"Show full screen"'));
  // Internal names/keys are not user-facing; they stay.
  assert.ok(call.includes("@State private var avatarOnly = false"));
  assert.ok(call.includes("gus.avatarOnly.captions"));
  assert.ok(call.includes("private var avatarOnlyStage"));
});

test("library import: fileImporter, filename name, no default takeover", () => {
  assert.ok(library.includes("import UniformTypeIdentifiers"));
  assert.ok(library.includes('Button("Import avatar (.vrm)…")'));
  assert.ok(library.includes(".fileImporter("));
  assert.ok(library.includes('UTType(filenameExtension: "vrm") ?? .data'));
  assert.ok(library.includes("func importFile(from url: URL)"));
  assert.ok(library.includes("url.deletingPathExtension()"));
  assert.ok(library.includes("startAccessingSecurityScopedResource()"));
  // The import path must not set the default or current avatar.
  const importFn = library.slice(
    library.indexOf("func importFile"),
    library.indexOf("func rename"));
  assert.ok(!importFn.includes("setDefault"));
  assert.ok(library.includes("importError"));
  assert.ok(library.includes(
    "That file couldn't be picked — try again from Files."));
});

test("assign sheet: checklist over all personas, toggle per persona", () => {
  assert.ok(library.includes('Button("Assign to personas…")'));
  assert.ok(library.includes("struct AvatarAssignSheet: View"));
  assert.ok(library.includes("ForEach(LocalBrain.allPersonas)"));
  assert.ok(library.includes(".personaAvatarID(starter.id)"));
  assert.ok(library.includes("== entry.id"));
  assert.ok(library.includes(
    "assigned ? nil : entry.id"));
  assert.ok(library.includes("forPersona: starter.id"));
  assert.ok(library.includes(
    "One avatar can serve many personas"));
  assert.ok(library.includes('Image(systemName: "checkmark")'));
});

test("creator import door: library + assign sheet, honest slider copy", () => {
  assert.ok(creator.includes("import UniformTypeIdentifiers"));
  assert.ok(creator.includes('Label("Import a .vrm instead…"'));
  assert.ok(creator.includes(".fileImporter("));
  assert.ok(creator.includes('UTType(filenameExtension: "vrm") ?? .data'));
  assert.ok(creator.includes(".importFile(from: url)"));
  assert.ok(creator.includes("importedEntry = entry"));
  assert.ok(creator.includes(".sheet(item: $importedEntry)"));
  assert.ok(creator.includes("AvatarAssignSheet(entry: entry)"));
  assert.ok(creator.includes(
    "sliders above tweak avatars GUS makes here"));
  assert.ok(creator.includes("saved, named, and assigned as-is"));
});

test("full-screen eyes: fractions stored, placement from geometry", () => {
  assert.ok(call.includes("@State private var autoEyeFractions"));
  assert.ok(call.includes(
    "autoEyeFractions = (lx: lx, ly: ly, rx: rx, ry: ry)"));
  assert.ok(call.includes("private func fullScreenEyePlacement("));
  assert.ok(call.includes("Double(screenHeight) * 0.96"));
  assert.ok(call.includes('min(side * 1.86, 980)'));
  assert.ok(call.includes("stageH * 0.54"));
  assert.ok(call.includes("side * 1.15"));
  assert.ok(call.includes(
    'eyeStyle == "glasses" ? 0.7 : 0.55'));
  assert.ok(call.includes("min(max(centerDist * factor, 10), 90)"));
  assert.ok(call.includes("max(4, centerDist - diameter)"));
  assert.ok(call.includes("(midX - 0.5) * stageW"));
  assert.ok(call.includes("(midY - 0.5) * stageH"));
  // Auto path passes explicit placement; manual keeps legacy.
  const stage = call.slice(
    call.indexOf("private var avatarOnlyStage"),
    call.indexOf("private var avatarOnlyControlsOverlay"));
  assert.ok(stage.includes("if eyeAutoActive, let fractions = autoEyeFractions"));
  assert.ok(stage.includes("explicitDiameter: placement.diameter"));
  assert.ok(stage.includes("explicitSpacing: placement.spacing"));
  assert.ok(stage.includes("explicitOffset: placement.offset"));
  assert.ok(stage.includes("eyeReflectionPair(scale: 2.2)"));
  assert.ok(stage.includes("-proxy.size.height * 0.22"));
  // Pair defaults preserve current behavior.
  assert.ok(call.includes("explicitDiameter: CGFloat? = nil"));
  assert.ok(call.includes("explicitSpacing: CGFloat? = nil"));
  assert.ok(call.includes("explicitOffset: CGSize? = nil"));
});

test("roadmap: tabled avatar items recorded with effort", () => {
  const roadmap = read("docs/roadmap-2026-12-22.md");
  assert.ok(roadmap.includes("Tabled avatar items (v0.99.1 triage)"));
  assert.ok(roadmap.includes("avatar's own glasses mesh"));
  assert.ok(roadmap.includes("Tweaking an imported VRM"));
  assert.ok(roadmap.includes("Mac library parity check"));
});

test("version 0.100.21 in every spot, build 87", () => {
  assert.ok(read("package.json").includes('"version": "0.100.26"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.26"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.26;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 103;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.26"').length - 1, 2);
});
