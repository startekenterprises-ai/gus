/**
 * v0.100.41/build 118: Caretaker lockdown check-in ->
 * family cloud -> daughter sees Mom's check-in.
 * Backend contract (fixed, built in parallel):
 * POST https://id.startekenterprises.com/api/checkins
 * Bearer JWT {answers, summary, wouldLikeContact,
 * idempotencyKey, synthetic:true} -> {ok, id,
 * portalMirror}; GET /api/checkins -> {ok, checkins:
 * [{id, at, answers, summary, wouldLikeContact,
 * portalMirror}]} — customer_admin tenant list, patient
 * own. iPhone: CaretakerStore.record saves locally
 * first, posts when CloudIdentity is signed in
 * (validJWT), end card combines local + family cloud
 * posted/saved-only + board row, never blocks on
 * failure. Settings Cloud account gains Family
 * check-ins (refresh; 403 in plain words). Mac parity:
 * same Family check-ins surface in its Cloud account
 * block, honestly not-linked (no Mac cloud session/JWT
 * yet — never a fake empty list). Synthetic only.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
const read = (p: string) => readFileSync(join(process.cwd(), p), "utf8");
const cloud = read("apps/ios/App/CloudIdentity.swift");
const caretaker = read("apps/ios/App/CaretakerView.swift");
const settings = read("apps/ios/App/SettingsView.swift");
const call = read("apps/ios/App/CallView.swift");
const macCloud = read("hosts/mac-app/Sources/GusApp/CloudIdentity.swift");

test("post: endpoint, bearer JWT, contract body, synthetic", () => {
  assert.ok(cloud.includes('Self.backendBase + "/api/checkins"'));
  assert.ok(cloud.includes("https://id.startekenterprises.com"));
  assert.ok(cloud.includes("func postFamilyCheckIn("));
  assert.ok(cloud.includes("await validJWT(forceRefresh: attempt == 1)"));
  for (const field of [
    '"answers": answers',
    '"summary": summary',
    '"wouldLikeContact": wouldLikeContact',
    '"idempotencyKey": idempotencyKey',
    '"synthetic": true',
  ]) assert.ok(cloud.includes(field), field);
  assert.ok(cloud.includes('"Bearer \\(bearer)"'));
  // Signed out is its own outcome, never a silent skip.
  assert.ok(cloud.includes("guard identity != nil else { return .signedOut }"));
  // 401 refresh-retry once; 403 is a real no on fetch.
  assert.ok(cloud.includes("case .backendRefused(401) = error"));
  assert.ok(cloud.includes("case .backendRefused(403) = error"));
  assert.ok(cloud.includes("return .notAllowed"));
  // Short timeout: end card never hangs on the network.
  assert.ok(cloud.includes("request.timeoutInterval = 15"));
});

test("get: tolerant envelope, portalMirror in plain words", () => {
  assert.ok(cloud.includes("func fetchFamilyCheckIns()"));
  assert.ok(cloud.includes('object["checkins"] as? [[String: Any]]'));
  assert.ok(cloud.includes('row["wouldLikeContact"] as? Bool'));
  assert.ok(cloud.includes("portalMirrorWords"));
  assert.ok(cloud.includes("Also mirrored to the family board."));
  assert.ok(cloud.includes("Not mirrored to the family board yet."));
});

test("record: local first, cloud + board, never blocks", () => {
  const record = caretaker.slice(
    caretaker.indexOf("static func record("),
    caretaker.indexOf("static func summary("));
  // Local save precedes both network posts.
  assert.ok(record.indexOf("save(checkIn)") <
    record.indexOf("postFamilyCheckIn("));
  assert.ok(record.indexOf("postFamilyCheckIn(") <
    record.indexOf('"/post_update"'));
  assert.ok(record.includes("idempotencyKey: checkIn.id"));
  assert.ok(record.includes("cloudPosted: false"));
  assert.ok(record.includes("checkIn.cloudPosted = true"));
  // Combined honest end-card words.
  for (const words of [
    "saved on this iPad.",
    "Posted to the family cloud, so family signed in with Google can see it.",
    "Not signed in with Google on this iPad, so it was not posted to the family cloud — saved only here.",
    "The family cloud did not answer, so family can't see it there yet — saved only here for now.",
    "Also posted to the family board row.",
    "The family board row did not answer, so it was not posted there yet.",
    "No family board row is set up.",
  ]) assert.ok(record.includes(words), words);
  // No throw escapes record: failures are words only.
  assert.ok(!record.includes("throws"));
  // Old saved check-ins still decode (optional, no default).
  assert.ok(caretaker.includes("var cloudPosted: Bool?"));
  assert.ok(!caretaker.includes("var cloudPosted: Bool? ="));
  // Both flows share the one record path.
  assert.ok(call.includes("CaretakerStore.record("));
  assert.ok(caretaker.includes(
    "shared only with the family cloud account and family board you set up"));
});

test("settings: family check-ins list, refresh, 403 plain words", () => {
  assert.ok(settings.includes("CloudIdentityView(showFamilyCheckIns: true)"));
  assert.ok(cloud.includes('Text("Family check-ins")'));
  assert.ok(cloud.includes("struct FamilyCheckInsView: View"));
  assert.ok(cloud.includes('Button(loading ? "Refreshing…" : "Refresh")'));
  assert.ok(cloud.includes("await cloud.fetchFamilyCheckIns()"));
  assert.ok(cloud.includes(
    "This Google account can't see family check-ins."));
  assert.ok(cloud.includes("(customer_admin)"));
  assert.ok(cloud.includes(
    "No family check-ins yet. When Mom checks in on her Caretaker iPad signed in with Google, it will show here."));
  assert.ok(cloud.includes("Would like family contact today"));
  assert.ok(cloud.includes(
    "Synthetic/demo check-ins only — no real health data."));
});

test("mac parity: same surface, honestly not linked, no fake list", () => {
  assert.ok(macCloud.includes('Text("Family check-ins")'));
  assert.ok(macCloud.includes('Button("Refresh")'));
  assert.ok(macCloud.includes(
    "the family account (customer_admin) sees them under Family check-ins"));
  assert.ok(macCloud.includes("no cloud session on this Mac"));
  assert.ok(macCloud.includes("Synthetic/demo check-ins only"));
  // Still no credential/client-id invention on the Mac.
  assert.ok(!macCloud.includes("721303561877"));
  assert.ok(!/idToken|accessToken|refreshToken|clientSecret/.test(macCloud));
  assert.ok(!macCloud.includes("/api/checkins"));
});

test("version 0.100.41 build 118 parity", () => {
  assert.ok(read("package.json").includes('"version": "0.100.41"'));
  assert.ok(read("packages/shared/src/version.ts")
    .includes('GUS_VERSION = "0.100.41"'));
  const pbx = read("apps/ios/GUS.xcodeproj/project.pbxproj");
  assert.equal(pbx.split("MARKETING_VERSION = 0.100.41;").length - 1, 8);
  assert.equal(pbx.split("CURRENT_PROJECT_VERSION = 118;").length - 1, 8);
  assert.equal(read("site-facts.json").split('"0.100.41"').length - 1, 2);
});
