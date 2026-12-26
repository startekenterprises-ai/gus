import {test} from "node:test";import assert from "node:assert/strict";import {readFileSync} from "node:fs";
const r=(p:string)=>readFileSync(p,"utf8");
test("quality: linear colors, smoother, tapered, GLB export",()=>{
 const a=r("apps/ios/App/AvatarCreator.swift"),m=r("hosts/mac-app/Sources/GusApp/AvatarCreator.swift");
 assert.equal(a,m);assert.ok(a.includes("pow(c.r, 2.2)"));assert.ok(a.includes("let lon = 36"));
 assert.ok(a.includes("radiusEnd"));assert.ok(a.includes("static func makeGLB"));
 assert.ok(a.includes("format conversion creates no quality"));
 assert.ok(!r("apps/ios/App/AvatarCreatorView.swift").includes("Export .glb")); // v0.95.1 Glenn: GLB button removed, makeGLB code stays
});
test("version 0.100.18",()=>{assert.ok(r("package.json").includes('"version": "0.100.18"'));assert.equal(r("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.100.18;").length-1,8);});
