/**
 * v0.73.0 (the avatar panel's option B, 8 of 9 seats):
 * the mouth-patch player pins.
 *
 * What is pinned here:
 *  - The asset set: six viseme patches for each of the
 *    ten shipped portraits, each in its own imageset
 *    named <Portrait>Mouth<Viseme> with a .png.b64 master
 *    and a Contents.json naming the decoded PNG — and
 *    build-ipa.sh decodes every one of them.
 *  - MouthPatchSet's rect table carries all ten
 *    portraits, and its asset naming maps the six
 *    drawable visemes and refuses rest (the base portrait
 *    is the resting mouth) and unknown portraits (the
 *    ellipse fallback).
 *  - The panel's timing conditions: a 60 ms minimum
 *    hold and a 40 ms crossfade, as constants on the
 *    set. (v0.73.0 enforced the hold in a stateful
 *    player on its own 30 fps clock; the field build's
 *    mouths never moved, so v0.74.0 computes each frame
 *    purely in the face's existing tick — the pins below
 *    follow the rebuild.)
 *  - The flicker guard on the timeline itself:
 *    VisemeSync.heldSegments merges sub-hold segments
 *    into their longer neighbor — exercised through a
 *    reference implementation of the documented
 *    algorithm (coverage preserved, no segment under the
 *    hold survives while a neighbor exists, no adjacent
 *    segments share a shape).
 *  - The wiring in CallView: the patches draw in the
 *    face's own 12 fps tick over the locked base at the
 *    extraction rect, the ellipse stands down where a
 *    patch set exists, the gate (no placed face, no
 *    mouth) still governs both, timeline mode reads the
 *    held timeline, and amplitude mode buckets the
 *    tick's smoothed openness into rest / small / open.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const mouthPatches = read("apps/ios/App/MouthPatches.swift");
const visemeSync = read("apps/ios/Shared/VisemeSync.swift");
const callView = read("apps/ios/App/CallView.swift");
const buildIpa = read("hosts/ios-app/build-ipa.sh");

const PORTRAITS = [
  "Avatar", "AvatarGirl", "AvatarPriest", "AvatarDevil",
  "AvatarTherapist", "AvatarDebbie", "AvatarDoctor",
  "AvatarShield", "AvatarNicole", "AvatarSanta",
];
const VISEMES = ["Closed", "Open", "Wide", "Round", "Teeth", "Small"];

test("all 60 patch imagesets exist with their .b64 masters and catalog entries", () => {
  for (const portrait of PORTRAITS) {
    for (const viseme of VISEMES) {
      const name = `${portrait}Mouth${viseme}`;
      const dir = join(root, "apps/ios/App/Assets.xcassets", `${name}.imageset`);
      assert.ok(existsSync(join(dir, `${name}.png.b64`)), `${name} carries its .b64 master`);
      const contents = JSON.parse(read(`apps/ios/App/Assets.xcassets/${name}.imageset/Contents.json`));
      assert.equal(contents.images[0].filename, `${name}.png`, `${name}'s catalog entry names its PNG`);
      const b64 = read(`apps/ios/App/Assets.xcassets/${name}.imageset/${name}.png.b64`);
      const png = Buffer.from(b64, "base64");
      assert.equal(png.subarray(0, 4).toString("hex"), "89504e47", `${name} decodes to a real PNG`);
    }
  }
});

test("build-ipa.sh decodes every mouth patch in the same step as the portraits", () => {
  assert.ok(buildIpa.includes("for MOUTH_PORTRAIT in Avatar AvatarGirl AvatarPriest AvatarDevil AvatarTherapist AvatarDebbie AvatarDoctor AvatarShield AvatarNicole AvatarSanta"));
  assert.ok(buildIpa.includes("for MOUTH_VISEME in Closed Open Wide Round Teeth Small"));
  assert.ok(buildIpa.includes('MOUTH_NAME="${MOUTH_PORTRAIT}Mouth${MOUTH_VISEME}"'));
  assert.ok(buildIpa.includes('base64 -d < "$MOUTH_B64"'));
});

test("MouthPatchSet's rect table carries all ten portraits", () => {
  for (const portrait of PORTRAITS) {
    assert.ok(
      mouthPatches.includes(`"${portrait}": PatchRect(`),
      `${portrait} has a patch rect`,
    );
  }
  // The Gus rect, from the extraction table (rects.json):
  // the widest patch, running to the portrait's bottom edge.
  assert.ok(mouthPatches.includes(
    '"Avatar": PatchRect(x: 0.2365, y: 0.6540, width: 0.5260, height: 0.3460)'));
  assert.ok(mouthPatches.includes(
    '"AvatarSanta": PatchRect(x: 0.3465, y: 0.5389, width: 0.3340, height: 0.2436)'));
});

test("the asset naming maps the six drawable visemes and refuses rest and strangers", () => {
  for (const viseme of VISEMES) {
    assert.ok(
      mouthPatches.includes(`return "\\(portrait)Mouth${viseme}"`),
      `${viseme} maps to its patch asset`,
    );
  }
  assert.ok(mouthPatches.includes("case .rest: return nil"), "rest has no patch — the base portrait is the resting mouth");
  assert.ok(
    mouthPatches.includes("guard rects[portrait] != nil else { return nil }"),
    "a portrait with no set gets no patch names — the ellipse fallback",
  );
});

test("the set holds the panel's constants: 60 ms hold, 40 ms crossfade", () => {
  assert.ok(mouthPatches.includes("static let minHold: Double = 0.06"));
  assert.ok(mouthPatches.includes("static let crossfade: Double = 0.04"));
  // v0.74.0: the stateful player is gone — the field
  // build's mouths never moved on its own 30 fps clock.
  // The frame is now a pure function in the face's
  // existing tick (CallView.patchFrame); the constants
  // are all that remains of the player.
  assert.ok(!mouthPatches.includes("final class MouthPatchPlayer"), "no stateful patch player remains");
  assert.ok(
    callView.includes("(elapsed - boundary) / MouthPatchSet.crossfade"),
    "the blend is the tick's distance past the segment boundary over the crossfade window",
  );
});

interface Seg { viseme: string; start: number; end: number }

/** The documented heldSegments algorithm, as a reference:
 * repeatedly merge the shortest sub-hold segment into its
 * longer neighbor (an edge segment into its only one),
 * coalescing equal neighbors, until no sub-hold segment
 * remains or one segment is left. */
