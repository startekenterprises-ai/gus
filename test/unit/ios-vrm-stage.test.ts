/**
 * v0.76.0: the VRM stage spike pins.
 *
 * The record: the mouth-patch design (the avatar panel's
 * option B) failed its field checks twice — v0.73.0's
 * player and v0.74.0's pure-function rebuild both left
 * Gus's lips still on Glenn's phone, confirmed on the
 * 0.75.0 build by his About screenshot (Version 0.75.0,
 * Build 69). Glenn's call: try ONE VRM model as a
 * headshot; if it works, grow it toward full body later
 * (the Muse framing — face close in some views, the
 * whole moving body in others).
 *
 * What is pinned here:
 *  - The stage assets ride the app: a bundled page, the
 *    bundled three.js/three-vrm stage script (no CDN —
 *    the stage works offline, on-device, like everything
 *    else in GUS), and ONE model, carried as .b64 text
 *    and decoded by build-ipa.sh like every binary asset.
 *  - The model is a real VRM 1.0 rig carrying the full
 *    preset set the drive needs — the five visemes
 *    (aa/ih/ou/ee/oh) and blink — verified by decoding
 *    the shipped .b64 and reading its own manifest.
 *  - The Swift face swaps in only under the Settings
 *    switch and only for Gus's face (the boy); the drive
 *    maps the speech timeline's visemes onto the VRM
 *    presets, falls back to the level for Core speech,
 *    and rests when GUS is not speaking.
 *  - The stage page smooths and blinks on its own clock;
 *    Swift only sends changes, ~12 times a second.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const face = read("apps/ios/App/VRMFaceView.swift");
const callView = read("apps/ios/App/CallView.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const settingsView = read("apps/ios/App/SettingsView.swift");
const buildIpa = read("hosts/ios-app/build-ipa.sh");
const stageHtml = read("apps/ios/App/VRMStage/index.html");
const stageJs = read("apps/ios/App/VRMStage/vrm-stage.js");

test("the stage page and script are bundled, self-contained, and load the model relatively", () => {
  assert.ok(stageHtml.includes('<script src="vrm-stage.js"></script>'), "the page loads the bundled stage script");
  assert.ok(stageHtml.includes('window.gusVrmLoad("model.vrm")'), "the page loads the model beside it");
  assert.ok(!/https?:\/\//.test(stageHtml), "the page reaches nothing on the network");
  assert.ok(stageJs.includes("VRMLoaderPlugin"), "the stage script carries the VRM loader");
  assert.ok(stageJs.includes("gusVrm"), "the stage script exposes the drive bridge");
  assert.ok(!stageJs.includes("cdn.") && !stageJs.includes("unpkg"), "no CDN references ride the bundle");
});

test("the shipped model is a real VRM rig with the visemes and blink the drive needs", () => {
  const b64Path = join(root, "apps/ios/VRMStageAssets/model.vrm.b64");
  assert.ok(existsSync(b64Path), "the model rides the repo as .b64 text");
  const glb = Buffer.from(readFileSync(b64Path, "utf8"), "base64");
  assert.equal(glb.subarray(0, 4).toString("ascii"), "glTF", "the model decodes to a GLB");
  const jsonLen = glb.readUInt32LE(12);
  const gltf = JSON.parse(glb.subarray(20, 20 + jsonLen).toString("utf8"));
  const vrm = gltf.extensions?.VRMC_vrm;
  assert.ok(vrm, "the model carries the VRMC_vrm extension");
  const presets = Object.keys(vrm.expressions?.preset ?? {});
  for (const name of ["aa", "ih", "ou", "ee", "oh", "blink"]) {
    assert.ok(presets.includes(name), `the model carries the '${name}' preset`);
  }
  assert.ok(
    Object.keys(vrm.humanoid?.humanBones ?? {}).length >= 15,
    "the model is a full humanoid rig — the body is there when the camera widens",
  );
});

test("build-ipa.sh decodes the model into the stage folder", () => {
  assert.ok(buildIpa.includes('VRM_MODEL_B64="$PROJECT_DIR/VRMStageAssets/model.vrm.b64"'));
  assert.ok(
    buildIpa.includes('> "$PROJECT_DIR/App/VRMStage/model.vrm"'),
    "the decoded model lands beside the stage page",
  );
});

test("the face view drives the stage from the speech timeline, with honest fallbacks", () => {
  assert.ok(face.includes("struct VRMFaceView: View"), "the VRM face is its own view");
  assert.ok(face.includes("WKWebView"), "the stage hosts in a web view");
  assert.ok(face.includes("webView.isOpaque = false"), "the web view is transparent — the call screen shows through");
  assert.ok(face.includes('case .open: return ("aa", weight)'), "open maps to aa");
  assert.ok(face.includes('case .wide: return ("ee", weight)'), "wide maps to ee");
  assert.ok(face.includes('case .round: return ("ou", weight)'), "round maps to ou");
  assert.ok(face.includes('case .teeth: return ("ih", weight)'), "teeth maps to ih");
  assert.ok(face.includes('case .small: return ("oh", weight)'), "small maps to oh");
  assert.ok(face.includes('guard speaking else { return (nil, 0) }'), "not speaking is rest");
  assert.ok(
    face.includes('return ("aa", Double(min(1, max(0, level))))'),
    "Core speech (no timeline) falls back to the level as an aa weight",
  );
  assert.ok(face.includes("gusVrmReady"), "the bridge waits for the page's ready word");
});

test("v0.76.1: the stage is served over its own scheme, and can never fail silently", () => {
  // The first field check: no face at all — the page,
  // loaded from file://, could not fetch its model.
  // The stage now rides a private scheme with a real
  // origin, served from the bundle by a handler that
  // only serves the stage's own files.
  assert.ok(face.includes("VRMStageSchemeHandler"), "the scheme handler exists");
  assert.ok(face.includes('forURLScheme: "gus-stage"'), "the web view registers the scheme");
  assert.ok(
    face.includes('gus-stage://stage/index.html?model='),
    "the page loads over the scheme, not file://",
  );
  assert.ok(face.includes('"model.vrm": "application/octet-stream"'), "the handler serves the model");
  assert.ok(face.includes('"vrm-stage.js": "text/javascript"'), "the handler serves the script");
  // Failure is a face, never a hole: the page reports
  // its errors, silence past the deadline counts as
  // failure, and either way the photo face takes over.
  assert.ok(stageHtml.includes('postMessage("error: "'), "the page reports its own script errors");
  assert.ok(face.includes("armReadyDeadline"), "a ready deadline is armed");
  assert.ok(face.includes("bridge.failed = true"), "errors and silence both mark the stage failed");
  const body = face.slice(face.indexOf("var body: some View"), face.indexOf("/// The stage's word"));
  assert.ok(body.includes("if bridge.failed"), "the face view branches on failure");
  assert.ok(body.includes("AvatarFaceView("), "the failure branch is the photo face");
  // The 0.76.1 archive died on exactly this: the photo
  // face was file-private to CallView.swift, so the
  // fallback in VRMFaceView.swift could not see it.
  assert.ok(
    !callView.includes("private struct AvatarFaceView"),
    "the photo face is internal — the VRM fallback in its own file must be able to name it",
  );
});

test("v0.77.0: tap flips the framing, and the operator's words can ask for actions", () => {
  // The stage side: two framings measured off the model,
  // a gliding camera, procedural actions, and a resize
  // answer (the Swift frame changes shape with framing).
  assert.ok(stageJs.includes("setFraming"), "the stage takes framing orders");
  assert.ok(stageJs.includes("playAction"), "the stage takes action orders");
  for (const name of ["spin", "wave", "nod", "bow"]) {
    assert.ok(stageJs.includes(name), `the stage knows the '${name}' action`);
  }
  assert.ok(stageJs.includes("rightUpperArm"), "the wave is a real arm, procedurally raised");
  assert.ok(stageJs.includes("resize"), "the stage answers size changes");
  // The Swift side: framing + action ride the bridge,
  // the view grows and changes shape in full framing.
  assert.ok(face.includes("let framing: String"), "the face view takes a framing");
  assert.ok(face.includes("gusVrm.setFraming"), "the coordinator forwards framing");
  assert.ok(face.includes("gusVrm.playAction"), "the coordinator forwards actions");
  assert.ok(face.includes("RoundedRectangle(cornerRadius: fullBleed ? 0 : 28)"), "full framing trades the circle for a rounded frame");
  // The ask path: the operator's OWN turns are scanned
  // (spoken finals and typed sends — the two doors),
  // and the face's tap/long-press split lives in
  // CallView.
  assert.ok(callSession.includes("func noteAvatarAction(in text: String)"), "the action scan exists");
  assert.ok(callSession.includes("avatarActionSeq += 1"), "each ask rises the sequence");
  const spoken = callSession.slice(
    callSession.indexOf("private func dispatchSpokenFinal"),
    callSession.indexOf("private func dispatchSpokenFinal") + 1200, // v0.91.5: dog hang-up guard rides first
  );
  assert.ok(spoken.includes("noteAvatarAction(in: text)"), "spoken finals are scanned");
  const typed = callSession.slice(
    callSession.indexOf("func sendTypedMessage"),
    callSession.indexOf("func sendTypedMessage") + 700,
  );
  assert.ok(typed.includes("noteAvatarAction(in: text)"), "typed sends are scanned");
  // v0.81.0: the tap cycles head → full body →
  // thumbnail (cycleStage flips vrmFullBody as its
  // middle step; pinned in ios-call-stage.test.ts).
  assert.ok(callView.includes(".onTapGesture { cycleStage() }"), "a tap on the stage cycles the framing");
  assert.ok(callView.includes(".onLongPressGesture { if !caretakerLocked { showPersonaPicker = true } }"), "the picker moves to a long press while the stage is up");
  // Two field builds (0.77.0, 0.77.1) proved gestures
  // attached around the web view can starve — the tap
  // must ride a clear overlay ABOVE the stage, and the
  // stage itself must refuse hit testing outright.
  assert.ok(callView.includes(".overlay {"), "the face's gestures ride an overlay above the stage");
  assert.ok(face.includes(".allowsHitTesting(false)"), "the stage web view refuses hit testing");
  // The 0.77.0 field check: the tap did nothing at all.
  // A WKWebView takes touches itself — left interactive,
  // it swallows the gestures attached around it. The
  // stage is a display surface (all input rides the
  // bridge), so the web view must refuse touches.
  assert.ok(
    face.includes("webView.isUserInteractionEnabled = false"),
    "the stage's web view refuses touches, so the face's gestures can fire",
  );
});

test("the swap is gated: the switch alone (every persona since v0.78.0)", () => {
  assert.ok(
    callView.includes('@AppStorage("gus.avatar.vrm3d") private var vrmAvatar = false'),
    "the call screen reads the spike switch",
  );
  const swap = callView.slice(callView.indexOf("private var vrmStageActive"), callView.indexOf("private var vrmStageActive") + 12000);
  assert.ok(swap.includes("private var vrmStageActive: Bool { vrmAvatar || firstLaunch }"), "the stage stands in for any persona under the switch — or under the first-launch wake-up (v0.80.0), which forces it for its one call");
  assert.ok(swap.includes("VRMFaceView("), "the switch swaps in the stage");
  assert.ok(swap.includes("AvatarFaceView("), "the photo face remains the else");
  assert.ok(
    settingsView.includes('Toggle("3D avatar (experimental)", isOn: $vrmAvatar)'),
    "Settings → Voice carries the switch",
  );
  assert.ok(
    settingsView.includes('UserDefaults.standard.set(newValue, forKey: "gus.avatar.vrm3d")'),
    "the switch persists under its own key",
  );
});

test("v0.77.3: arms rest at her sides, the wave raises from rest, and the brain knows the avatar moves", () => {
  // The 0.77.2 field check: full body works, but her arms
  // sat in the bind T-pose (both screenshots) and the wave
  // swung the right arm up behind her head — the raise ran
  // 2.05 rad from bind. The idle now lowers both upper
  // arms from bind every frame, and the wave raises from
  // that rest by 2.15, landing the arm up beside the head.
  // v0.87.1: the lowering direction is probed per model
  // (an imported Avaturn rig lifted both arms overhead
  // under the stock pair's fixed direction); defaults
  // keep the stock directions. See
  // imported-avatar-arms-v0871.test.ts.
  assert.ok(stageJs.includes("us&&(us.rotation.z=rbA+gusArmSignR*1.12)"), "the idle lowers the right arm to her side");
  assert.ok(stageJs.includes("lfA&&(lfA.rotation.z=lbA+gusArmSignL*1.12)"), "the idle lowers the left arm to her side");
  // v0.78.1: the driver's globals share the bundle's
  // top-level scope with the library — the first arm
  // build named its left-arm node `ls`, which is the
  // spring-bone system's scratch Vector3, and the stage
  // died on its first physics frame (0.77.3's field
  // check: no avatar at all). Driver names stay unique.
  assert.ok(!stageJs.includes("hs=null,ls="), "the driver never touches the spring-bone scratch name");
  // v0.88.0: gusLoL (left lower arm, two-arm wave)
  // joins the collision-checked names.
  assert.ok(stageJs.includes("lfA=null,gusLoL=null,rbA=0,lbA=0"), "the driver's arm state rides collision-free names");
  assert.ok(stageJs.includes("getNormalizedBoneNode(\"leftUpperArm\")"), "the stage drives the left arm too");
  assert.ok(stageJs.includes("this.baseU-gusArmSignR*2.15*t"), "the wave raises from the lowered rest, not from bind");
  // And the brain must know: the same field check caught
  // GUS saying "I'm not sure what you mean by 'take a
  // bow'" while the avatar was bowing. The shared style
  // block — appended to every composed prompt — now
  // tells it the avatar performs those asks.
  const brain = read("apps/ios/Shared/LocalBrain.swift");
  assert.ok(brain.includes("your avatar \\\n        does it the moment they ask"), "the style block tells the brain its avatar performs the asks");
});

test("v0.78.0: Seed-san rides along and the stage serves every persona, model by gender", () => {
  // The male half of the shared pair: a real VRM 1.0 rig
  // with the same preset coverage as the sample model,
  // so the whole drive (lips, blink, actions, arm rest)
  // carries over unchanged.
  const seedPath = join(root, "apps/ios/VRMStageAssets/seed.vrm.b64");
  assert.ok(existsSync(seedPath), "Seed-san rides the repo as .b64 text");
  const glb = Buffer.from(readFileSync(seedPath, "utf8"), "base64");
  assert.equal(glb.subarray(0, 4).toString("ascii"), "glTF");
  const jsonLen = glb.readUInt32LE(12);
  const gltf = JSON.parse(glb.subarray(20, 20 + jsonLen).toString("utf8"));
  const vrm = gltf.extensions?.VRMC_vrm;
  assert.ok(vrm, "Seed-san carries the VRMC_vrm extension");
  assert.equal(vrm.meta?.name, "Seed-san");
  assert.ok((vrm.meta?.authors ?? []).join(" ").includes("VirtualCast"), "Seed-san's author is on the file — the credit Settings shows");
  const presets = Object.keys(vrm.expressions?.preset ?? {});
  for (const name of ["aa", "ih", "ou", "ee", "oh", "blink"]) {
    assert.ok(presets.includes(name), `Seed-san carries the '${name}' preset`);
  }
  assert.ok(buildIpa.includes('VRM_SEED_B64="$PROJECT_DIR/VRMStageAssets/seed.vrm.b64"'), "build-ipa decodes Seed-san");
  assert.ok(buildIpa.includes('> "$PROJECT_DIR/App/VRMStage/seed.vrm"'), "Seed-san lands beside the stage page");
  // The handler serves both models and writes the picked
  // one into the page; the gate no longer limits the
  // stage to Gus's face; CallView picks by voice gender.
  assert.ok(face.includes('"seed.vrm": "application/octet-stream"'), "the handler serves seed.vrm");
  assert.ok(face.includes('of: "gusVrmLoad(\\"model.vrm\\")"'), "the handler rewrites the page's model name");
  assert.ok(!callView.includes('imageName == "Avatar"\n    }'), "the stage gate is the switch alone now");
  // v0.86.0: the persona itself derives its model;
  // v0.87.0 keeps that as the stock pick under the
  // imported-avatar override.
  assert.ok(callView.includes("LocalBrain.activeStarter?.avatarModelFile"), "male voices get Seed-san, female the sample");
  const settings = read("apps/ios/App/SettingsView.swift");
  assert.ok(settings.includes("Seed-san © VirtualCast, Inc."), "Settings carries the license credit");
});

test("v0.79.1: Seed-san's backpack robot arm is hidden, and full framing fits width too", () => {
  // Glenn's 0.79.0 field check: Seed-san live as Gus —
  // and wearing the model's built-in backpack robot arm
  // over his shoulder ("extra robot arms like Doc Ock").
  // The arm is the model's own design (a camera rig);
  // the stage hides it by the model's own node names.
  // The same check showed him clipped at the frame's
  // edge: full framing fit height only, and his reach
  // is wide. It now fits width against the frame aspect.
  assert.ok(stageJs.includes('m==="bagpack"||m==="robo_arm"'), "the stage hides the backpack and robot-arm mesh");
  // v0.94.1: width still fits against the aspect, but
  // capped at body width — a T-pose arm span must not
  // push the camera back (arms are lowered on stage).
  assert.ok(stageJs.includes("Math.min(sz.x,sz.y*.58)/2/(tn*n.aspect)"), "full framing fits the model's width against the aspect");
  // The hide rule has something to bite: Seed-san's own
  // manifest carries the nodes it names.
  const seedPath = join(root, "apps/ios/VRMStageAssets/seed.vrm.b64");
  const glb = Buffer.from(readFileSync(seedPath, "utf8"), "base64");
  const jsonLen = glb.readUInt32LE(12);
  const gltf = JSON.parse(glb.subarray(20, 20 + jsonLen).toString("utf8"));
  const names = (gltf.nodes ?? []).map((n: { name?: string }) => n.name ?? "");
  assert.ok(names.includes("robo_arm") && names.includes("bagpack"), "Seed-san carries the arm nodes the stage hides");
});

test("v0.79.5: renderer creation retries — the legacy Mac hands out broken WebGL contexts", () => {
  // Glenn's iMac field evidence (0.79.4, two calls):
  // once silent after "loading", once "TypeError:
  // null is not an object (evaluating
  // 'i.getShaderPrecisionFormat(i.VERTEX_SHADER,
  // i.HIGH_FLOAT).precision')" — the patched legacy
  // GPU stack gives WKWebView WebGL2 contexts that
  // are stillborn or stall being born, flakily. The
  // stage now tries up to three times, probing each
  // context for the exact call that returned null,
  // dropping antialias after the first attempt, and
  // only then falls through to the old error path.
  assert.ok(stageJs.includes("getShaderPrecisionFormat(x.VERTEX_SHADER,x.HIGH_FLOAT)"), "each candidate context is probed where the failure showed");
  assert.ok(stageJs.includes("0===k?{antialias:!0,alpha:!0}"), "the first attempt keeps antialias, later attempts drop it");
  assert.ok(stageJs.includes("c.dispose()"), "a stillborn context is disposed before retrying");
});

test("v0.79.6: the retry ladder's last rung asks for the other GPU", () => {
  // The 0.79.5 field check threw the identical error
  // after "loading" — every context was stillborn the
  // same way, so the retry proved it is not flake.
  // One mechanism remains untried: three asks WebKit
  // for the high-performance GPU by default, and on
  // the legacy iMac that is the patched discrete
  // card. The ladder's last rung requests low-power,
  // which lands the context on the other adapter.
  assert.ok(stageJs.includes('powerPreference:"low-power"'), "the last resort asks for the low-power GPU");
  assert.ok(stageJs.includes("1===k?{antialias:!1,alpha:!0}"), "the middle rung keeps the default GPU without antialias");
});
