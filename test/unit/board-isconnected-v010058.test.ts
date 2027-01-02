import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
const read=(p:string)=>readFileSync(p,"utf8");
test("v0.100.60 BoardSettings.isConnected nonisolated (archive fix)",()=>{
 const iosBoard=read("apps/ios/App/BoardView.swift");
 // CloudIdentityStore is @MainActor; referencing .isSignedIn
 // from nonisolated BoardSettings failed the .57 archive:
 // "main actor-isolated property 'isSignedIn' can not be
 // referenced from a nonisolated context" BoardView.swift:41
 assert.ok(!iosBoard.includes("CloudIdentityStore.shared.isSignedIn"));
 assert.ok(iosBoard.includes('Keychain.read("gus.cloud.identity")'));
});
