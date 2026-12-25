/**
 * v0.92.14: full-screen board branch types.
 *
 * Glenn's archive failed at WatchCommunicatorView.swift
 * line 456: "branches have mismatching types
 * 'ModifiedContent<some View,
 * AccessibilityAttachmentModifier>' and 'some View'".
 * fullScreenBoard's image branch ends in an
 * accessibility modifier while the text branch is its
 * own opaque view; without @ViewBuilder the if/else
 * branches must share one opaque type. boardImage
 * already carried the builder — fullScreenBoard now
 * matches it.
 *
 * Swift is text-pinned (the local suite does not
 * compile Swift; Glenn's archive is that gate).
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");
const view = read("apps/ios/Watch/WatchCommunicatorView.swift");

test("fullScreenBoard is a ViewBuilder so its branches typecheck", () => {
  assert.match(
    view,
    /@ViewBuilder\n {4}private var fullScreenBoard: some View \{/);
  // Both branches still present: image with its
  // accessibility label, text via fullScreenText.
  assert.match(view, /Board image\. Tap to show the controls again\./);
  assert.match(view, /\} else \{\n {12}fullScreenText\n {8}\}/);
});

test("boardImage keeps its ViewBuilder (same pattern)", () => {
  assert.match(
    view,
    /@ViewBuilder\n {4}private var boardImage: some View \{/);
});

test("version 0.100.15 in every spot", () => {
  assert.match(read("package.json"), /"version": "0\.100\.15"/);
  assert.match(read("packages/shared/src/version.ts"), /0\.100\.15/);
  assert.equal((read("site-facts.json").match(/0\.100\.15/g) ?? []).length, 2);
  assert.equal(
    (read("apps/ios/GUS.xcodeproj/project.pbxproj")
      .match(/MARKETING_VERSION = 0\.100\.15/g) ?? []).length, 8);
});
