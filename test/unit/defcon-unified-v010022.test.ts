import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { parseDefcon, unifiedDefcon } from "../../packages/control-plane/src/defcon.js";
const read=(p:string)=>readFileSync(p,"utf8");
test("one DEFCON: 5 OPEN permissive by design, not degraded",()=>{
 const u=unifiedDefcon(parseDefcon(null),{governorMode:"permissive",shieldProvisioned:true});
 assert.equal(u.level,5); assert.equal(u.name,"OPEN"); assert.equal(u.shield_state,"auto");
 assert.ok(u.shield_health.includes("by design"));
 assert.equal(unifiedDefcon(parseDefcon(null),{killed:true}).level,1);
 assert.equal(unifiedDefcon(parseDefcon(null),{shieldProvisioned:false}).level,1);
});
test("autonomy: dispatch/board executeTask, no human Send",()=>{
 const b=read("packages/control-plane/src/board-service.ts");
 assert.ok(b.includes("executeTask")); assert.ok(b.includes("autonomous job"));
 assert.ok(read("packages/control-plane/src/main.ts").includes("host.runSystemJob(conversationId, prompt"));
});
test("surfaces unified + settings search finds defcon",()=>{
 assert.ok(read("hosts/mac-app/Sources/GusApp/ProtectionStatus.swift").includes('"OPEN"'));
 assert.ok(!read("hosts/mac-app/Sources/GusApp/ProtectionStatus.swift").includes('return "DEGRADED"'));
 assert.ok(read("apps/ios/Packages/ShieldKit/Sources/ShieldKit/ProtectionStatus.swift").includes("case .permissive: return .steady"));
 assert.ok(read("hosts/mac-app/Sources/GusApp/SettingsWindow.swift").includes("defcon allowance accelerator"));
});
test("version 0.100.42 build 101 parity",()=>{
 assert.ok(read("package.json").includes('"version": "0.100.42"'));
 const pbx=read("apps/ios/GUS.xcodeproj/project.pbxproj");
 assert.equal(pbx.split("MARKETING_VERSION = 0.100.42;").length-1,8);
 assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 119;").length-1,8);
});
