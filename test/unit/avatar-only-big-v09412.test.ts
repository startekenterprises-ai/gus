import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read=(p:string)=>readFileSync(p,"utf8");
test("v0.94.18 avatar-only fills screen ~6in",()=>{
 const c=read("apps/ios/App/CallView.swift"),v=read("apps/ios/App/VRMFaceView.swift");
 assert.ok(c.includes("proxy.size.height * 0.96")); assert.ok(c.includes("fullBleed: true"));
 assert.ok(v.includes("fullBleed ? 980 : 360")); assert.ok(c.includes("avatarOnlyControls.toggle()"));
});
test("glasses overlay opt-in on created avatars (v0.94.18), labels shrink",()=>{
 const c=read("apps/ios/App/CallView.swift");
 assert.ok(c.includes("eyeReflectionCustom")); assert.ok(c.includes("minimumScaleFactor(0.55)"));
 assert.ok(c.includes('eyeAutoActive ? "Auto \u2713" : "Auto"'));
});
test("version 0.100.16 in every spot",()=>{
 assert.ok(read("package.json").includes('"version": "0.100.16"'));
 assert.ok(read("packages/shared/src/version.ts").includes('GUS_VERSION = "0.100.16"'));
 assert.equal(read("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.100.16;").length-1,8);
 assert.equal(read("site-facts.json").split('"0.100.16"').length-1,2);
});
