/**
 * v0.94.2 (Glenn 2026-12-18): save many avatars like
 * models; a different avatar on every persona.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const library = read("apps/ios/App/AvatarLibrary.swift");
const call = read("apps/ios/App/CallView.swift");
const face = read("apps/ios/App/VRMFaceView.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const creatorView = read("apps/ios/App/AvatarCreatorView.swift");
const editor = read("apps/ios/App/PersonaEditorView.swift");

test("library store: named entries, index, migration, default", () => {
  assert.match(library, /struct AvatarLibraryEntry/);
  assert.match(library, /library\.json/);
  assert.match(library, /migrateLegacyCustomIfNeeded/);
  assert.match(library, /func setDefault/);
  assert.match(library, /func rename/);
  assert.match(library, /func delete/);
  assert.match(library, /uniqueName/);
});

test("per-persona pick wins over default, stock last", () => {
  assert.match(library, /gus\.avatar\.persona\./);
  assert.match(library, /func avatarID\(forPersona/);
  assert.match(call, /AvatarLibraryStore\.shared\s*\n?\s*\.avatarID\(forPersona:/);
  assert.match(call, /CustomAvatarStore\.stageModelFile/);
});

test("stage serves library avatars, path-shaped ids refused", () => {
  assert.match(face, /hasPrefix\("avatar-"\)/);
  assert.match(face, /isHexDigit/);
  assert.match(library, /avatar-\\\(id\)\.vrm/);
});

test("surfaces: Settings list, creator saves, persona picker", () => {
  assert.match(settings, /AvatarLibrarySection\(\)/);
  assert.match(settings, /Imported avatar/);
  assert.match(creatorView, /AvatarLibraryStore\.shared\.add/);
  assert.match(editor, /PersonaAvatarPicker\(/);
  assert.match(library, /struct PersonaAvatarPicker/);
  assert.match(library, /My avatars/);
});

test("version 0.100.19 in every spot", () => {
  assert.ok(read("package.json").includes('"version": "0.100.19"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.19"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.19;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.19"').length - 1, 2);
});
