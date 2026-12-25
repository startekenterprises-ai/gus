import {test} from "node:test";import assert from "node:assert/strict";import {readFileSync} from "node:fs";
const r=(p:string)=>readFileSync(p,"utf8");
test("avatar-only keeps camera PiP and glasses overlay",()=>{
 const c=r("apps/ios/App/CallView.swift");
 const stage=c.slice(c.indexOf("private var avatarOnlyStage"),c.indexOf("private var avatarOnlyControlsOverlay"));
 assert.ok(stage.includes("eyeReflectionPair(scale: 2.2)"));
 assert.ok(stage.includes("cameraPiP"));
 assert.ok(stage.includes("if call.watchOn"));
});
test("overlay labels do not hyphenate or wrap",()=>{
 const c=r("apps/ios/App/CallView.swift");
 const o=c.slice(c.indexOf("private var avatarOnlyControlsOverlay"),c.indexOf("private var headerSection"));
 assert.ok(o.includes('.lineLimit(1)'));
 assert.ok(o.includes("Show call screen"));
});
test("repetition guard collapses label spam",()=>{
 const s=r("apps/ios/Shared/SpokenForm.swift");
 assert.ok(s.includes("static func collapseRepeats"));
 assert.ok(s.includes("j - i >= 3"));
 assert.ok(r("apps/ios/Shared/CallSession.swift").includes("SpokenForm.collapseRepeats"));
});
test("version 0.100.12",()=>{assert.ok(r("package.json").includes('"version": "0.100.12"'));assert.equal(r("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.100.12;").length-1,8);assert.equal(r("site-facts.json").split('"0.100.12"').length-1,2);});
