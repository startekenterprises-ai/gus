/**
 * v0.85.0: the field fixes from the 2026-12-11 v0.84.0
 * test — screenshots are the evidence for each pin:
 *
 *  - Stage directions read aloud: the Doctor's reply ended
 *    "(avatar winks)" and the call spoke it. The style
 *    block (both apps, same words) forbids body narration,
 *    and the strip mirrors the core's on every speech path
 *    (SpokenForm, CallSession.speakText, the Mac's
 *    advanceVoiceSpeech). The strip's behavior itself is
 *    pinned in spoken-form.test.ts; here the mirrors and
 *    the prompt are pinned so no surface drifts.
 *  - The pin-a-task sheet was unusable: intro over the
 *    header, examples truncated, the custom field squeezed
 *    invisible. Both sheets now lead with the field, wrap
 *    the examples in full, and scroll.
 *  - The keyboard would not go away: scroll-drag, a Done
 *    on the keyboard toolbar, send, and a simultaneous tap
 *    all resign it, without taking long-press selection.
 *  - Persona picks landed inconsistently: a pick that
 *    raised the brain-download card kept the sheet open
 *    (Done required), and the Personas tab landed nowhere.
 *    A plain tap now always switches and lands in Chat;
 *    the ⓘ door picks and stays with the cards.
 *  - A bare receipt hash sat in a bar under Chat's mode
 *    caption (the expanded receipt detail wrapping its
 *    hash alone). The detail line speaks the Shield log's
 *    words now, no hash.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const callView = read("apps/ios/App/CallView.swift");
const chatView = read("apps/ios/App/ChatView.swift");
const picker = read("apps/ios/App/PersonaPickerView.swift");
const rootView = read("apps/ios/App/RootView.swift");
const spokenForm = read("apps/ios/Shared/SpokenForm.swift");
const callSession = read("apps/ios/Shared/CallSession.swift");
const iosBrain = read("apps/ios/Shared/LocalBrain.swift");
const macPersona = read("hosts/mac-app/Sources/GusApp/Persona.swift");
const macChat = read("hosts/mac-app/Sources/GusApp/ChatView.swift");
const macModel = read("hosts/mac-app/Sources/GusApp/DesktopModel.swift");

test("the style block forbids stage directions, same words on both apps", () => {
  for (const source of [iosBrain, macPersona]) {
    assert.ok(
      source.includes("Never narrate your own body or avatar: no stage directions,"),
      "the prompt forbids body narration",
    );
    assert.ok(source.includes('no "(avatar winks)", no "(smiles)",'), "the field case is named");
    assert.ok(source.includes("Speak only words meant to be heard."), "the rule closes plainly");
  }
});

test("every speech path strips stage directions before the synthesizer", () => {
  assert.ok(spokenForm.includes("static func stripStageDirections"), "the Swift mirror exists");
  assert.ok(
    spokenForm.includes("raw = stripStageDirections(raw)"),
    "spoken form strips after the approval exemption",
  );
  assert.ok(
    callSession.includes("let text = SpokenForm.collapseRepeats(SpokenForm.stripStageDirections(rawText))"),
    "speakText — both transports' last door — strips",
  );
  assert.ok(
    macModel.includes("Self.stripStageDirections(voiceSpeakQueue.removeFirst())"),
    "the Mac's speech queue strips at the synthesizer",
  );
  // The user-turn avatar actions are untouched: asking Gus
  // to wave still waves him.
  assert.ok(callSession.includes("func noteAvatarAction"), "avatar action detection stands");
});

test("the pin sheet leads with the field, wraps examples, and scrolls (iOS + Mac)", () => {
  for (const source of [callView, macChat]) {
    const sheet = source.slice(source.indexOf("private var pinSheet"));
    assert.ok(sheet.includes("ScrollView {"), "the sheet scrolls");
    assert.ok(
      sheet.indexOf('TextField("Type your own task…"') <
        sheet.indexOf("VisionMode.pinExamples"),
      "the custom field comes before the examples",
    );
    assert.ok(sheet.includes('"Your own task"'), "the field is labeled");
    assert.ok(sheet.includes('"Or pick one of these"'), "the examples are labeled");
    assert.ok(
      sheet.includes(".fixedSize(horizontal: false, vertical: true)"),
      "example text wraps in full, never truncates",
    );
    assert.ok(
      !sheet.includes("Pin a task and GUS stays on it — watching"),
      "the long intro that overlapped the header is gone",
    );
  }
  assert.ok(callView.includes(".presentationDetents([.large])"), "large detent on the phone");
});

test("the keyboard resigns every way Glenn asked, selection intact", () => {
  assert.ok(chatView.includes(".scrollDismissesKeyboard(.interactively)"), "chat drag dismisses");
  assert.ok(callView.includes(".scrollDismissesKeyboard(.interactively)"), "transcript/pin drag dismisses");
  assert.ok(
    chatView.includes('Button("Done") { composerFocused = false }'),
    "chat keyboard carries Done",
  );
  assert.ok(
    callView.includes('Button("Done") { composerFocused = false }'),
    "call keyboard carries Done",
  );
  assert.ok(
    callView.includes('Button("Done") { pinFocused = false }'),
    "pin keyboard carries Done",
  );
  // Send resigns on both composers.
  assert.ok(
    chatView.includes("model.send()\n                    // Sent means done typing"),
    "chat send resigns",
  );
  assert.ok(callView.includes("composerFocused = false\n        call.sendTypedMessage(text)"), "call send resigns");
  // Background taps are simultaneous — long-press copy and
  // context menus keep their gestures.
  assert.ok(chatView.includes(".simultaneousGesture("), "chat tap is simultaneous");
  assert.ok(callView.includes(".simultaneousGesture("), "transcript tap is simultaneous");
  assert.ok(chatView.includes(".textSelection(.enabled)"), "bubble selection stands");
  // The Mac: Esc and click-away resign the composer.
  assert.ok(macChat.includes(".onExitCommand { composerFocused = false }"), "Mac Esc resigns");
  assert.ok(macChat.includes(".simultaneousGesture("), "Mac click-away is simultaneous");
});

test("a plain persona tap always switches and lands in Chat; ⓘ stays with the cards", () => {
  assert.ok(
    !picker.includes("downloadOffer == nil { dismiss() }"),
    "the download card no longer holds the sheet open",
  );
  assert.ok(picker.includes("stayForDetails: Bool = false"), "stay is the explicit exception");
  assert.ok(picker.includes("if dismissOnSelect { dismiss() }"), "sheet pick closes the sheet");
  assert.ok(picker.includes("onPick?()"), "tab pick lands via the host");
  assert.ok(
    picker.includes("{ choose(starter, stayForDetails: true) }"),
    "the ⓘ door picks and stays",
  );
  assert.ok(picker.includes('"info.circle.fill"'), "the details affordance is visible");
  assert.ok(
    !rootView.includes('Label("Personas"'),
    "v0.100.14: Personas leaves the tab bar (avatar sheet lands in Chat)",
  );
  assert.ok(rootView.includes("TabView(selection: $selectedTab)"), "the tab selection is owned");
});

test("no bare receipt hash on the chat surface", () => {
  assert.ok(!chatView.includes("receipt.hash.prefix"), "the hash left the detail line");
  assert.ok(
    chatView.includes('return "\\(day) · \\(receipt.posture.displayName) posture · rules \\(receipt.rulesVersion)"'),
    "the detail line speaks the Shield log's words",
  );
});