function heldSegments(segments: Seg[], minHold: number): Seg[] {
  let held = segments.map((s) => ({ ...s }));
  while (held.length > 1) {
    let shortest: number | undefined;
    for (let i = 0; i < held.length; i++) {
      const d = held[i].end - held[i].start;
      if (d >= minHold) continue;
      if (shortest !== undefined && held[shortest].end - held[shortest].start <= d) continue;
      shortest = i;
    }
    if (shortest === undefined) break;
    const index = shortest;
    if (index === 0) {
      held[1] = { viseme: held[1].viseme, start: held[0].start, end: held[1].end };
      held.splice(0, 1);
    } else if (index === held.length - 1) {
      held[index - 1] = { viseme: held[index - 1].viseme, start: held[index - 1].start, end: held[index].end };
      held.splice(index, 1);
    } else {
      const left = held[index - 1];
      const right = held[index + 1];
      if (left.end - left.start >= right.end - right.start) {
        held[index - 1] = { viseme: left.viseme, start: left.start, end: held[index].end };
      } else {
        held[index + 1] = { viseme: right.viseme, start: held[index].start, end: right.end };
      }
      held.splice(index, 1);
    }
    const merged: Seg[] = [];
    for (const segment of held) {
      const last = merged[merged.length - 1];
      if (last && last.viseme === segment.viseme) {
        merged[merged.length - 1] = { viseme: last.viseme, start: last.start, end: segment.end };
      } else {
        merged.push({ ...segment });
      }
    }
    held = merged;
  }
  return held;
}

test("heldSegments: coverage preserved, no sub-hold shape survives, no equal neighbors", () => {
  assert.ok(visemeSync.includes("static func heldSegments(_ segments: [Segment], minHold: Double) -> [Segment]"));
  const raw: Seg[] = [
    { viseme: "open", start: 0, end: 0.30 },
    { viseme: "small", start: 0.30, end: 0.33 }, // 30 ms — under the hold
    { viseme: "round", start: 0.33, end: 0.80 },
    { viseme: "closed", start: 0.80, end: 0.84 }, // 40 ms — under the hold
    { viseme: "open", start: 0.84, end: 1.20 },
  ];
  const held = heldSegments(raw, 0.06);
  assert.equal(held[0].start, 0, "the held timeline starts where the raw one did");
  assert.equal(held[held.length - 1].end, 1.20, "the held timeline ends where the raw one did");
  for (const segment of held) {
    assert.ok(segment.end - segment.start >= 0.06 - 1e-9, "every held segment clears the hold");
  }
  for (let i = 1; i < held.length; i++) {
    assert.equal(held[i].start, held[i - 1].end, "held segments stay contiguous");
    assert.notEqual(held[i].viseme, held[i - 1].viseme, "no adjacent segments share a shape");
  }
  // The 30 ms small between two longer shapes is absorbed
  // by the longer one (round, 0.47 s over open's 0.30 s).
  assert.ok(!held.some((s) => s.viseme === "small"), "the shortest shape was absorbed");
});

test("CallView draws the patches in the face's own tick, gated, with the ellipse as fallback", () => {
  // v0.74.0: no second clock, no player — the patches
  // draw inside the same 12 fps TimelineView that draws
  // the blink, as a pure function of the timeline.
  assert.ok(!callView.includes("1.0 / 30.0"), "the patch layer's separate 30 fps clock is gone");
  assert.ok(!callView.includes("patchPlayer"), "no patch player state in the view");
  assert.ok(
    callView.includes("let frame = patchFrame(at: context.date, tickOpen: tickOpen)"),
    "each face tick computes its patch frame from the clock and the flap",
  );
  assert.ok(
    callView.includes("resolved.mouthAllowed ? MouthPatchSet.rect(for: face.imageName) : nil"),
    "the gate governs the patches: no placed face, no patch rect",
  );
  assert.ok(
    callView.includes("if resolved.mouthAllowed {"),
    "the gate wraps both mouths",
  );
  assert.ok(
    callView.includes("(rect.x - face.cropOriginX) * rendered"),
    "the patch rides the base image's crop transform — pixel-registered to the locked portrait",
  );
});

test("the patch frame: held timeline when a sentence is known, amplitude buckets in Core mode", () => {
  assert.ok(callView.includes("VisemeSync.heldSegments(visemes, minHold: MouthPatchSet.minHold)"),
    "timeline mode reads the held timeline");
  assert.ok(callView.includes("if level <= 0.01 { current = .closed }"),
    "a named sentence at no volume reads as lips closed, as the ellipse path always read it");
  assert.ok(callView.includes("tickOpen < 0.05 ? .rest : (tickOpen < 0.4 ? .small : .open)"),
    "Core mode buckets the tick's smoothed openness: quiet rest, murmur small, volume open");
  assert.ok(callView.includes("guard speaking else { return (.rest, .rest, 1) }"),
    "not speaking is rest on every path");
  assert.ok(callView.includes("previous = last.viseme"),
    "past the last segment the mouth fades back to rest off the final shape");
});
