import {test} from "node:test";import assert from "node:assert/strict";import {readFileSync} from "node:fs";
const r=(p:string)=>readFileSync(p,"utf8");
test("board picker uses modifier, one sheet only, no shared library",()=>{
 const w=r("apps/ios/App/WatchFaceView.swift");
 assert.ok(w.includes(".photosPicker(isPresented: $boardImagePicker,"));
 assert.ok(!w.includes(".sheet(isPresented: $boardImagePicker)"));
 assert.ok(!w.includes("PhotosPicker(selection: $boardImageItem,"));
 assert.equal((w.match(/\.sheet\(/g)??[]).length,0); // v0.96.1 inline preview, no sheet at all
 assert.ok(!w.includes("photoLibrary: .shared()"));
});
test("breadcrumb names the step, re-entrancy guarded, work deferred",()=>{
 const w=r("apps/ios/App/WatchFaceView.swift");
 for(const s of ["picker-open","picked-loading","picked-decoding","picked-saving","done"])
   assert.ok(w.includes(`boardImageBreadcrumb("${s}")`),s);
 assert.ok(w.includes("guard let item, !boardImageBusy"));
 assert.ok(w.includes("Task.sleep(nanoseconds: 350_000_000)"));
 assert.ok(w.includes("stopped at:"));
});
test("codec bounded for huge/HEIC/pano shapes",()=>{
 const w=r("apps/ios/App/WatchFaceView.swift");
 assert.ok(w.includes("CGImageSourceGetCount(source) > 0"));
 assert.ok(w.includes("kCGImageSourceThumbnailMaxPixelSize: 512"));
 assert.ok(w.includes("for quality in [0.75, 0.55, 0.35]"));
 assert.ok(!w.includes("UIImage(data: raw)"));
});
test("version 0.96.3",()=>{assert.ok(r("package.json").includes('"version": "0.96.3"'));assert.equal(r("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.96.3;").length-1,8);assert.equal(r("site-facts.json").split('"0.96.3"').length-1,2);});
