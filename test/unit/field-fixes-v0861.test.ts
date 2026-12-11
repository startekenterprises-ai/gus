// GUS v0.86.1 — compile fix. The v0.86.0 pin bar was
// inserted between the debate bar's doc comment /
// @ViewBuilder and its declaration, stacking two
// result-builder attributes on pinBar and leaving
// debateBar without its builder: "only one result
// builder attribute can be attached to a declaration"
// (ChatView.swift:663). This pin scans every Swift
// source so no declaration ever carries two stacked
// builder attributes again.

import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import test from "node:test";

const root = process.cwd();

function swiftFiles(dir: string): string[] {
  const out: string[] = [];
  for (const entry of readdirSync(join(root, dir), { withFileTypes: true })) {
    const rel = join(dir, entry.name);
    if (entry.isDirectory()) out.push(...swiftFiles(rel));
    else if (entry.name.endsWith(".swift")) out.push(rel);
  }
  return out;
}

const builderAttr =
  /^\s*@(ViewBuilder|ToolbarContentBuilder|SceneBuilder|CommandsBuilder|WidgetBundleBuilder)\b/;

test("no stacked result-builder attributes in any Swift source", () => {
  const files = [...swiftFiles("apps/ios"), ...swiftFiles("hosts/mac-app")];
  assert.ok(files.length > 20, "scan actually covers the Swift tree");
  for (const file of files) {
    const lines = readFileSync(join(root, file), "utf8").split("\n");
    let prevWasBuilder = false;
    let prevLine = 0;
    lines.forEach((line, i) => {
      const trimmed = line.trim();
      if (!trimmed || trimmed.startsWith("//")) return;
      const isBuilder = builderAttr.test(line);
      assert.ok(
        !(isBuilder && prevWasBuilder),
        `${file}:${i + 1} stacks a builder attribute on the one at line ${prevLine}`,
      );
      prevWasBuilder = isBuilder;
      prevLine = i + 1;
    });
  }
});

test("debate bar and pin bar each keep exactly one @ViewBuilder", () => {
  const chat = readFileSync(join(root, "apps/ios/App/ChatView.swift"), "utf8");
  assert.match(chat, /@ViewBuilder\n    private var pinBar: some View \{/);
  assert.match(chat, /@ViewBuilder\n    private var debateBar: some View \{/);
});
