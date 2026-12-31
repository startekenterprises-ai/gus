import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read=(p:string)=>readFileSync(p,"utf8");
test("board connecting overlay Mac+iOS, no WebGL",()=>{
 for(const f of ["hosts/mac-app/Sources/GusApp/BoardView.swift","apps/ios/App/BoardView.swift"]){
  const s=read(f);
  assert.ok(s.includes("Connecting to Endeavor board"),f);
  assert.ok(s.includes("BoardConnectingOverlay"),f);
  assert.ok(s.includes("15_000_000_000"),f);
  assert.ok(s.includes("Retry"),f);
  assert.ok(s.includes("Show page"),f);
  assert.ok(s.includes("WKNavigationDelegate"),f);
  assert.ok(s.includes("StarTek Portal Phase 1"),f);
  assert.ok(!s.includes("getContext"),f);
  assert.ok(s.includes("accessibilityReduceMotion"),f);
 }
});
test("version 0.100.21 build 95",()=>{
 assert.ok(read("package.json").includes('"version": "0.100.45"'));
 assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.45"'));
 const pbx=read("apps/ios/GUS.xcodeproj/project.pbxproj");
 assert.equal(pbx.split("MARKETING_VERSION = 0.100.45;").length-1,8);
 assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 122;").length-1,8);
 assert.equal(read("site-facts.json").split('"0.100.45"').length-1,2);
});
test("board top collapsible slim bar persisted",()=>{
 for(const f of ["hosts/mac-app/Sources/GusApp/BoardView.swift","apps/ios/App/BoardView.swift"]){
  const s=read(f);
  assert.ok(s.includes("gus.board.topCollapsed"),f);
  assert.ok(s.includes("gus-top-bar"),f);
  assert.ok(s.includes("Collapse board header"),f);
 }
});
test("board top drag-resize + hint, card filter kept",()=>{
 for(const f of ["hosts/mac-app/Sources/GusApp/BoardView.swift","apps/ios/App/BoardView.swift"]){
  const s=read(f);
  assert.ok(s.includes("gus.board.topHeight"),f);
  assert.ok(s.includes("gus-top-grip"),f);
  assert.ok(s.includes("Cards filter"),f);
  assert.ok(s.includes("drag edge to resize"),f);
 }
});
