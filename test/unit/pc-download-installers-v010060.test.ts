import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
const read = (p: string) => readFileSync(p, "utf8");
test("version 0.100.60 build 137 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.60"'));
  assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.60"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.60;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 137;").length - 1, 8);
});
test("web download prompt OS-detects, honest unsigned alpha", () => {
  const h = read("hosts/pc-companion/web-download-prompt.html");
  for (const w of ["Windows","Mac","Linux","unsigned","SmartScreen","PC Shield","kill switch"]) assert.ok(h.includes(w), w);
  assert.ok(read("packages/panel/src/server.ts").includes("/api/pc-companion/download-info"));
});
test("windows installer packaging unsigned alpha", () => {
  for (const f of ["hosts/windows-app/install-gus-pc.ps1","hosts/windows-app/gus-pc.iss","hosts/windows-app/build-installer.ps1","hosts/windows-app/README.md"]) assert.ok(existsSync(f), f);
  assert.ok(read("hosts/windows-app/README.md").includes("Unsigned alpha"));
  assert.ok(read("hosts/windows-app/install-gus-pc.ps1").includes("LOCALAPPDATA"));
});
test("linux companion support", () => {
  for (const f of ["hosts/linux-app/install-gus-pc.sh","hosts/linux-app/gus-pc.service"]) assert.ok(existsSync(f), f);
  const ex = read("packages/control-plane/src/pc-executor.ts");
  for (const w of ["pkexec","gnome-screenshot","grim","ydotool"]) assert.ok(ex.includes(w), w);
});
