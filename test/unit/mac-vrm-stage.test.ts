/**
 * v0.79.0: the VRM stage comes to the Mac, and the
 * "Make me an avatar" sheet becomes bring-your-own.
 *
 * Glenn's direction (2026-12-07): the shared pair on
 * the Mac too; the button should take his own model
 * once he creates one (Avaturn from his iPhone), and
 * plain photos for anyone who has a picture but no
 * VRM and wants a custom persona.
 *
 * What is pinned here:
 *  - build-dmg.sh bundles the stage: the iOS page and
 *    script copied, both models decoded from the iOS
 *    assets into Resources/VRMStage.
 *  - The Mac stage serves the same files under
 *    gus-stage://, plus "custom.vrm" read live from
 *    the desktop state folder; the model follows the
 *    seat — custom for Gus, the shared pair by voice
 *    gender for everyone else — and a failure falls
 *    back to the photo face.
 *  - The stage shows in Chat only during a call and
 *    only under the 3D switch (the same defaults key
 *    the iPhone writes); the Identity tab carries the
 *    toggle beside the avatar buttons.
 *  - Bring your own: a .vrm pick copies into the
 *    state folder (presence is the setting, delete is
 *    the reset), and a photo + name + voice creates a
 *    real custom persona whose face resolves from the
 *    faces folder when the bundle has no such portrait.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const buildDmg = read("hosts/mac-app/build-dmg.sh");
const stage = read("hosts/mac-app/Sources/GusApp/VRMStageView.swift");
const chat = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const sidebar = read("hosts/mac-app/Sources/GusApp/SidebarView.swift");
const desktop = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");
const persona = read("hosts/mac-app/Sources/GusApp/Persona.swift");

test("build-dmg bundles the stage page, script, and both models", () => {
  assert.ok(buildDmg.includes('mkdir -p "$APP/Contents/Resources/VRMStage"'));
  assert.ok(buildDmg.includes('apps/ios/App/VRMStage/index.html'), "the page is the iPhone's own");
  assert.ok(buildDmg.includes('Contents/Resources/VRMStage/model.vrm"'), "the sample model decodes into the stage folder");
  assert.ok(buildDmg.includes('Contents/Resources/VRMStage/seed.vrm"'), "Seed-san decodes into the stage folder");
});

test("the Mac stage serves the pair plus the brought model, and falls back to the photo", () => {
  assert.ok(stage.includes('"custom.vrm": "application/octet-stream"'), "the handler serves the brought model");
  assert.ok(stage.includes('"/.gus/state/desktop/model.vrm"'), "the brought model is read from the state folder");
  // v0.88.0: the brought model stands in for every
  // persona, the iPhone rule (was Gus-seat only).
  assert.ok(stage.includes('if model.hasCustomModel {\n            return "custom.vrm"'), "the custom model stands in for every persona");
  assert.ok(stage.includes('? "seed.vrm" : "model.vrm"'), "the shared pair follows the voice's gender");
  assert.ok(stage.includes("PersonaAvatarView(starter: persona, side: 150)"), "a failed stage falls back to the portrait");
  assert.ok(stage.includes('of: "gusVrmLoad(\\"model.vrm\\")"'), "the handler writes the picked model into the page");
});

test("the stage rides in Chat during calls, under the shared switch", () => {
  assert.ok(chat.includes('@AppStorage("gus.avatar.vrm3d") private var vrmAvatar = false'), "Chat reads the 3D switch");
  assert.ok(chat.includes("MacVRMStageView(model: model)"), "the stage joins the in-call surface");
  assert.ok(sidebar.includes('Toggle("3D avatars in calls", isOn: $vrmAvatar)'), "the Identity tab carries the toggle");
});

test("bring your own: a VRM for Gus; photo-persona door left the sheet (v0.94.7)", () => {
  assert.ok(desktop.includes('"/.gus/state/desktop/model.vrm"'), "the brought model lives in the state folder");
  assert.ok(desktop.includes("func chooseCustomModel()"), "the model pick exists");
  assert.ok(desktop.includes("func createPhotoPersona(name: String, voiceID: String, imageURL: URL)"), "the photo-persona creation exists");
  assert.ok(desktop.includes("MacCustomPersonaStore.shared.create("), "the photo persona joins through the ordinary store");
  assert.ok(persona.includes('DesktopModel.personaFacesDir + "/" + name + ".png"'), "brought faces resolve from the faces folder");
  assert.ok(sidebar.includes('Button("Use your own 3D model (.vrm)…")'), "the sheet offers the model door");
  // v0.94.7: the photo-persona door left the Make
  // me an avatar sheet (persona creation lives
  // elsewhere; a photo now feeds Create). The
  // model method stays for that other home.
  assert.ok(!sidebar.includes('Button("New persona from a photo…")'), "the sheet no longer offers the photo-persona door");
  assert.ok(chat.includes("MacKokoroVoices.all"), "the standard voices still pick in Chat");
});

test("v0.79.2: a Mac stage failure says why, and the deadline fits the hardware", () => {
  // Glenn's 0.79.0 Mac check: switch on, in a call,
  // and the slot showed the photo portrait — the stage
  // had fallen back with no clue why (the bundle was
  // verified whole on the iMac: all four files, right
  // sizes). Two changes: the fallback carries the
  // reason in words, and the ready deadline stretches
  // to the legacy hardware's pace.
  assert.ok(stage.includes("@Published var failureNote: String?"), "the bridge keeps the failure's words");
  assert.ok(stage.includes('bridge.failureNote = "The 3D stage reported (after \\(bridge.lastCheckpoint)): \\(body)"'), "a stage error is kept verbatim, with its checkpoint");
  assert.ok(stage.includes("deadline: .now() + 25"), "the Mac deadline is 25 seconds");
});

test("v0.79.3: the silent stage leaves a trail — checkpoints and navigation failures", () => {
  // The 0.79.2 field check still fell back: silent
  // past 25 seconds, no error reported. Silence from
  // BOTH channels means the page never loaded, its
  // scripts never ran, or the renderer hung being
  // born — so the stage now reports checkpoints
  // (boot/page/loading/renderer), the host keeps the
  // last one, and navigation failures speak too.
  const page = read("apps/ios/App/VRMStage/index.html");
  const stageJs = read("apps/ios/App/VRMStage/vrm-stage.js");
  assert.ok(page.includes('postMessage("page")'), "the page reports its own scripts running");
  assert.ok(stageJs.includes('postMessage("loading")'), "the load reports its start");
  assert.ok(stageJs.includes('postMessage("renderer")'), "the renderer reports its birth");
  assert.ok(stage.includes('postMessage(\'boot\')'), "the host plants a document-start boot ping");
  assert.ok(stage.includes("didFailProvisionalNavigation"), "a page that never loads says so");
  assert.ok(stage.includes("went silent after \\(self.bridge.lastCheckpoint)"), "the silence note names the last checkpoint");
});

test("v0.79.4: the stage's error arrives whole — stack, checkpoint, and room to read", () => {
  // The 0.79.3 field check DID report: "TypeError:
  // null is not an object (eval…" — the loader's own
  // error word, cut off mid-sentence by the fallback's
  // narrow frame, with the evaluating expression (the
  // one fact that names the culprit) in the cut part.
  // The loader now sends its stack, the note names
  // the checkpoint it died after, and the fallback
  // gives the note room instead of clipping it.
  const stageJs = read("apps/ios/App/VRMStage/vrm-stage.js");
  assert.ok(stageJs.includes("String(l&&l.stack||l)"), "the loader's error carries its stack");
  assert.ok(stage.includes("reported (after \\(bridge.lastCheckpoint))"), "the error note names the checkpoint");
  assert.ok(stage.includes(".frame(minWidth: 190, minHeight: 190)"), "the fallback no longer clips the note to the portrait's box");
});
