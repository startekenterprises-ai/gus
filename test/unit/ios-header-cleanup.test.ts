/**
 * v0.62.0: the chat-header cleanup + per-persona vision
 * clarity build (Glenn's directions, 2026-12-05).
 *
 * What is pinned here:
 *  - ONE version line in Settings: the About section's
 *    "Version" row is gone; the centered bundle-sourced
 *    line at the section's foot (pinned in
 *    ios-about-settings.test.ts) is the only display.
 *    (v0.71.1 reverses the row half of this — see the
 *    version-row test below; the centered foot line is
 *    untouched.)
 *  - The brain line: Chat's header names the brain in
 *    use and its actual model under the persona's name,
 *    from the SAME per-persona resolution dispatch
 *    answers with, on-device only (in Core mode the
 *    brain in use is the core's — a local name would
 *    lie). The persona's "Show brain details" toggle
 *    lives in its brain card and defaults ON:
 *    PersonaBrainLine holds only an explicit off, and
 *    it is NOT one of PersonaAssignmentRestore's three
 *    families (a display preference, like the
 *    stock-avatar pick).
 *  - "Start a debate" has two new doors and no header
 *    door: under New chat in the drawer, and on the
 *    composer's + menu beside Add a photo. The + menu's
 *    photo door keeps its core-configured gate; the
 *    persona door never carries it.
 *  - Per-persona vision clarity: the brain card states
 *    the standing fact ("X can see photos" / "X can't
 *    see photos with this brain") from the router's own
 *    two factors — the picked brain IS the Vision brain
 *    and its pair is on the phone — and a pick that
 *    would take a persona off the Vision brain it sees
 *    with is HELD for a warning, applied only on the
 *    operator's explicit word. The reset row runs
 *    through the same held path.
 *  - The call screen's Analyze Photo asks its source:
 *    Take photo (the v0.36.0 camera gate, unchanged) or
 *    Choose from library — and a library photo joins the
 *    call through the same sendPhotoTurn the camera's
 *    does.
 *
 * (The DEFCON-out-of-Chat pins and the composer-caption
 * pins live with their families: ios-shield-hub.test.ts
 * and ios-ondevice-vision.test.ts.)
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const settingsView = read("apps/ios/App/SettingsView.swift");
const chatView = read("apps/ios/App/ChatView.swift");
const callView = read("apps/ios/App/CallView.swift");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const rootView = read("apps/ios/App/RootView.swift");
const manifest = read("apps/ios/Shared/ModelManifest.swift");
const localBrain = read("apps/ios/Shared/LocalBrain.swift");

function section(src: string, from: string, to: string): string {
  const a = src.indexOf(from);
  const b = src.indexOf(to, a + from.length);
  assert.ok(a >= 0 && b > a, `section ${from} … ${to} must exist`);
  return src.slice(a, b);
}

test("settings: the Version row stands at the About head again (v0.71.1)", () => {
  // v0.62.0 removed the head row as a duplicate of the
  // centered foot line. v0.71.1 (Glenn, in the field)
  // brings it back: checking the installed build meant
  // scrolling past every log to the very bottom. The
  // row reads the same bundleVersion property the foot
  // line uses, and the foot line itself is unchanged.
  const about = settingsView.slice(settingsView.indexOf("struct AboutSection: View"));
  const versionAt = about.indexOf('Text("Version")');
  const buildAt = about.indexOf('Text("Build")');
  assert.ok(versionAt >= 0 && buildAt > versionAt,
    "the Version row is the About section's first row, above Build");
  assert.ok(about.includes("Text(bundleVersion)"),
    "the row reads the same bundle-sourced property the footer uses");
  assert.ok(about.includes('Text("GUS v\\(bundleVersion)")'),
    "the centered bottom line stays, unchanged");
});

test("brain line: the store holds only an explicit off, default on", () => {
  assert.ok(manifest.includes("enum PersonaBrainLine"), "the store exists");
  assert.ok(manifest.includes('"gus.brainline.persona.\\(id)"'),
    "its key is its own per-persona family");
  assert.ok(manifest.includes("as? Bool ?? true"),
    "an untouched persona shows its line — default ON");
  const sweep = localBrain.slice(localBrain.indexOf("enum PersonaAssignmentRestore"));
  assert.ok(!sweep.includes("gus.brainline"),
    "the display preference is not one of Restore's three families");
});

test("brain line: Chat's header names the resolved brain, on-device only", () => {
  const header = section(chatView, "private var headerAvatar", "private func debaterFace");
  assert.ok(header.includes("PersonaBrainLine.showsLine(forPersona: LocalBrain.activeStarter?.id)"),
    "the line obeys the persona's own toggle");
  assert.ok(header.includes("ActiveBrain.resolved(forPersonaID: LocalBrain.activeStarter?.id)"),
    "the line names the same resolution dispatch answers with");
  assert.ok(header.includes("model.mode == .onDevice"),
    "the line renders on-device only — in Core mode the brain in use is the core's");
  assert.ok(header.includes("entry.plainName") && header.includes("entry.modelLabel"),
    "the line carries the brain's plain name and its actual model");
});

test("brain line: the toggle lives in the persona's brain card", () => {
  const card = section(picker, "private func brainCard(_ starter: PersonaStarter)", "// MARK: - The Advanced card");
  assert.ok(card.includes('Text("Show brain details")'), "the toggle is in the card");
  assert.ok(card.includes("PersonaBrainLine.setShowsLine(newValue, forPersona: starter.id)"),
    "the toggle writes this persona's store");
  assert.ok(picker.includes("cardBrainLineOn = PersonaBrainLine.showsLine(forPersona: LocalBrain.activeStarter?.id)"),
    "the card's mirror refreshes with the pick, like the voice/brain mirrors");
});

test("debate: no header door — the bar renders only while a debate runs", () => {
  const bar = section(chatView, "private var debateBar", "private func debaterMenu");
  assert.ok(!bar.includes("Start a debate"),
    "the Start button is out of the header");
  assert.ok(bar.includes('Button("End debate")'),
    "a running debate keeps its controls and its way out");
});

test("debate: the drawer door sits under New chat", () => {
  const drawer = section(chatView, "private var chatDrawer", "// MARK: - Header avatar");
  const newChatAt = drawer.indexOf('Label("New chat", systemImage: "square.and.pencil")');
  const debateAt = drawer.indexOf('Label("Start a debate — two personas", systemImage: "person.2.wave.2")');
  assert.ok(newChatAt >= 0 && debateAt > newChatAt,
    "Start a debate stands under New chat in the drawer");
  assert.ok(drawer.includes("if !model.debateActive"),
    "the door is offered only while no debate runs");
  assert.ok(drawer.includes("model.startDebate()"), "the door starts the debate");
});

test("composer: the photo button is a + with photo and persona doors", () => {
  const composer = section(chatView, "private var composer: some View", "// MARK: - Model");
  assert.ok(composer.includes('Image(systemName: "plus.circle.fill")'),
    "the button is a +, not a photo glyph");
  assert.ok(composer.includes('Label("Add a photo", systemImage: "photo")'),
    "the photo door keeps its name");
  assert.ok(composer.includes('Label("Add a persona — start a debate", systemImage: "person.2.wave.2")'),
    "the persona door starts a debate from the composer");
  assert.ok(composer.includes(".photosPicker(isPresented: $showPhotoPicker, selection: $model.photoItem"),
    "the picker presents from the menu's ask, bound to the same photo item as before");
  assert.ok(composer.includes("model.photoPicked(newItem)"),
    "a pick still lands through the one photo path");
  // The photo door's gate is per-item now: the core
  // gate rides the photo door only, never the menu or
  // the persona door.
  const photoDoor = composer.slice(
    composer.indexOf('Label("Add a photo"'),
    composer.indexOf('Label("Add a persona'),
  );
  assert.ok(photoDoor.includes(".disabled(!model.coreConnected)"),
    "the photo door keeps its core-configured gate");
});

test("vision clarity: the brain card states the standing fact from the router's factors", () => {
  const card = section(picker, "private func brainCard(_ starter: PersonaStarter)", "// MARK: - The Advanced card");
  assert.ok(card.includes("current == vision.id && ModelStore.isPresent(vision)"),
    "sight is claimed exactly when the picked brain is Vision and its pair is on the phone");
  assert.ok(card.includes('"\\(starter.name) can see photos"'),
    "the sighted line, in plain words");
  assert.ok(card.includes('"\\(starter.name) can\'t see photos with this brain"'),
    "the unsighted line names the brain as the limit — never vision itself");
});

test("vision clarity: a sight-losing pick is held for its warning", () => {
  assert.ok(picker.includes("private func pickBrain(entryID: String?, plainName: String, starter: PersonaStarter)"),
    "every pick runs through the one path");
  const pick = section(picker, "private func pickBrain", "private func applyBrainPick");
  assert.ok(pick.includes("current == vision.id, landsOn != vision.id, ModelStore.isPresent(vision)"),
    "the hold fires only while sight is actually on and the pick lands off Vision");
  assert.ok(pick.includes("pendingBrainPick = PendingBrainPick("),
    "the pick is held, not applied");
  const card = section(picker, "private func brainCard(_ starter: PersonaStarter)", "// MARK: - The Advanced card");
  assert.ok(card.includes('"Turn off \\(starter.name)\'s photo sight?"'),
    "the warning names what is about to be lost");
  assert.ok(card.includes('"Use \\(pick.plainName) anyway"'),
    "applying takes the operator's explicit word");
  assert.ok(card.includes('"Keep the Everyday vision brain"'),
    "and keeping sight is the cancel");
  assert.ok(card.includes("pickBrain(entryID: nil,"),
    "the reset row runs through the same held path");
});

test("call: Analyze Photo asks its source — camera or library", () => {
  const dock = section(callView, "private var callDockRow", "private var startCallButton");
  assert.ok(dock.includes("showPhotoSourceChoice = true"),
    "the dock button asks first now");
  assert.ok(!dock.includes("{ openCamera() }"),
    "the button no longer goes straight to the camera");
  assert.ok(callView.includes('.confirmationDialog("Analyze a photo", isPresented: $showPhotoSourceChoice)'),
    "the choice is a plain two-door dialog");
  assert.ok(callView.includes('Button("Take photo") { openCamera() }'),
    "Take photo runs the camera gate unchanged");
  assert.ok(callView.includes('Button("Choose from library") { showLibraryPicker = true }'),
    "Choose from library is the second door");
  assert.ok(callView.includes(".photosPicker(isPresented: $showLibraryPicker, selection: $libraryPhotoItem"),
    "the library picker presents from the choice");
  assert.ok(callView.includes("call.sendPhotoTurn(rawImageData: data)"),
    "a library photo joins the call through the camera's own send path");
  assert.ok(callView.includes("private func openCamera()"),
    "the camera's permission gate itself is untouched");
});

test("shield badge: the level rides the Shield tab, next to its item", () => {
  const shieldAt = rootView.indexOf("ShieldHubView()");
  const badgeAt = rootView.indexOf('.badge("D\\(shieldStatus.level)")');
  const labelAt = rootView.indexOf('Label("Shield", systemImage: "shield")');
  assert.ok(shieldAt >= 0 && badgeAt > shieldAt && labelAt > badgeAt,
    "the badge hangs on the Shield tab's root, beside its tab item");
  assert.ok(rootView.includes('@AppStorage("gus.shield.enabled")') &&
            rootView.includes('@AppStorage("gus.shield.posture")'),
    "the badge reads ShieldSettings' own keys — no parallel state");
});
