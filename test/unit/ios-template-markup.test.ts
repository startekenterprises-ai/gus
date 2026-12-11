/**
 * v0.71.2: the chat-template markup strip.
 *
 * Field case, 2026-12-06 23:20 ET (screenshot from the
 * operator's iPhone, an on-device live call): the reply read
 * "…What do you think? Is it still a dream or can we make it
 * happen? <|imend|> > <|imstart|>assistant The great mystery
 * of the cosmos calls your name!" — the on-device brain ran
 * past the end of its turn by spelling the ChatML markers as
 * literal text. The un-underscored lookalikes (<|imend|>,
 * <|imstart|>) are not the real special tokens (<|im_end|>,
 * <|im_start|>), so the token-id stop never fired, generation
 * continued into a fabricated next assistant turn, and the
 * markup + continuation landed in the transcript and the
 * speech queue unstripped.
 *
 * The fix, pinned here:
 *  - The sanitizer lives at the codebase's text-finalizing
 *    seam: stripTemplateMarkup in the TS core
 *    (packages/channels/voice/src/spoken-form.ts, the original)
 *    runs as rule 0 of toSpokenForm, and its Swift mirror in
 *    SpokenForm.swift runs as rule 0 of SpokenForm.apply.
 *    Both carry the SAME four markers — both spellings — and
 *    cut at the earliest one. The TS behavior is pinned in
 *    spoken-form.test.ts.
 *  - The on-device stream gets the stream-level half:
 *    LocalBrain's TemplateGuard (ThinkGuard's sibling) cuts
 *    the delta stream at the first marker and swallows the
 *    rest, so a fabrication that runs for many sentences
 *    still reaches neither the transcript nor the speech
 *    queue. It is wired AHEAD of ThinkGuard in respond —
 *    the one seam chat, debate, and call turns all pass
 *    through, whose streamed sentences and returned text
 *    are the transcript and the TTS queue.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const spokenFormTs = read("packages/channels/voice/src/spoken-form.ts");
const spokenFormSwift = read("apps/ios/Shared/SpokenForm.swift");
const localBrain = read("apps/ios/Shared/LocalBrain.swift");

const MARKERS = ["<|im_end|>", "<|im_start|>", "<|imend|>", "<|imstart|>"];

test("the TS original carries the sanitizer and all four markers", () => {
  assert.ok(spokenFormTs.includes("export function stripTemplateMarkup"));
  for (const marker of MARKERS) {
    assert.ok(spokenFormTs.includes(`"${marker}"`), `TS missing ${marker}`);
  }
  // Rule 0: the strip runs inside toSpokenForm, before the trim.
  // (let, not const, since v0.85.0: rule 1.5 reassigns raw
  // through the stage-direction strip.)
  assert.ok(spokenFormTs.includes("let raw = stripTemplateMarkup(text).trim();"));
});

test("the Swift mirror carries the same sanitizer and the same four markers", () => {
  assert.ok(spokenFormSwift.includes("static func stripTemplateMarkup"));
  assert.ok(spokenFormSwift.includes("static let templateMarkup"));
  for (const marker of MARKERS) {
    assert.ok(spokenFormSwift.includes(`"${marker}"`), `Swift missing ${marker}`);
  }
  // Rule 0: the strip runs inside SpokenForm.apply, before the trim.
  // (var since v0.85.0: rule 1.5 reassigns raw through the
  // stage-direction strip.)
  assert.ok(
    spokenFormSwift.includes(
      "var raw = stripTemplateMarkup(text).trimmingCharacters(in: .whitespacesAndNewlines)",
    ),
  );
});

test("the mirror cuts at the EARLIEST marker and cleans the cut", () => {
  // Earliest-of-all spellings: the mirror tracks the lowest
  // range lowerBound across every marker, not the first
  // marker in list order that happens to appear.
  assert.ok(spokenFormSwift.includes("range.lowerBound < cut!"));
  // The dangling-separator cleanup: trailing ">" and
  // whitespace are stripped from the cut point.
  assert.ok(spokenFormSwift.includes('last == ">" || last.isWhitespace'));
});

test("the on-device stream is cut by TemplateGuard, ahead of ThinkGuard", () => {
  assert.ok(localBrain.includes("private struct TemplateGuard"));
  // The guard consults the mirror's marker list — one list,
  // two consumers, no second spelling table to drift.
  assert.ok(localBrain.includes("SpokenForm.templateMarkup"));
  // Wired in respond: deltas pass through the template guard
  // BEFORE the think guard, on the way to the splitter whose
  // sentences are the transcript and the speech queue.
  assert.ok(localBrain.includes("think.feed(template.feed(delta), into: splitter)"));
  // The cut is permanent: once cut, the guard serves nothing.
  assert.ok(localBrain.includes("if cut { return \"\" }"));
});
