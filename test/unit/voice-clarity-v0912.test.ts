/**
 * v0.91.2: voice clarity + the preview/test button.
 *
 * The audit: on the iPhone the only engine that speaks is
 * on-device Kokoro (Studio Voice is an unconfigured opt-in
 * that resolves to Kokoro; there is no Apple system voice).
 * On the Mac there are three: macOS system voices, bundled
 * Kokoro on the Mac, and an external speech endpoint.
 * Through v0.91.1 none of that was labeled per voice, main
 * Settings' voice read as everyone's voice while personas
 * silently carried their own, and the iPhone preview could
 * fail invisibly: a small icon beside a row-wide select
 * button (taps selected instead of auditioning), audio
 * session setup behind try? after synthesis, failures
 * printed under the All voices disclosure / under ten
 * persona rows, a bare spinner through a long first
 * preparation, and no retry after a warm-up failure. The
 * Mac persona/settings previews reported "Playing…" even
 * when the audio player never started, and the Kokoro
 * default had no Hear button at the front door.
 *
 * Swift is text-pinned (the local suite does not compile
 * Swift; the app build/archive is that gate).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { HELP_ENTRIES } from "../../packages/panel/src/help.js";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const kokoro = read("apps/ios/Shared/KokoroTTS.swift");
const speechEngine = read("apps/ios/Shared/SpeechEngine.swift");
const iosSettings = read("apps/ios/App/SettingsView.swift");
const personaPicker = read("apps/ios/App/PersonaPickerView.swift");
const personaEditor = read("apps/ios/App/PersonaEditorView.swift");
const macPersona = read("hosts/mac-app/Sources/GusApp/Persona.swift");
const macPersonaViews = read("hosts/mac-app/Sources/GusApp/PersonaViews.swift");
const macDesktop = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");
const macSettings = read("hosts/mac-app/Sources/GusApp/SettingsSections.swift");
const macSettingsWindow = read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift");
const macSidebar = read("hosts/mac-app/Sources/GusApp/SidebarView.swift");

test("source labels: every iPhone voice says on-device Kokoro; Studio is external and not set up", () => {
  assert.match(kokoro, /var sourceLabel: String \{ "On-device Kokoro · this iPhone" \}/);
  assert.match(personaPicker, /voice\.sourceLabel/);
  assert.match(speechEngine, /On-device Kokoro — runs on this iPhone/);
  assert.match(speechEngine, /Studio Voice — external cloud, paid \(not set up yet\)/);
  assert.match(iosSettings, /Picker\("Voice source"/);
});

test("source labels: Mac engines and voices say where they live", () => {
  assert.match(macSettings, /System voices — this Mac/);
  assert.match(macSettings, /External endpoint/);
  assert.match(macSettings, /Kokoro — on this Mac/);
  assert.match(macSettings, /· System voice/);
  assert.match(macSettingsWindow, /Heart — female · Kokoro/);
  assert.match(macSettingsWindow, /custom · external endpoint voice/);
  assert.match(macPersona, /On-device Kokoro · this Mac/);
  assert.match(macPersona, /Kokoro · external speech endpoint/);
  assert.match(macPersonaViews, /voice\.sourceLabel/);
  // v0.94.7: the photo-persona voice picker left
  // the Make me an avatar sheet with its door.
  assert.doesNotMatch(macSidebar, /Voice for this persona/);
});

test("iPhone preview: labeled Hear button, session first with real throws, state in words", () => {
  assert.match(personaPicker, /Label\("Hear", systemImage: "play\.circle"\)/);
  assert.match(personaPicker, /\.frame\(minHeight: 44\)/);
  // Session setup before synthesis, not behind try?.
  const sessionAt = kokoro.indexOf("try session.setCategory(.playback");
  const synthAt = kokoro.indexOf("synthesize(line, voice: voice.id)");
  assert.ok(sessionAt > 0 && synthAt > sessionAt, "audio session configured before synthesis");
  assert.match(kokoro, /try session\.setActive\(true\)/);
  assert.match(kokoro, /overrideOutputAudioPort\(\.speaker\)/);
  assert.doesNotMatch(kokoro, /try\? session\.setCategory/);
  // Status + error surfaces, retry after warm-up failure,
  // no silent call-live refusal.
  assert.match(kokoro, /statusMessage/);
  assert.match(kokoro, /Preparing/);
  assert.match(kokoro, /if case \.failed = KokoroRuntime\.shared\.state/);
  assert.match(kokoro, /Voice previews wait until the call ends/);
  assert.match(kokoro, /Tap Hear to try again/);
});

test("preview state shows above the rows on iPhone Settings, persona card, and editor", () => {
  for (const [name, src] of [["settings", iosSettings], ["picker", personaPicker], ["editor", personaEditor]] as const) {
    assert.match(src, /preview\.statusMessage/, name);
    assert.match(src, /preview\.lastError/, name);
  }
  const statusAt = iosSettings.indexOf("preview.statusMessage");
  const rowsAt = iosSettings.indexOf("KokoroVoice.simpleOptions");
  assert.ok(statusAt > 0 && statusAt < rowsAt, "status above the voice rows");
});

test("persona voice settable inside the persona, current assignment stated, both platforms", () => {
  assert.match(personaPicker, /Voice for \\\(starter\.name\)/);
  assert.match(personaPicker, /Now: \\\(KokoroVoice\.displayName\(for: current\)\)/);
  assert.match(personaPicker, /your pick/);
  assert.match(personaPicker, /shipped voice/);
  assert.match(personaEditor, /Voice for this persona/);
  assert.match(macPersonaViews, /Now: \\\(MacKokoroVoices\.displayName\(for: starter\.assignedVoiceID\)\)/);
  // Mac per-voice Hear without assigning, plus Use.
  assert.match(macPersonaViews, /Hear every voice/);
  assert.match(macPersonaViews, /previewPersonaVoice\(starter, voiceID: voice\.id\)/);
  assert.match(macDesktop, /func previewPersonaVoice\(_ starter: MacPersonaStarter, voiceID: String\)/);
});

test("main Settings is the default voice and lists who overrides it, both platforms", () => {
  assert.match(iosSettings, /shelfHeader\("Voice"/);
  assert.match(iosSettings, /Default now:/);
  assert.match(iosSettings, /Personas with their own voice/);
  assert.match(iosSettings, /ForEach\(LocalBrain\.allPersonas\)/);
  assert.match(macSettings, /Voice — default \(main GUS voice\)/);
  assert.match(macSettings, /Personas with their own voice/);
  assert.match(macSettings, /ForEach\(MacPersona\.allStarters\)/);
  assert.match(macSettings, /Default voice/);
});

test("Mac previews never report Playing into silence; default voice hearable at the front door", () => {
  assert.match(macDesktop, /if player\.play\(\)/);
  assert.match(macDesktop, /Preview couldn't play/);
  assert.match(macSettingsWindow, /if player\.play\(\)/);
  assert.match(macSettingsWindow, /Speaker test couldn't play/);
  assert.doesNotMatch(macDesktop, /personaPreviewPlayer\?\.play\(\)/);
  assert.match(macSettings, /Button\("Hear"\) \{ model\.testDefaultVoice\(\) \}/);
  assert.match(macSettingsWindow, /func testDefaultVoice\(\)/);
});

test("assignments persist in the existing stores; nothing resets a persona voice", () => {
  assert.match(kokoro, /"gus\.voice\.persona\./);
  assert.match(macPersona, /"gus\.voice\.persona\./);
  assert.match(kokoro, /"gus\.voice\.kokoroVoice"/);
});

test("help registry explains default vs persona voices and the Hear button", () => {
  const voice = HELP_ENTRIES.find((e) => e.id === "voice-call");
  assert.ok(voice);
  assert.match(voice.body, /v0\.91\.2 makes voices legible/);
  assert.match(voice.body, /Personas with their own voice/);
  const personas = HELP_ENTRIES.find((e) => e.id === "personas");
  assert.ok(personas);
  assert.match(personas.body, /Voices, plainly \(v0\.91\.2\)/);
});
