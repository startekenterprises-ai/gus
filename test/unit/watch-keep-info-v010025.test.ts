import test from "node:test"; import assert from "node:assert/strict"; import {readFileSync} from "node:fs";
const r=(p:string)=>readFileSync(p,"utf8");
test("keep showing details behind info tap, pills pinned",()=>{
 const s=r("apps/ios/Watch/WatchCommunicatorView.swift");
 assert.ok(s.includes('Image(systemName: "info.circle")'));
 assert.ok(s.includes(".sheet(isPresented: $keepInfo)"));
 assert.ok(s.includes('Toggle("Keep showing"'));
 assert.ok(!s.includes('Text("Board stays front/full-contrast.'));
 for(const m of ["Name","Message","Captions","Image","Song"]) assert.ok(s.includes(`"${m}"`),m);
 assert.ok(s.includes(".padding(.trailing, 14)"));
});
test("version 0.100.29 build 104",()=>{
 assert.ok(r("package.json").includes('"version": "0.100.29"'));
 const pbx=r("apps/ios/GUS.xcodeproj/project.pbxproj");
 assert.equal(pbx.split("MARKETING_VERSION = 0.100.29;").length-1,8);
 assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 106;").length-1,8);
});
