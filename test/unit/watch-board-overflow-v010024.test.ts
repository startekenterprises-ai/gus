import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read=(p:string)=>readFileSync(join(process.cwd(),p),"utf8");
const v=read("apps/ios/Watch/WatchCommunicatorView.swift");
test("board pills visible, toggle clear of page dots (v0.100.24)",()=>{
 assert.match(v,/mode pills \(Name\/Message/);
 assert.match(v,/\.padding\(\.trailing, 14\)/);
 assert.match(v,/maxHeight: 92/);
 assert.match(v,/Board stays front\/full-contrast/);
 assert.match(v,/Toggle\("Keep showing"/);
});
test("approved watch controls do-not-regress",()=>{
 for(const s of ["phone.fill","bubble.left.fill","mic.slash.fill","Double-tap to call","nameTag","message"]) assert.ok(v.includes(s),s);
});
test("version 0.100.24 build 101 parity",()=>{
 assert.match(read("package.json"),/0\.100\.24/);
 const pbx=read("apps/ios/GUS.xcodeproj/project.pbxproj");
 assert.equal((pbx.match(/MARKETING_VERSION = 0\.100\.24;/g)??[]).length,8);
 assert.equal((pbx.match(/CURRENT_PROJECT_VERSION = 101;/g)??[]).length,8);
});
