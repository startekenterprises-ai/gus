import {test} from "node:test";import assert from "node:assert/strict";import {readFileSync,existsSync} from "node:fs";
const r=(p:string)=>readFileSync(p,"utf8");
test("Iconform bundled and registered on iPhone and Watch",()=>{
 for(const d of ["apps/ios/App","apps/ios/Watch"]){
  assert.ok(existsSync(d+"/Iconform-Regular.ttf.b64"),d);
  assert.ok(existsSync(d+"/Iconform-Bold.ttf.b64"),d);
  assert.ok(r(d+"/IconformFont.swift").includes("CTFontManagerRegisterFontsForURL"),d);
 }
 assert.equal(r("apps/ios/App/IconformFont.swift"),r("apps/ios/Watch/IconformFont.swift"));
 assert.ok(r("apps/ios/App/GUSApp.swift").includes("IconformFont.register()"));
 assert.ok(r("apps/ios/Watch/GUSWatchApp.swift").includes("IconformFont.register()"));
});
test("Iconform is a board font option, preview and wrist render it",()=>{
 const w=r("apps/ios/App/WatchFaceView.swift");
 assert.ok(w.includes('Text("Iconform (GUS)").tag("iconform")'));
 assert.ok(w.includes("lowercase shows as uppercase"));
 assert.ok(w.includes("IconformFont.board(family: boardFontFamily"));
 assert.ok(r("apps/ios/Watch/WatchCommunicatorView.swift").includes("IconformFont.board("));
 assert.ok(r("apps/ios/App/IconformFont.swift").includes('"Iconform-Bold"'));
});
test("version 0.100.16",()=>{assert.ok(r("package.json").includes('"version": "0.100.16"'));assert.equal(r("apps/ios/GUS.xcodeproj/project.pbxproj").split("MARKETING_VERSION = 0.100.16;").length-1,8);assert.equal(r("site-facts.json").split('"0.100.16"').length-1,2);});
