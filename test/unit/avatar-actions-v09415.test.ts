import {test} from "node:test";import assert from "node:assert/strict";import {readFileSync} from "node:fs";
const r=(p:string)=>readFileSync(p,"utf8");
test("glasses options restored, custom default off opt-in",()=>{
 const c=r("apps/ios/App/CallView.swift");
 assert.ok(c.includes('eyeReflectionCustom = false'));
 assert.ok(c.includes("eyeReflectionOn && call.watchOn && !stageHidden"));
 assert.ok(!c.includes("!customAvatar.isActive\n            && AvatarLibraryStore"));
});
test("spin ends facing forward, new actions, voice commands",()=>{
 const s=r("apps/ios/App/VRMStage/vrm-stage.js");
 assert.ok(s.includes("gusBaseHeading=Dt.scene.rotation.y"));
 for(const a of ["turnAround","faceMe","bend","jump","dance"]) assert.ok(s.includes(a+":{"),a);
 assert.ok(s.includes("gusBaseHeading+gusHeadingOffset"));
 const cs=r("apps/ios/Shared/CallSession.swift");
 for(const w of ['"faceMe"','"turnAround"','"dance"','"jump"','"bend"']) assert.ok(cs.includes(w),w);
 assert.ok(r("apps/ios/App/AvatarCreator.swift").includes("case dance"));
 assert.equal(r("apps/ios/App/AvatarCreator.swift"),r("hosts/mac-app/Sources/GusApp/AvatarCreator.swift"));
});
test("moves cheat sheet buttons + checkbox",()=>{
 const c=r("apps/ios/App/CallView.swift");
 assert.ok(c.includes("struct MovesCheatSheet"));assert.ok(c.includes("showMovesButton"));
 assert.ok(c.includes("say: dance"));assert.ok(c.includes("playAvatarAction"));
});
test("version 0.100.18",()=>{assert.ok(r("package.json").includes('"version": "0.100.18"'));assert.equal(r("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.100.18;").length-1,8);assert.equal(r("site-facts.json").split('"0.100.18"').length-1,2);});
