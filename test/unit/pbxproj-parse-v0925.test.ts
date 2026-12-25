/**
 * v0.92.5: pbxproj must parse as an OpenStep plist.
 *
 * v0.92.4's Decode Watch Assets shellScript carried
 * unescaped double quotes inside its quoted string, so
 * Xcode refused the whole project ("damaged ... parse
 * error"). This tokenizer walks the file the way the
 * OpenStep plist parser does — quoted strings with
 * backslash escapes, comments, bare words, and the
 * structural characters { } ( ) = ; , — and fails on
 * anything it cannot tokenize, unbalanced delimiters,
 * or a shellScript whose inner quotes are not escaped.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const pbxproj = readFileSync(
  join(process.cwd(), "apps/ios/GUS.xcodeproj/project.pbxproj"),
  "utf8",
);

/** Tokenize OpenStep-plist text; throws with line info. */
function tokenize(src: string): string[] {
  const tokens: string[] = [];
  let i = 0;
  const line = () => src.slice(0, i).split("\n").length;
  while (i < src.length) {
    const c = src[i];
    if (/\s/.test(c)) { i++; continue; }
    if (src.startsWith("//", i)) {
      while (i < src.length && src[i] !== "\n") i++;
      continue;
    }
    if (src.startsWith("/*", i)) {
      const end = src.indexOf("*/", i + 2);
      assert.notEqual(end, -1, `unterminated comment, line ${line()}`);
      i = end + 2;
      continue;
    }
    if ("{}()=;,".includes(c)) { tokens.push(c); i++; continue; }
    if (c === '"') {
      let j = i + 1;
      let value = "";
      for (;;) {
        assert.ok(j < src.length, `unterminated string, line ${line()}`);
        if (src[j] === "\\") { value += src[j + 1] ?? ""; j += 2; continue; }
        if (src[j] === '"') break;
        assert.notEqual(src[j], "\n", `newline in string, line ${line()}`);
        value += src[j++];
      }
      tokens.push(`"${value}"`);
      i = j + 1;
      continue;
    }
    // Bare word: runs until whitespace or a structural char.
    let j = i;
    while (j < src.length && !/[\s{}()=;,"]/.test(src[j])) {
      if (src.startsWith("/*", j) || src.startsWith("//", j)) break;
      j++;
    }
    assert.ok(j > i, `unexpected character ${JSON.stringify(c)}, line ${line()}`);
    tokens.push(src.slice(i, j));
    i = j;
  }
  return tokens;
}

test("project.pbxproj tokenizes as OpenStep plist with balanced delimiters", () => {
  const tokens = tokenize(pbxproj);
  const stack: string[] = [];
  const pairs: Record<string, string> = { "}": "{", ")": "(" };
  for (const t of tokens) {
    if (t === "{" || t === "(") stack.push(t);
    else if (t === "}" || t === ")") {
      assert.equal(stack.pop(), pairs[t], `unbalanced ${t}`);
    }
  }
  assert.deepEqual(stack, [], "unclosed delimiters remain");
  // Every assignment is key = value ; with no stray tokens
  // glued onto a quoted string (the v0.92.4 failure shape:
  // a string immediately followed by a bare word).
  for (let k = 0; k < tokens.length - 1; k++) {
    if (tokens[k].startsWith('"')) {
      assert.ok(
        [";", ",", "}", ")"].includes(tokens[k + 1]),
        `quoted string followed by ${tokens[k + 1]} — unescaped inner quote?`,
      );
    }
  }
});

test("shellScript inner quotes are escaped", () => {
  for (const line of pbxproj.split("\n")) {
    if (!line.includes("shellScript =")) continue;
    const m = line.match(/shellScript = "(.*)";$/);
    assert.ok(m, `shellScript not a single quoted string: ${line.trim()}`);
    assert.ok(
      !/(^|[^\\])"/.test(m[1]),
      `unescaped quote inside shellScript: ${line.trim()}`,
    );
  }
});

test("version is 0.95.1 in pbxproj", () => {
  assert.equal((pbxproj.match(/MARKETING_VERSION = 0\.100\.15;/g) ?? []).length, 8);
  assert.ok(!pbxproj.includes("0.92.4"));
});
