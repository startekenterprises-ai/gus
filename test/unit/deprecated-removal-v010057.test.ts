import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
const read=(p:string)=>readFileSync(p,"utf8");
test("v0.100.58 deprecated remnants removed",()=>{
 const mac=read("hosts/mac-app/Sources/GusApp/CloudIdentity.swift");
 const macBoard=read("hosts/mac-app/Sources/GusApp/BoardView.swift");
 const iosBoard=read("apps/ios/App/BoardView.swift");
 const server=read("packages/panel/src/server.ts");
 const core=read("packages/control-plane/src/crew-pair.ts");
 for(const s of [mac,macBoard,iosBoard,server,core]){
   assert.ok(!s.includes("/api/crew-pair/redeem"));
   assert.ok(!s.includes("Advanced: paste invite"));
   assert.ok(!s.includes("Paste your personal Portal token"));
 }
 assert.ok(!core.includes("redeemCrewPair")); assert.ok(!core.includes("parseCrewPairPaste"));
 assert.ok(!macBoard.includes("oneSignInBanner")); assert.ok(!macBoard.includes("MacBoardSettings.token"));
 assert.ok(!iosBoard.includes("BoardSettings.token"));
 assert.ok(macBoard.includes("MacCloudLink.freshJWT()"));
 assert.ok(iosBoard.includes("CloudIdentityStore.shared.validJWT()"));
 assert.ok(mac.includes("One Connect area for every agent"));
 assert.ok(mac.includes("other GUSes connect the same way"));
 assert.ok(mac.includes("deeper trust tier"));
 assert.ok(!existsSync("test/unit/crew-pair-v010046.test.ts"));
});
