import {test} from "node:test";import assert from "node:assert/strict";import {readFileSync} from "node:fs";
const r=(p:string)=>readFileSync(p,"utf8");
test("kid friendly advanced default off both platforms",()=>{
 for(const f of ["apps/ios/App/AvatarCreatorView.swift","hosts/mac-app/Sources/GusApp/MacAvatarCreatorView.swift"]){
  const t=r(f);assert.ok(t.includes("showAdvanced = false"),f);assert.ok(t.includes('Toggle("Advanced"'),f);
  assert.ok(t.includes("prefix(4)"),f);assert.ok(t.includes('"Regular"'),f);}
 const ios=r("apps/ios/App/AvatarCreatorView.swift");
 assert.ok(ios.includes('framing == "full" ? 205 : 300'));assert.ok(ios.includes("Skip photos"));
});
test("version 0.100.12",()=>{assert.ok(r("package.json").includes('"version": "0.100.12"'));assert.equal(r("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.100.12;").length-1,8);});
