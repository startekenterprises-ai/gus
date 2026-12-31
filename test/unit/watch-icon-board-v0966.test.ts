import {test} from "node:test";import assert from "node:assert/strict";import {readFileSync} from "node:fs";import {createHash} from "node:crypto";
const r=(p:string)=>readFileSync(p,"utf8");
test("watch icon circle-safe master, catalog assigned",()=>{
 const buf=Buffer.from(r("apps/ios/WatchIconMasters/AppIcon-1024.png.b64").trim(),"base64");
 assert.equal(buf.readUInt32BE(16),1024);assert.equal(buf[25],2);
 // gold span 785px = 76.7% diameter, centered (120..904) — pinned by hash
 assert.equal(createHash("sha256").update(buf).digest("hex"),"affe9564391c114cecbaec3664a23bffc9c1ace45224c36c94a3442385b7a11e");
 const c=JSON.parse(r("apps/ios/Watch/Assets.xcassets/AppIcon.appiconset/Contents.json"));
 assert.equal(c.images.length,16);
 for(const i of c.images){assert.ok(i.filename&&i.size&&i.scale,i.filename);
  const b=Buffer.from(r("apps/ios/WatchIconMasters/"+i.filename+".b64").trim(),"base64");
  const px=Math.round(parseFloat(i.size)*parseInt(i.scale));
  assert.equal(b.readUInt32BE(16),px,i.filename);}
 assert.ok(c.images.filter((i:any)=>i.role).length>=15);
});
test("board picker presents from own row, never filtered section",()=>{
 const w=r("apps/ios/App/WatchFaceView.swift");
 assert.ok(w.includes("BoardImagePickerRow(disabled: boardImageBusy)"));
 assert.ok(!w.includes(".photosPicker(isPresented:"));
 assert.ok(!w.includes("boardImagePicker"));
 for(const s of ["picker-open","picked-loading","picked-decoding","picked-saving","done"])
  assert.ok(w.includes(`boardImageBreadcrumb("${s}")`),s);
});
test("version 0.100.21 build 87",()=>{
 assert.ok(r("package.json").includes('"version": "0.100.48"'));
 const pbx=r("apps/ios/GUS.xcodeproj/project.pbxproj");
 assert.equal(pbx.split("MARKETING_VERSION = 0.100.48;").length-1,8);
 assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 125;").length-1,8);
 assert.equal(r("site-facts.json").split('"0.100.48"').length-1,2);
});
