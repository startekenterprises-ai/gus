/**
 * v0.48.0: on-device vision, baby step 1 — the pins.
 *
 * What is pinned here:
 *  - The curated vision brain is a PAIR in the manifest of
 *    record (model + nested projector, both pinned https /
 *    sha256 / bytes), the Swift manifest embeds the same
 *    pins for BOTH files, and the combined size is the
 *    number the fit gate judges.
 *  - The pair machinery: ModelStore presence/removal is
 *    pair-aware, the projector leg resolves through
 *    GUSModelManifest.entry(id:), ModelLibrary downloads
 *    leg by leg with the combined BrainFit gate at its
 *    door, auto-starts the projector leg when the model
 *    lands, and derives the pair's shown state.
 *  - The engine's isolation: chat reaches vision only
 *    through the VisionDescribing protocol; the engine
 *    reaches llama.cpp only through the GUSVisionShim C
 *    door (bridging header import, mtmd entry points, no
 *    fatalError on the path); NO second llama package or
 *    framework was vendored into the project — the shim
 *    calls the mtmd API inside the llama.framework that
 *    the already-pinned LLM.swift 3.0.3 xcframework
 *    (llama.cpp b10068) carries.
 *  - The routing decision's factors (kill switch + vision
 *    brain active + pair present) and the honest paths'
 *    survival, byte-identical, on both the ordinary and
 *    the incognito dispatch.
 *  - The Settings kill switch: exists, defaults ON, and
 *    its caption carries the never-leaves-the-phone fact.
 *  - The library's not-offered gate for a pair that
 *    doesn't fit this phone.
 *
 * v0.60.0 — the field failure and its fix. Glenn's
 * report: on-device vision "is not working yet," no
 * error, no crash. The trace: VisionRouting read ONLY
 * the per-persona resolution (v0.57.0), which returns a
 * persona's own brain whenever it is on the phone and
 * consults the app-wide pick only when it isn't. No
 * persona ships paired with the vision brain, so the
 * Settings library's "Use this brain" on the Vision
 * card — the door the card's own copy and the Settings
 * toggle caption both describe — could NEVER satisfy
 * the routing condition; every photo turn took the
 * generic can't-see note. And runVisionAnswer's guard
 * re-derived its entry from the same per-persona
 * resolution, so even a routed turn would have failed
 * its own guard under the app-wide door. What is pinned
 * now, in place of the old routing/honest-path pins:
 *  - Routing has TWO doors to "the vision brain is the
 *    active brain": the persona's resolved brain OR the
 *    app-wide resolved pick — behind the kill switch and
 *    the pair-presence gate, in that order — and the
 *    decision is expressed as a reason
 *    (VisionUnavailable) when it refuses.
 *  - A refused chat photo turn is refused BY NAME: the
 *    note under the photo states which door is shut
 *    (off / pair not ready / not the active brain) and
 *    where the key is. The generic line survives only
 *    on the CALL path (CallSession), where one spoken
 *    sentence is the right size. Incognito's own note
 *    survives byte-identical.
 *  - The vision turn guards on the PAIR itself, not on
 *    any persona resolution.
 *  - Every stage leaves a VisionTrail breadcrumb
 *    (attempt / routed / refused-* / engine-start /
 *    engine-answered / failed-*), surfaced in Settings
 *    → About's Vision log (pinned in ios-about-settings)
 *    — the next field test reports itself either way.
 *
 * v0.60.1 — the engine itself, found and fixed. The
 * routing fix held in the field (both doors routed),
 * but every turn still died: attempt → routed →
 * engine-start → failed-engine, 6.6 s and 4.6 s in, in
 * both configurations. The note under the photo quoted
 * the shim's own reason — "answering failed partway" —
 * which exists at exactly the generation sites in
 * GUSVisionShim.mm: the look (load, projector, tokenize,
 * eval) had fully succeeded, and the turn died in the
 * hand-rolled decode loop. The defect: llama_batch_init
 * ALLOCATES the batch's arrays and leaves n_tokens at
 * ZERO — the count is the caller's to state (every
 * llama.cpp consumer sets or increments it) — and the
 * loop filled slot 0 without ever stating it, so
 * llama_decode was handed an empty batch and refused
 * it, on the first generated token, every time. What
 * is pinned now:
 *  - The generation batch states its count
 *    (batch.n_tokens = 1) before llama_decode.
 *  - A decode/eval refusal carries its llama.cpp
 *    return code in the error, and the sampler's own
 *    failure has its own words — the two sites that
 *    shared one generic sentence are distinguishable.
 *  - The trail keeps the REASON, not just the stage:
 *    VisionError.trailLine (stage + the engine's words,
 *    flattened, capped) is what runVisionAnswer notes.
 *    The v0.60.0 pin on the bare trailStage call was
 *    updated in place for exactly this.
 *
 * v0.60.2 — the answer degenerates. The v0.60.1 fix
 * held mechanically (the field log shows two turns
 * reaching engine-answered), but the reply to a photo
 * was one token — "NEW" — repeated to the answer cap,
 * no EOS. The generation loop was audited line by line
 * against llama.cpp's own mtmd-cli at the pinned
 * b10068 (and its mtmd-helper): the decode batch's
 * logits flag, token count, positions (the helper's
 * M-RoPE-aware nPast, continued scalar — the same
 * continuation common_batch_add performs), the EOG
 * check, and the chunk eval path all MATCH the
 * example; the verbatim shim code, run against the
 * pinned pair, answers cleanly and stops at EOS. The
 * one divergence left was the sampler: the example
 * samples through common's chain (penalties, top-k,
 * top-p, min-p, temperature, dist); the shim sampled
 * with a bare greedy sampler — no repetition penalty,
 * no escape from an argmax attractor. What is pinned
 * now:
 *  - The sampler is a chain, composed in the example's
 *    order, at the app's own engine defaults
 *    (penalties 64/1.2, top-k 40, top-p 0.95, min-p
 *    0.05, temp 0.7, dist last) — and the greedy
 *    sampler is GONE from the shim. The v0.48 "engine
 *    isolation" pin on llama_sampler_init_greedy and
 *    the v0.60.1 loop pin's slice marker were updated
 *    in place for exactly this.
 *  - The mechanics the audit cleared stay pinned: the
 *    sample reads the last logits, the EOG check
 *    stands between sampling and detokenizing, and
 *    the one-token decode batch keeps its v0.60.1
 *    facts.
 *
 * v0.60.3 — the answer is token soup. The v0.60.2
 * sampler held mechanically (engine-answered), but the
 * reply was random fragments — mixed English, Chinese
 * characters, code-like tokens — different every token:
 * sampling from near-noise logits, not a sampler defect
 * (the new chain's stochasticity is exactly what makes
 * garbage state VISIBLE as varying soup where greedy
 * showed one repeated token). The lab contrast is the
 * evidence: the verbatim shim code (harness2) and the
 * hash-verified pair answer cleanly on CPU, where no
 * GPU backend exists at all. On the phone the language
 * model was already CPU (zero GPU layers since baby
 * step 1) but the projector was never pinned — mtmd's
 * default is use_gpu = true, so the clip encoder ran on
 * Metal, the one execution-environment difference left.
 * What is pinned now:
 *  - Both device choices are NAMED constants, one per
 *    half, so the follow-up refinement can flip exactly
 *    one: kVisionModelGpuLayers (0) feeds the model
 *    load, kVisionProjectorUseGpu (false) feeds the
 *    mtmd params — the projector's pin REPLACES the
 *    mtmd default rather than inheriting it.
 *  - The call-site audit (suspect 3) found no fix to
 *    make: the app passes the person's own words or the
 *    same default ask the harness uses (no persona or
 *    system text reaches the shim), and the context
 *    params are the shim's own constants on both sides
 *    of the comparison. The image's provenance differs
 *    (the app's downscaledJPEG re-encode vs the lab's
 *    prepared files) — noted, not pinned: the CPU run
 *    on the phone is the test that speaks to it.
 *
 * v0.61.0 — vision works (field-confirmed on v0.60.3);
 * now the shut doors open from the chat. Glenn's pain:
 * a photo refused because the Everyday brain isn't the
 * brain in use meant a trip to Settings to switch, a
 * look, and a trip back to switch back — by hand, both
 * ways. What is pinned now:
 *  - The notActiveBrain refusal becomes a one-tap
 *    OFFER under the photo (the held controls' shape):
 *    a plain question and ONE affirmative action. The
 *    two v0.60.0 note copies that led to dead ends are
 *    reworded for the doors they now open (the
 *    pairNotReady note names the one-time download;
 *    the notActiveBrain note says the Everyday brain
 *    CAN look) — the refusals test's two copy pins
 *    were updated in place for exactly this.
 *  - The tap borrows the Everyday brain through the
 *    APP-WIDE pick (ActiveBrain — the same door the
 *    Settings library's "Use this brain" writes): the
 *    pick is remembered exactly as it stands BEFORE
 *    the switch, the vision turn carries the debt, and
 *    EVERY exit of the turn — answered, engine-failed,
 *    pair vanished mid-send — restores the pick and
 *    leaves the plain-words switch-back note naming
 *    the brain the phone is back on.
 *  - The pairNotReady refusal gains the download
 *    offer: one tap opens the Settings sheet, whose
 *    Brains section carries the Vision card's
 *    Download button — the existing navigation, no
 *    new surface.
 *  - The kill switch still ends at its note — no
 *    offer argues with a deliberate off. Incognito's
 *    own line and flow are untouched (its bargain is
 *    that nothing about it changes shape).
 *  - The trail gains the offer chapter: offered-switch
 *    / offered-download at the offer, switched at the
 *    tap, switched-back at the restore — the refusal
 *    stages themselves still crumb first, in order.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const manifest = JSON.parse(read("apps/ios/Models/manifest.json"));
const swiftManifest = read("apps/ios/Shared/ModelManifest.swift");
const downloader = read("apps/ios/Shared/ModelDownloader.swift");
const visionEngine = read("apps/ios/Shared/VisionEngine.swift");
const shimHeader = read("apps/ios/Shared/GUSVisionShim.h");
const shimImpl = read("apps/ios/Shared/GUSVisionShim.mm");
const playShimHeader = read("apps/ios/Shared/GUSPlayShim.h");
const chatView = read("apps/ios/App/ChatView.swift");
const settingsView = read("apps/ios/App/SettingsView.swift");
const brainViews = read("apps/ios/App/BrainViews.swift");
const pbxproj = read("apps/ios/GUS.xcodeproj/project.pbxproj");

const vision = manifest.downloads.find(
  (d: { id: string }) => d.id === "brain-qwen3-vl-2b-instruct-q4km",
);
const legacyVision = manifest.downloads.find(
  (d: { id: string }) => d.id === "brain-qwen25-vl-3b-instruct-q4km",
);

test("manifest: the vision brain is a pinned pair, not a lone file", () => {
  assert.ok(vision, "the vision entry exists in manifest.json");
  assert.equal(vision.required, true, "the required Everyday brain since v0.93.0 (Qwen3-VL 2B) — it chats and sees");
  assert.ok(legacyVision, "the older Everyday entry still resolves for existing downloads");
  assert.equal(legacyVision.required, false, "the older Everyday is no longer required (v0.93.0)");
  assert.equal(legacyVision.plainName, "Everyday vision — older (3B)");
  assert.equal(
    manifest.downloads.filter((d: { required: boolean }) => d.required).length,
    1,
    "still exactly one required download",
  );
  assert.equal(manifest.downloads[0].id, "brain-qwen3-vl-2b-instruct-q4km",
    "the Everyday brain leads the manifest (Qwen3-VL 2B since v0.93.0)");
  assert.ok(vision.url.startsWith("https://huggingface.co/Qwen/"), "Qwen's own GGUF repo");
  assert.match(vision.sha256, /^[0-9a-f]{64}$/);
  assert.equal(vision.bytes, 1_107_409_952);
  const projector = vision.projector;
  assert.ok(projector, "the entry carries its projector");
  assert.equal(projector.fileName, "mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf");
  assert.ok(projector.url.startsWith("https://huggingface.co/Qwen/"));
  assert.match(projector.sha256, /^[0-9a-f]{64}$/);
  assert.equal(projector.bytes, 445_053_216);
  assert.equal(
    vision.bytes + projector.bytes,
    1_552_463_168,
    "the combined pair size the fit gate judges",
  );
});

test("manifest <-> Swift: the vision pair's pins match the record, both files", () => {
  for (const pin of [
    vision.url,
    vision.sha256,
    vision.fileName,
    vision.projector.url,
    vision.projector.sha256,
    vision.projector.fileName,
  ]) {
    assert.ok(swiftManifest.includes(pin), `ModelManifest.swift embeds: ${pin}`);
  }
  const grouped = (n: number) =>
    n.toString().replace(/\B(?=(\d{3})+(?!\d))/g, "_");
  assert.ok(swiftManifest.includes(grouped(vision.bytes)), "model byte size embedded");
  assert.ok(swiftManifest.includes(grouped(vision.projector.bytes)), "projector byte size embedded");
});

test("pair machinery: presence, removal, and leg resolution are pair-aware", () => {
  assert.ok(swiftManifest.includes("struct ProjectorFile"), "the projector has a type");
  assert.ok(swiftManifest.includes('static let projectorLegSuffix = "#mmproj"'), "the leg id scheme");
  assert.ok(swiftManifest.includes("var totalBytes: Int64"), "combined size is a manifest-level fact");
  assert.ok(
    swiftManifest.includes("bytes + (projector?.bytes ?? 0)"),
    "totalBytes is model + projector",
  );
  // isPresent demands the projector file too; remove takes both.
  const store = swiftManifest.slice(swiftManifest.indexOf("enum ModelStore"));
  assert.ok(store.includes("filePresent(fileName: projector.fileName, bytes: projector.bytes)"),
    "isPresent checks the projector file at its pinned size");
  assert.ok(store.includes("projectorURL(for: entry)"), "remove reaches the projector file");
  // The leg resolves through the one entry door.
  assert.ok(swiftManifest.includes("downloads.first(where: { $0.projectorLegID == id })?.projectorLegEntry()"),
    "entry(id:) resolves a projector leg id");
  assert.ok(swiftManifest.includes("projectorLegEntry()"), "the leg dresses as an entry");
  // The vision brain is in the downloads list, last (order matters: first stays the standard brain).
  const downloadsLine = swiftManifest.slice(
    swiftManifest.indexOf("static let downloads"),
    swiftManifest.indexOf("static func entry"),
  );
  assert.ok(downloadsLine.includes("brainVision"), "brainVision joins the library");
});

test("pair downloads: legs, the combined fit gate, and the self-completing pair", () => {
  assert.ok(downloader.includes("private func startLeg"), "one-file downloads are a leg operation");
  assert.ok(
    downloader.includes("BrainFit.fitsOnThisDevice(fileBytes: entry.totalBytes)"),
    "the fit gate judges model + projector combined",
  );
  assert.ok(downloader.includes("private func legLanded"), "a landed leg can complete the pair");
  assert.ok(
    downloader.includes("startLeg(legEntry)"),
    "the model leg landing starts the projector leg",
  );
  assert.ok(
    downloader.includes("startLeg(leg)"),
    "a resumed pair starts with its missing leg",
  );
  // The pair's shown state is derived, and both files verify.
  const stateOf = downloader.slice(
    downloader.indexOf("func state(of entry: ModelDownloadEntry)"),
    downloader.indexOf("private func isDownloading"),
  );
  assert.ok(stateOf.includes("entry.projectorLegID"), "state(of:) reads the projector leg");
  assert.ok(stateOf.includes("ModelStore.isPresent(entry)"), "state(of:) defers to pair presence");
  const verify = downloader.slice(
    downloader.indexOf("func verify(_ entry: ModelDownloadEntry)"),
    downloader.indexOf("// MARK: - Completion"),
  );
  assert.ok(verify.includes("projector.sha256"), "verify hashes the projector too");
});

test("engine isolation: one protocol, one C door, no traps", () => {
  assert.ok(visionEngine.includes("protocol VisionDescribing"), "chat's only door is the protocol");
  assert.ok(visionEngine.includes("final class LlamaVisionEngine: VisionDescribing"));
  assert.ok(visionEngine.includes('DispatchQueue(label: "gus.vision.serial")'),
    "all vision work serializes on one queue");
  assert.ok(visionEngine.includes("static let timeoutSeconds: UInt64 = 240"), "the watchdog is bounded");
  assert.ok(visionEngine.includes("static let maxLongEdge: CGFloat = 640"), "the downscale cap");
  assert.ok(!visionEngine.includes("fatalError"), "no traps on the vision path");
  assert.ok(!visionEngine.includes("LocalBrain("), "the engine never constructs the text path");
  // The C door: two functions, reached through the existing bridging header.
  assert.ok(shimHeader.includes("char *GUSVisionDescribe("), "the one operation");
  assert.ok(shimHeader.includes("void GUSVisionFree("), "its free");
  assert.ok(playShimHeader.includes('#import "GUSVisionShim.h"'),
    "the bridging header carries the vision door");
  for (const symbol of [
    "mtmd_init_from_file",
    "mtmd_helper_bitmap_init_from_buf",
    "mtmd_tokenize",
    "mtmd_helper_eval_chunks",
    "llama_chat_apply_template",
    "llama_sampler_chain_init",
  ]) {
    assert.ok(shimImpl.includes(symbol), `the shim calls ${symbol}`);
  }
  assert.ok(shimImpl.includes("catch"), "C++ exceptions are contained in the shim");
  assert.ok(shimImpl.includes("@catch"), "ObjC exceptions are contained in the shim");
  assert.ok(!shimImpl.includes("fatalError"), "no traps in the shim");
  // No second llama was vendored: the project gains no new
  // package, and the mtmd surface rides the framework the
  // pinned LLM.swift already embeds.
  assert.ok(!pbxproj.includes("ggml-org"), "no llama.cpp package was added to the project");
  assert.ok(!pbxproj.includes("LlamaVision"), "no wrapper package duplicates the framework");
});

test("routing: two doors to active, behind the switch and the pair (v0.60.0)", () => {
  const routing = visionEngine.slice(
    visionEngine.indexOf("enum VisionRouting"),
    visionEngine.indexOf("enum VisionTrail"),
  );
  assert.ok(routing.includes("VisionSettings.enabled"), "factor 1: the kill switch");
  assert.ok(routing.includes("$0.canSeePhotos && ModelStore.isPresent($0)"),
    "factor 2: a seeing pair is fully on disk (v0.92.10: any projector brain)");
  // The two doors, persona first, then the app-wide pick
  // the Settings library's "Use this brain" writes — the
  // door v0.57.0's per-persona-only reading had welded
  // shut.
  assert.ok(routing.includes("ActiveBrain.resolved(forPersonaID: LocalBrain.activeStarter?.id)"),
    "door 1: the persona's own brain, when it can see");
  assert.ok(routing.includes("ActiveBrain.resolved()"),
    "door 2: the app-wide pick, when it can see");
  // Order: switch, then pair, then the doors — a refusal
  // names the FIRST shut door a person would check.
  assert.ok(
    routing.indexOf("guard VisionSettings.enabled") <
      routing.indexOf("if activeVisionEntry() != nil"),
    "the switch is judged before the pair");
  assert.ok(
    routing.indexOf("if activeVisionEntry() != nil") <
      routing.indexOf("anyPairPresent"),
    "the pair is judged before the picks");
  // The decision is a reason, and useVisionEngine is
  // exactly its absence.
  assert.ok(routing.includes("static func unavailableReason() -> VisionUnavailable?"),
    "routing speaks in reasons");
  assert.ok(routing.includes("unavailableReason() == nil"),
    "useVisionEngine is the reason's absence, nothing else");
});

test("refusals: named, not generic — and incognito's line survives (v0.60.0)", () => {
  // The three reasons, each with its plain-words note
  // and its trail stage, live on VisionUnavailable.
  const reasons = visionEngine.slice(
    visionEngine.indexOf("enum VisionUnavailable"),
    visionEngine.indexOf("enum VisionRouting"),
  );
  assert.ok(reasons.includes("on-device vision is turned off in Settings"),
    "the off refusal names the switch");
  // v0.61.0: the pair refusal's note names the one-time
  // download it now offers (was: "the Everyday brain isn't
  // ready on this iPhone" — a dead end; updated in place).
  assert.ok(reasons.includes("needs a one-time download before it can look"),
    "the pair refusal names the one-time download");
  // v0.61.0: the inactive refusal's note is the offer's
  // lead-in (was: "the Everyday brain isn't the active
  // brain" — a dead end; updated in place).
  assert.ok(reasons.includes("A vision brain on this iPhone can look at this photo"),
    "the inactive refusal says the Everyday brain can look");
  for (const stage of ["refused-off", "refused-pair", "refused-inactive"]) {
    assert.ok(reasons.includes(`return "${stage}"`), `the refusal leaves its stage: ${stage}`);
  }
  // The ordinary dispatch asks for the reason BEFORE the
  // note is set, and stamps the reason's own words.
  const dispatch = chatView.slice(
    chatView.indexOf("private func dispatch(exchangeID: UUID, text: String, photo: Data?)"),
    chatView.indexOf("private func setPhotoNote"),
  );
  assert.ok(dispatch.includes("VisionRouting.unavailableReason()"), "dispatch asks the reason");
  assert.ok(dispatch.includes("setPhotoNote(exchangeID: exchangeID, note: reason.note)"),
    "the note under the photo is the reason's own words");
  assert.ok(
    dispatch.indexOf("VisionRouting.unavailableReason()") <
      dispatch.indexOf("note: reason.note"),
    "the reason is asked before the note is set",
  );
  // The generic line is GONE from chat (the call path
  // keeps it — ios-voice-first pins that side).
  assert.ok(!chatView.includes(
    "This brain can't look at photos yet — switch to Core to ask about pictures."),
    "chat no longer refuses by formula");
  // Incognito's own line survives word for word, and
  // incognito consults the same reasoned decision.
  assert.ok(chatView.includes(
    "Incognito stays on this iPhone, and this brain can't look at photos — the photo wasn't sent anywhere."));
  const incognito = chatView.slice(
    chatView.indexOf("private func dispatchIncognito"),
    chatView.indexOf("// MARK: Debate (v0.31.0)"),
  );
  assert.ok(incognito.includes("VisionRouting.unavailableReason()"),
    "incognito consults the same routing");
  // The vision turn itself: chained like a text answer,
  // reached only through the protocol, with a default ask.
  assert.ok(chatView.includes("private func dispatchVision"), "the vision dispatch exists");
  assert.ok(chatView.includes("let engine: VisionDescribing = LlamaVisionEngine()"),
    "chat holds the engine by the protocol, never the type's innards");
  assert.ok(chatView.includes("Describe what you see in this photo, briefly."),
    "the default observation prompt");
  // The composer's attached-photo note tells the truth in the vision case.
  assert.ok(chatView.includes(
    "Photo attached — the vision brain will look at it right here on this iPhone."));
  // v0.62.0: the can't-see caption names the actual shut
  // door and points at the one-tap offers — the old
  // "photos need Core mode" words are gone, because an
  // on-device photo is never refused for lack of a Mac.
  assert.ok(!chatView.includes("photos need Core mode"),
    "the stale Core-mode caption is gone");
  assert.ok(chatView.includes("private var photoCaptionOnDevice: String"),
    "the on-device caption is reasoned, not a formula");
  const captionAt = chatView.indexOf("private var photoCaptionOnDevice");
  const caption = chatView.slice(
    captionAt,
    chatView.indexOf("private var composer: some View", captionAt),
  );
  assert.ok(caption.includes("VisionRouting.unavailableReason()"),
    "the caption asks the same reason dispatch will refuse by");
  assert.ok(caption.includes(
    "Photo attached — this brain can't see pictures, but the Everyday vision brain can: send it, then tap Look with Everyday vision."),
    "the inactive-brain caption points at the switch offer");
  assert.ok(caption.includes(
    "Photo attached — this brain can't see pictures; the Everyday vision brain needs a one-time download before it can look."),
    "the pair-missing caption points at the download");
  assert.ok(caption.includes(
    "Photo attached — on-device vision is turned off in Settings, so no brain on this iPhone will look at it."),
    "the kill-switch caption says the switch is the door");
});

test("the vision turn guards on the pair itself, not a persona (v0.60.0)", () => {
  const turn = chatView.slice(
    chatView.indexOf("private func runVisionAnswer"),
    chatView.indexOf("/// Shield on the way out"),
  );
  assert.ok(turn.includes("VisionRouting.activeVisionEntry() ?? GUSModelManifest.brainVision"),
    "the turn's subject is the seeing entry in use (v0.92.10)");
  assert.ok(turn.includes("ModelStore.isPresent(entry)"),
    "the guard is the pair's own presence");
  assert.ok(!turn.includes("resolved(forPersonaID"),
    "no persona resolution stands between routing and the engine anymore");
  assert.ok(turn.includes("VisionUnavailable.pairNotReady.note"),
    "a pair that vanished mid-send is refused by name too");
});

test("vision trail: every stage leaves a breadcrumb (v0.60.0)", () => {
  // The trail itself: DownloadTrail's shape, vision's file.
  assert.ok(visionEngine.includes("enum VisionTrail"), "the trail exists");
  const trail = visionEngine.slice(visionEngine.indexOf("enum VisionTrail"));
  assert.ok(trail.includes('appendingPathComponent("vision-trail.txt")'),
    "its own file, beside the brains");
  assert.ok(trail.includes("16 * 1024"), "the same ~16 KB cap as the download trail");
  assert.ok(trail.includes("GUSModelManifest.brainVision.id"),
    "lines carry the vision brain's id, like download lines carry theirs");
  assert.ok(trail.includes("static func recentLines(limit: Int) -> [String]"),
    "a reader beside the writer, for the About Vision log");
  assert.ok(trail.includes("lines.suffix(limit)"), "the reader returns the tail");
  // The stages at their call sites: dispatch crumbs in
  // both dispatches, engine crumbs around the one call.
  assert.ok(chatView.includes('VisionTrail.note("attempt")'), "an attempt is crumbed");
  assert.ok(chatView.includes('VisionTrail.note("routed")'), "a routing is crumbed");
  assert.ok(chatView.includes("VisionTrail.note(reason.trailStage)"),
    "a refusal crumbs the reason's stage");
  assert.ok(chatView.includes('VisionTrail.note("engine-start", entryID: entry.id)'),
    "the engine call is crumbed before it runs");
  assert.ok(chatView.includes('VisionTrail.note("engine-answered", entryID: entry.id)'),
    "an answer is crumbed");
  assert.ok(chatView.includes('VisionTrail.note("failed-pair")'),
    "a mid-send pair loss is crumbed");
  assert.ok(chatView.includes("VisionTrail.note(error.trailLine)"),
    "an engine failure crumbs its whole line — stage plus reason (v0.60.1)");
  // The failure stages themselves, on VisionError.
  assert.ok(visionEngine.includes('return "failed-timeout"'), "the watchdog's stage");
  assert.ok(visionEngine.includes('return "failed-engine"'), "the engine's stage");
});

test("kill switch: exists in Settings, defaults on, caption carries the privacy fact", () => {
  assert.ok(visionEngine.includes('static let defaultsKey = "gus.vision.onDevice"'));
  assert.ok(visionEngine.includes("as? Bool ?? true"), "absent key means ON");
  assert.ok(settingsView.includes('Toggle("On-device vision", isOn: $onDeviceVision)'),
    "the Settings toggle");
  assert.ok(settingsView.includes("VisionSettings.enabled = newValue"), "the toggle writes the setting");
  assert.ok(settingsView.includes("never leaves it"),
    "the caption states the photo never leaves the phone");
});

test("library gate: a pair that doesn't fit this phone is not offered", () => {
  assert.ok(
    brainViews.includes("BrainFit.fitsOnThisDevice(fileBytes: entry.totalBytes)"),
    "the row judges the pair by its combined size",
  );
  assert.ok(brainViews.includes("isn't offered here"), "the plain not-offered line");
});

test("entry init: explicit, with the projector default on the parameter (v0.48.1)", () => {
  // The v0.48.0 archive died on exactly one error —
  // "extra argument 'projector' in call" at the vision
  // entry: the entry relied on the synthesized memberwise
  // initializer for its defaulted projector property, and
  // the toolchain refused the argument through it. The
  // entry must never rely on the memberwise door again:
  // an explicit initializer, the default on its last
  // parameter, and no default left on the property.
  const entry = swiftManifest.slice(
    swiftManifest.indexOf("struct ModelDownloadEntry"),
    swiftManifest.indexOf("enum GUSModelManifest"),
  );
  assert.ok(entry.includes("init(id: String"), "the entry declares its own initializer");
  assert.ok(
    entry.includes("projector: ProjectorFile? = nil"),
    "the projector default lives on the init parameter",
  );
  assert.ok(
    !entry.includes("let projector: ProjectorFile? = nil"),
    "the stored property carries no default of its own",
  );
});

test("generation loop: the batch states its token count (v0.60.1)", () => {
  // llama_batch_init allocates the arrays and leaves
  // n_tokens at ZERO — the count is the caller's to
  // state. Through v0.60.0 the loop filled slot 0 and
  // never stated it, so llama_decode refused the empty
  // batch and EVERY photo turn died on its first
  // generated token, after the look had succeeded.
  const loop = shimImpl.slice(shimImpl.indexOf("llama_sampler_chain_init"));
  assert.ok(loop.includes("batch.n_tokens = 1"),
    "the one-token decode batch says it holds one token");
  assert.ok(
    loop.indexOf("batch.n_tokens = 1") < loop.indexOf("llama_decode(context.get(), batch)"),
    "the count is stated before the decode that reads it",
  );
  // The hand-off order around it is unchanged: sample,
  // then decode the sampled token to advance the KV.
  assert.ok(loop.includes("llama_sampler_sample(sampler.get(), context.get(), -1)"),
    "sampling still reads the last logits");
});

test("error capture: refusals carry their code, the trail keeps the reason (v0.60.1)", () => {
  // The shim's refusal sites name their llama.cpp code,
  // so the reason the engine hands back distinguishes
  // WHICH check refused — and the sampler's failure no
  // longer shares the decode failure's sentence.
  assert.ok(shimImpl.includes("setErrorCode(errorBuffer, errorBufferLength,"),
    "a formatted, code-carrying error setter exists and is used");
  assert.ok(shimImpl.includes('"answering failed partway", rc'),
    "the decode refusal carries its return code");
  assert.ok(shimImpl.includes('"looking at the photo failed partway", evalRc'),
    "the eval refusal carries its return code");
  assert.ok(shimImpl.includes('"answering couldn\'t start"'),
    "the sampler's failure has its own words");
  // Swift side: the trail line is stage + reason,
  // flattened and capped, and the vision turn notes the
  // whole line. The chat note already quoted the reason
  // (honestLine, pinned by the honest paths above).
  const visionError = visionEngine.slice(
    visionEngine.indexOf("enum VisionError"),
    visionEngine.indexOf("enum VisionSettings"),
  );
  assert.ok(visionError.includes("var trailLine: String"),
    "VisionError composes the full trail line");
  assert.ok(visionError.includes('return "failed-engine"'),
    "the engine stage still names itself");
  assert.ok(visionError.includes("prefix(120)"), "the reason is capped in the line");
  assert.ok(visionError.includes('replacingOccurrences(of: "\\n", with: " ")'),
    "the reason is flattened to one line");
  const turn = chatView.slice(
    chatView.indexOf("private func runVisionAnswer"),
    chatView.indexOf("/// Shield on the way out"),
  );
  assert.ok(turn.includes("VisionTrail.note(error.trailLine)"),
    "the turn notes the line with the reason in it");
  assert.ok(turn.includes("reply = error.honestLine"),
    "the note under the photo still quotes the reason");
});

test("sampling: the example's chain, not a bare greedy sampler (v0.60.2)", () => {
  // The field failure: engine-answered, but the answer
  // was one token repeated to the cap. The audit against
  // mtmd-cli at b10068 cleared the batch, position, EOS,
  // and eval mechanics (pinned above and below); the
  // sampler was the divergence — the example samples
  // through common's chain, the shim sampled greedy.
  assert.ok(!shimImpl.includes("llama_sampler_init_greedy"),
    "the bare greedy sampler is gone — it had no repetition penalty and no exit");
  const chain = shimImpl.slice(
    shimImpl.indexOf("llama_sampler_chain_init"),
    shimImpl.indexOf("std::string answer;"),
  );
  // Composition, in the example's order: penalties
  // first, dist last — at the app's own engine
  // defaults (the text brain's: temp 0.7, top-p 0.95,
  // repeat penalty 1.2) and common's (top-k 40,
  // min-p 0.05, penalty window 64).
  const stages = [
    "llama_sampler_init_penalties(64, 1.2f, 0.0f, 0.0f)",
    "llama_sampler_init_top_k(40)",
    "llama_sampler_init_top_p(0.95f, 1)",
    "llama_sampler_init_min_p(0.05f, 1)",
    "llama_sampler_init_temp(0.7f)",
    "llama_sampler_init_dist(LLAMA_DEFAULT_SEED)",
  ];
  for (const stage of stages) {
    assert.ok(chain.includes(`llama_sampler_chain_add(sampler.get(), ${stage})`),
      `the chain adds: ${stage}`);
  }
  for (let i = 1; i < stages.length; i++) {
    assert.ok(
      chain.indexOf(stages[i - 1]) < chain.indexOf(stages[i]),
      `chain order holds: ${stages[i - 1]} before ${stages[i]}`,
    );
  }
  // The mechanics the audit cleared, still in place:
  // the sample reads the last position's logits (the
  // helper flagged exactly that position), and the EOG
  // check stands between sampling and detokenizing —
  // the stop the greedy loop never reached.
  const loop = shimImpl.slice(shimImpl.indexOf("std::string answer;"));
  assert.ok(loop.includes("llama_sampler_sample(sampler.get(), context.get(), -1)"),
    "sampling still reads the last logits");
  assert.ok(loop.includes("llama_vocab_is_eog(vocab, token)"),
    "the EOS check still guards the loop");
  assert.ok(
    loop.indexOf("llama_sampler_sample") < loop.indexOf("llama_vocab_is_eog"),
    "the check follows the sample it judges",
  );
  // Position continuity, as the example performs it:
  // the sampled token is decoded at the helper's
  // nPast, and only then does the count advance.
  assert.ok(loop.includes("batch.pos[0] = nPast"),
    "the token decodes at the position the prompt left");
  assert.ok(loop.includes("batch.logits[0] = 1"),
    "the decode batch flags its one position for logits");
  assert.ok(
    loop.indexOf("llama_decode(context.get(), batch)") < loop.indexOf("nPast++"),
    "the position advances after the decode, never before",
  );
});

test("device pins: vision computes on CPU, both halves named (v0.60.3)", () => {
  // The field failure: engine-answered token soup —
  // sampling from near-noise logits. The verbatim shim
  // and the pinned pair answer cleanly on CPU in the
  // lab, where no GPU backend exists; on the phone the
  // projector silently took mtmd's use_gpu = true
  // default and ran on Metal. Both halves are pinned
  // to CPU now, each behind its own named constant so
  // the follow-up can flip exactly one.
  assert.ok(shimImpl.includes("constexpr int32_t kVisionModelGpuLayers = 0;"),
    "the model half's pin is a named constant at zero GPU layers");
  assert.ok(shimImpl.includes("constexpr bool kVisionProjectorUseGpu = false;"),
    "the projector half's pin is a named constant, GPU off");
  assert.ok(shimImpl.includes("modelParams.n_gpu_layers = kVisionModelGpuLayers;"),
    "the model load reads its pin, not a literal or a default");
  assert.ok(shimImpl.includes("visionParams.use_gpu = kVisionProjectorUseGpu;"),
    "the mtmd params read their pin, replacing the use_gpu = true default");
  // The pins are stated before the loads that consume
  // them — a constant declared after its use is a
  // comment, not a pin.
  assert.ok(
    shimImpl.indexOf("kVisionModelGpuLayers = 0") < shimImpl.indexOf("llama_model_load_from_file"),
    "the model pin is declared before the model load",
  );
  assert.ok(
    shimImpl.indexOf("kVisionProjectorUseGpu = false") < shimImpl.indexOf("mtmd_init_from_file"),
    "the projector pin is declared before the projector load",
  );
  // And the loads still happen exactly once each — the
  // pin changed WHERE they run, not whether they run.
  assert.equal(shimImpl.split("llama_model_load_from_file").length - 1, 1,
    "one model load");
  assert.equal(shimImpl.split("mtmd_init_from_file").length - 1, 1,
    "one projector load");
});

test("shim imports: Foundation for the @catch door (v0.48.2)", () => {
  // The v0.48.1 archive got past the entry fix and reached
  // the shim's first compile, which died on one error —
  // "unknown type name 'NSException'": the exported door
  // wraps its call in @try/@catch (NSException *), but
  // nothing in the shim's import chain (its own pure-C
  // header, the llama headers, the C/C++ stdlib) provides
  // Foundation. The import must live in the implementation
  // and never go missing; the header stays pure C.
  assert.ok(
    shimImpl.includes("#import <Foundation/Foundation.h>"),
    "the shim imports Foundation for NSException",
  );
  assert.ok(
    shimImpl.includes("@catch (NSException *exception)"),
    "the @catch that needs Foundation is still the door's guard",
  );
  assert.ok(
    !shimHeader.includes("Foundation"),
    "the header keeps its pure-C surface — no Foundation import",
  );
});

test("switch offer: the inactive refusal becomes a one-tap offer (v0.61.0)", () => {
  // The dispatch: the reason still crumbs and the note
  // still lands FIRST (the v0.60.0 shape stands), then
  // the two actionable reasons stand their offers — and
  // the kill switch stands none.
  const dispatch = chatView.slice(
    chatView.indexOf("private func dispatch(exchangeID: UUID, text: String, photo: Data?)"),
    chatView.indexOf("private func setPhotoNote"),
  );
  assert.ok(dispatch.includes("case .notActiveBrain:"), "the inactive case is handled");
  assert.ok(dispatch.includes('VisionTrail.note("offered-switch")'),
    "the switch offer crumbs its stage");
  assert.ok(dispatch.includes("offerVisionSwitch(exchangeID: exchangeID)"),
    "the switch offer stands under the photo");
  assert.ok(dispatch.includes("case .pairNotReady:"), "the pair case is handled");
  assert.ok(dispatch.includes('VisionTrail.note("offered-download")'),
    "the download offer crumbs its stage");
  assert.ok(dispatch.includes("offerVisionDownload(exchangeID: exchangeID)"),
    "the download offer stands under the photo");
  assert.ok(dispatch.includes("case .switchedOff:"), "the off case is handled");
  assert.ok(
    dispatch.indexOf("case .switchedOff:") < dispatch.indexOf("return", dispatch.indexOf("case .switchedOff:")) &&
      !dispatch.slice(dispatch.indexOf("case .switchedOff:")).includes("offerVision"),
    "the kill switch makes NO offer — a deliberate off is the end of it");
  // Order: the refusal crumbs before its offer, so the
  // trail reads refused-* then offered-*, never reversed.
  assert.ok(
    dispatch.indexOf("VisionTrail.note(reason.trailStage)") <
      dispatch.indexOf('VisionTrail.note("offered-switch")'),
    "the refusal crumbs before the offer");
  // The offers are flags on the message, view-side like
  // held, and the row renders controls for each.
  assert.ok(chatView.includes("var visionSwitchOffer = false"), "the switch offer flag");
  assert.ok(chatView.includes("var visionDownloadOffer = false"), "the download offer flag");
  assert.ok(chatView.includes("if message.visionSwitchOffer {"), "the row renders the switch offer");
  assert.ok(chatView.includes("visionSwitchControls(message)"), "with its controls");
  assert.ok(chatView.includes("if message.visionDownloadOffer {"), "the row renders the download offer");
  assert.ok(chatView.includes("visionDownloadControls(message)"), "with its controls");
  // The switch controls: the plain question and ONE
  // affirmative action — no second button to weigh.
  const controls = chatView.slice(
    chatView.indexOf("private func visionSwitchControls"),
    chatView.indexOf("private func visionDownloadControls"),
  );
  assert.ok(controls.includes("Look at this photo with the Everyday vision brain?"),
    "the offer asks its question in plain words");
  assert.ok(controls.includes("then switches back on its own"),
    "the question promises the switch-back up front");
  assert.ok(controls.includes('Button("Look with Everyday vision") { model.acceptVisionSwitch(message) }'),
    "the one tap runs the switch");
  assert.equal(controls.split("Button(").length - 1, 1,
    "exactly ONE action on the switch offer");
  // Every refusal note still ends with the privacy fact.
  const reasons = visionEngine.slice(
    visionEngine.indexOf("enum VisionUnavailable"),
    visionEngine.indexOf("enum VisionRouting"),
  );
  assert.equal(
    reasons.split("The photo never left this iPhone.").length - 1, 3,
    "all three notes end with the never-left fact");
});

test("switch accept: borrows the app-wide pick and hands it back (v0.61.0)", () => {
  const accept = chatView.slice(
    chatView.indexOf("func acceptVisionSwitch"),
    chatView.indexOf("private func finishVisionSwitch"),
  );
  // The pick is remembered BEFORE it moves — the whole
  // feature is the restore, so the order is the pin.
  assert.ok(accept.includes("pickID: ActiveBrain.selectedID"),
    "the standing pick is remembered");
  assert.ok(accept.includes("ActiveBrain.select(ActiveBrain.bestVisionEntry() ?? GUSModelManifest.brainVision)"),
    "the switch goes through the app-wide door — ActiveBrain, the Settings pick");
  assert.ok(
    accept.indexOf("pickID: ActiveBrain.selectedID") <
      accept.indexOf("ActiveBrain.select(ActiveBrain.bestVisionEntry()"),
    "remembered before it moves");
  assert.ok(accept.includes("brainName: ActiveBrain.displayName(ActiveBrain.nextTurnEntry())"),
    "the brain it returns to is named from the standing resolution");
  assert.ok(accept.includes("$0.visionSwitchOffer = false"), "the offer stands down");
  assert.ok(accept.includes("$0.photoNote = nil"),
    "the refusal note clears — the photo is being looked at now");
  assert.ok(accept.includes('VisionTrail.note("switched")'), "the switch crumbs its stage");
  assert.ok(accept.includes("switchBack: back"), "the turn carries the debt");
  // The restore: the pick goes back EXACTLY (the saved
  // id, nil included), the stage crumbs, and the note
  // names the brain — on both wordings.
  const finish = chatView.slice(
    chatView.indexOf("private func finishVisionSwitch"),
    chatView.indexOf("private func dispatchVision"),
  );
  assert.ok(finish.includes("ActiveBrain.selectedID = switchBack.pickID"),
    "the restore writes the remembered pick back, exactly");
  assert.ok(finish.includes('VisionTrail.note("switched-back")'), "the restore crumbs its stage");
  assert.ok(finish.includes("switched back to the \\(switchBack.brainName) brain"),
    "the note names the brain the phone is back on");
  assert.ok(finish.includes("looked at that photo with the Everyday vision brain"),
    "the success wording says the look happened");
  assert.ok(finish.includes("couldn't look at that photo after all"),
    "the failure wording doesn't pretend it did");
  // The debt is threaded through the turn, and BOTH of
  // the turn's exits pay it: the pair guard's early
  // return and the finalize after the answer lands.
  assert.ok(chatView.includes("switchBack: VisionSwitchBack? = nil"),
    "the turn takes the debt as a parameter");
  const turn = chatView.slice(
    chatView.indexOf("private func runVisionAnswer"),
    chatView.indexOf("/// Shield on the way out"),
  );
  assert.equal(turn.split("finishVisionSwitch(exchangeID: exchangeID, switchBack: switchBack").length - 1, 2,
    "the restore runs at both exits — guard failure and finalize");
  assert.ok(
    turn.indexOf("finishVisionSwitch") < turn.indexOf('VisionTrail.note("engine-start", entryID: entry.id)'),
    "the guard's restore stands before the engine ever starts");
  // The ordinary routed path owes nothing: the debt
  // defaults to nil and the finish is a no-op without it.
  assert.ok(finish.includes("guard let switchBack else { return }"),
    "no switch, no restore, no note");
});

test("download offer: the pair refusal opens the brain surface (v0.61.0)", () => {
  const controls = chatView.slice(
    chatView.indexOf("private func visionDownloadControls"),
    chatView.indexOf("private func heldControls"),
  );
  assert.ok(controls.includes("downloads once and stays on this iPhone"),
    "the offer says the download is one-time");
  // The one tap opens the Settings sheet — the existing
  // navigation — whose Brains section carries the Vision
  // card with its Download button.
  assert.ok(controls.includes('Button("Get the Everyday vision brain") { showSettings = true }'),
    "the tap opens Settings");
  assert.equal(controls.split("Button(").length - 1, 1,
    "exactly ONE action on the download offer");
  assert.ok(settingsView.includes("basicsEntriesOnThisDevice"),
    "the Settings Brains section carries the picker cards");
  assert.ok(brainViews.includes('Button("Download") { library.download(entry) }'),
    "a card for a brain not on the phone offers Download — the Vision card is one");
});
