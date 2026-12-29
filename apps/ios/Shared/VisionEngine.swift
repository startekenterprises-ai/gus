import Foundation
import UIKit

// On-device vision, baby step 1 (v0.48.0).
//
// The isolation contract, in one paragraph: the text path
// (LocalBrain over LLM.swift) never imports this file's
// engine, and this file never imports the text path. Chat
// reaches vision ONLY through the VisionDescribing protocol
// below, and the engine reaches llama.cpp's mtmd C API ONLY
// through the two C functions in GUSVisionShim.h. Delete
// this file, the shim, and the chat routing that consults
// VisionRouting, and on-device vision is gone with the text
// path untouched.
//
// The engine itself is deliberately unambitious, per the
// build's governing rule — stability over speed and
// quality:
//   - one photo, one short prompt, one short answer;
//   - the model + projector LOAD for the call and UNLOAD
//     when it returns (no resident second model — the
//     phone's memory goes back to the text brain);
//   - all work happens on ONE serial background queue, so
//     two vision calls can never overlap, and chat chains
//     vision turns onto the same localChain as text turns,
//     so a vision call and a text generation never run at
//     the same time either;
//   - a watchdog abandons a turn that runs too long with
//     an honest line instead of hanging the conversation
//     (the abandoned C call is internally bounded — token
//     and context caps — and drains on the serial queue,
//     freeing everything as it returns; the next vision
//     turn simply waits behind it);
//   - every failure is a typed VisionError carrying plain
//     words. Nothing on this path force-unwraps or traps.

/// The narrow door chat talks through. Implementations may
/// come and go (this build: the on-device mtmd engine; the
/// track's later steps add home-server and Core backends
/// behind this same shape) — chat's routing decision never
/// learns which one answered.
protocol VisionDescribing {
    /// Look at ONE image and answer the prompt. The image
    /// is processed entirely on this device.
    func describe(image: Data, prompt: String,
                  modelURL: URL, projectorURL: URL) async -> Result<String, VisionError>

    /// The same look with a caller-chosen cap on the
    /// frame's long edge (v0.66.0): on-device Watch's
    /// quality tiers feed smaller or larger frames than
    /// the engine's standard cap. Chat photo turns never
    /// call this — they keep the standard cap through
    /// the spelling above.
    func describe(image: Data, prompt: String,
                  modelURL: URL, projectorURL: URL,
                  maxLongEdge: CGFloat) async -> Result<String, VisionError>
}

extension VisionDescribing {
    /// A conformer that doesn't take a cap answers at
    /// its own standard size — the capped spelling
    /// forwards to the plain one.
    func describe(image: Data, prompt: String,
                  modelURL: URL, projectorURL: URL,
                  maxLongEdge: CGFloat) async -> Result<String, VisionError> {
        await describe(image: image, prompt: prompt,
                       modelURL: modelURL, projectorURL: projectorURL)
    }
}

/// A vision failure, in plain words. The chat shows
/// honestLine as the turn's answer — a failure is a
/// sentence in the conversation, never a silent drop.
enum VisionError: Error {
    /// The watchdog fired: looking took too long, so the
    /// turn was abandoned rather than left hanging.
    case timedOut
    /// The engine (or the photo itself) said no, in its
    /// own plain words.
    case engine(String)

    var honestLine: String {
        switch self {
        case .timedOut:
            return "I tried to look at that photo, but it was taking too long, so I stopped rather than keep you waiting. The photo never left this iPhone."
        case .engine(let reason):
            return "I couldn't look at that photo — \(reason). The photo never left this iPhone."
        }
    }

    /// The VisionTrail stage this failure leaves behind
    /// (v0.60.0): a field report can name how looking
    /// failed without quoting the conversation.
    var trailStage: String {
        switch self {
        case .timedOut: return "failed-timeout"
        case .engine: return "failed-engine"
        }
    }

    /// The full trail line (v0.60.1): the stage AND, for
    /// an engine failure, the engine's own reason after
    /// it. Through v0.60.0 the trail kept only the stage —
    /// so Glenn's field screenshots could say THAT the
    /// engine failed (twice, 6.6 s and 4.6 s in, both
    /// configurations) but never WHY, even though the
    /// shim had handed back a reason and the chat note
    /// quoted it. The log is the thing a screenshot
    /// carries home; it keeps the reason now. Flattened
    /// to one line and capped — a trail line is a
    /// breadcrumb, not a transcript.
    var trailLine: String {
        switch self {
        case .timedOut:
            return trailStage
        case .engine(let reason):
            let flat = reason
                .replacingOccurrences(of: "\r", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
            return "\(trailStage) \(String(flat.prefix(120)))"
        }
    }
}

/// The Settings kill switch (v0.48.0): "On-device vision",
/// default ON. Off means photo turns take the honest
/// can't-see path even with the vision brain active — the
/// feature can be retired from Settings without deleting
/// anything.
enum VisionSettings {
    static let defaultsKey = "gus.vision.onDevice"
    /// Auto-start Vision on voice calls (v0.94.20,
    /// Glenn; one home since v0.100.1 — Settings,
    /// next to Start in a voice call) — when on, Watching
    /// starts itself the moment a call goes live, so
    /// GUS can see right away. Default OFF: the
    /// camera never opens on a call nobody asked it
    /// to watch.
    static let autoStartKey = "gus.vision.autoStartOnCall"

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: defaultsKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    static var autoStartOnCall: Bool {
        get { UserDefaults.standard.bool(forKey: autoStartKey) }
        set { UserDefaults.standard.set(newValue, forKey: autoStartKey) }
    }
}

/// Caretaker lock (v0.100.30, admin control
/// v0.100.30, Glenn 2026-12-29): while Caretaker Mode
/// is on, the admin-chosen control level decides how
/// much the patient can fiddle with. Locked (default):
/// basic Talk controls only. Permissive: vision modes
/// too, still no persona/voice/model/settings. Full
/// control: normal GUS controls, caretaker persona
/// start. Shared keys so the caretaker surface (App)
/// and the call engine (Shared) read one truth.
/// Vision defaults ON so the caretaker can see in Talk;
/// OFF means no camera frames reach the model.
enum CaretakerLock {
    static let enabledKey = "gus.caretaker.enabled"
    static let visionKey = "gus.caretaker.visionEnabled"
    static let controlLevelKey = "gus.caretaker.controlLevel"
    /// "locked" | "permissive" | "full"; default locked.
    static var controlLevel: String {
        get {
            UserDefaults.standard.string(forKey: controlLevelKey) ?? "locked"
        }
        set { UserDefaults.standard.set(newValue, forKey: controlLevelKey) }
    }
    static var isFullControl: Bool { controlLevel == "full" }
    static var isPermissive: Bool { controlLevel == "permissive" }
    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }
    static var visionEnabled: Bool {
        get {
            UserDefaults.standard.object(forKey: visionKey) as? Bool ?? true
        }
        set { UserDefaults.standard.set(newValue, forKey: visionKey) }
    }
}

/// Why a photo turn can't be looked at, when it can't
/// (v0.60.0). Each case carries the two things the turn
/// leaves behind: the VisionTrail stage that names the
/// refusal, and the note under the photo that says it in
/// plain words. A photo turn is never refused silently
/// and never refused generically — the person is told
/// which door is shut and where the key is.
/// v0.61.0: two of the three shut doors now open from
/// the chat itself — the note is the lead-in to a
/// one-tap offer under the photo (the switch offer for
/// notActiveBrain, the download offer for pairNotReady;
/// ChatView's dispatch makes the offers). Only the
/// kill switch still ends the turn at the note: vision
/// was turned off on purpose, and a popup must not
/// argue with that.
enum VisionUnavailable {
    /// The Settings kill switch is off.
    case switchedOff
    /// The vision pair (model or projector) is not fully
    /// on this phone.
    case pairNotReady
    /// The pair is on the phone, but the vision brain is
    /// not the active brain by either door (below).
    case notActiveBrain

    var trailStage: String {
        switch self {
        case .switchedOff: return "refused-off"
        case .pairNotReady: return "refused-pair"
        case .notActiveBrain: return "refused-inactive"
        }
    }

    var note: String {
        switch self {
        case .switchedOff:
            return "I can't look at photos right now — on-device vision is turned off in Settings. The photo never left this iPhone."
        case .pairNotReady:
            return "I can't look at photos right now — a vision brain (Everyday vision or Smarter uncensored vision) needs a one-time download before it can look. The photo never left this iPhone."
        case .notActiveBrain:
            return "A vision brain on this iPhone can look at this photo — it just isn't the brain in use right now. The photo never left this iPhone."
        }
    }
}

/// The routing decision, kept pure so the pin tests can
/// hold it to its factors: a chat photo turn goes to the
/// vision engine EXACTLY when the kill switch is on, the
/// vision pair is fully on disk, and the vision brain is
/// the active brain by EITHER of the app's two doors —
/// this persona's own brain (its assignment or shipped
/// pairing, v0.57.0), or the app-wide pick the Settings
/// library's "Use this brain" writes.
///
/// v0.90.8: the Everyday vision brain is every unpaired
/// persona's shipped default, so the per-persona door
/// is the ordinary one now; the app-wide door still
/// serves personas paired with a text-only brain.
///
/// v0.60.0 — the field failure this fixes: through
/// v0.59.0 the decision read ONLY the per-persona
/// resolution. That resolution returns the persona's own
/// brain whenever it is on the phone and consults the
/// app-wide pick only when it isn't — and no persona
/// ships paired with the vision brain, so on any phone
/// holding a persona's (present) paired brain, the
/// app-wide pick could NEVER make this condition true.
/// The one door that satisfied it — assigning the vision
/// brain to the persona in the Personas tab — is a door
/// nothing pointed to: the Vision card's own copy
/// promises "attach a photo in a chat and it tells you
/// what's in it," and the Settings toggle caption says
/// vision works "when the vision brain is the active
/// brain." Both were written against the app-wide
/// meaning of active (the only one that existed when
/// vision shipped in v0.48.0); v0.57.0 changed the
/// meaning underneath them. The vision engine is an
/// isolated side engine — it loads the pair, looks, and
/// unloads without touching the chat's text brain — so
/// honoring the app-wide pick here costs the persona
/// layer nothing: a persona keeps its text brain, and
/// its photo turns can still see.
enum VisionRouting {
    /// Nil when the turn may look; otherwise the reason
    /// it may not, in the order a person would check
    /// them: the switch, the pair, the pick.
    /// The seeing brain in use (v0.92.10): the persona's
    /// own brain or the app-wide pick, whichever door
    /// resolves to an entry that carries a projector pair
    /// AND has it on disk — Everyday vision, or Smarter
    /// uncensored vision when that is the brain in use.
    /// Photo turns look through THIS entry's pair, so an
    /// uncensored-vision persona sees with its own brain,
    /// never a silent swap to Everyday.
    /// v0.100.13 (Glenn field: frequent vision crashes):
    /// an 8B seeing brain is never the vision default
    /// while a smaller seeing brain is on the phone —
    /// vision loads a SECOND model beside avatar, voice
    /// and camera, and the 8B pair is the memory cliff.
    /// Explicitly assigning it still chats with it; eyes
    /// borrow the smaller brain and say so in the trail.
    static func isOversizedForVision(_ entry: ModelDownloadEntry) -> Bool {
        entry.totalBytes > 3_500_000_000
    }

    static func activeVisionEntry() -> ModelDownloadEntry? {
        let candidates = [
            ActiveBrain.resolved(forPersonaID: LocalBrain.activeStarter?.id),
            ActiveBrain.resolved(),
            ActiveBrain.bestVisionEntry(),
        ].compactMap { $0 }.filter {
            $0.canSeePhotos && ModelStore.isPresent($0)
        }
        if let small = candidates.first(where: { !isOversizedForVision($0) }) {
            return small
        }
        // Only an 8B pair on the phone: it may look, but
        // the engine's memory preflight decides first.
        return candidates.first
    }

    static func unavailableReason() -> VisionUnavailable? {
        guard VisionSettings.enabled else { return .switchedOff }
        if activeVisionEntry() != nil { return nil }
        // A seeing pair on disk but not in use: the switch
        // offer opens that door. No pair at all: download.
        let anyPairPresent = GUSModelManifest.downloads.contains {
            $0.canSeePhotos && ModelStore.isPresent($0)
        }
        return anyPairPresent ? .notActiveBrain : .pairNotReady
    }

    static func useVisionEngine() -> Bool {
        unavailableReason() == nil
    }
}

/// The photo path's breadcrumb trail (v0.60.0): one
/// small line per stage of a photo turn — attempt →
/// routed → engine-start → engine-answered, or the
/// refusal/failure stage where it stopped (refused-off,
/// refused-pair, refused-inactive, failed-pair,
/// failed-timeout, failed-engine) — appended to a capped
/// text file beside the brains, the DownloadTrail.
/// v0.61.0 adds the offer chapter: a refused-pair or
/// refused-inactive turn that leaves a one-tap offer
/// crumbs offered-download / offered-switch, an accepted
/// switch crumbs switched, and the automatic switch-back
/// after the look crumbs switched-back.
/// pattern (ModelDownloader.swift) carried to vision.
/// Vision's field failure through v0.59.0 left no trace
/// at all — the app said one generic line and the trail
/// of WHY existed nowhere — so now the turn's stages are
/// written as they happen, and Settings → About's Vision
/// log shows the tail: the next field test reports
/// itself either way. Lines carry no content — no
/// prompt, no photo, no answer — only the stage. Every
/// write is best-effort and serialized; the trail can
/// never take a photo turn down with it.
enum VisionTrail {
    private static let lock = NSLock()

    /// The entry actually looking (v0.100.13): the
    /// trail used to hardcode the 2B id, so Glenn's
    /// log said 2b while a bigger brain did the work.
    static func note(_ stage: String, entryID: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        let url = ModelStore.directory.appendingPathComponent("vision-trail.txt")
        // Capped: past ~16 KB the trail starts over — the
        // recent past is the part a diagnosis reads.
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber, size.int64Value > 16 * 1024 {
            try? FileManager.default.removeItem(at: url)
        }
        let line = "\(Int(Date().timeIntervalSince1970 * 1000)) \(entryID ?? GUSModelManifest.brainVision.id) \(stage)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// The trail's tail, for Settings → About's Vision
    /// log: the last `limit` lines verbatim, or an empty
    /// array when the file doesn't exist yet — the About
    /// block shows its "no photos yet" line for exactly
    /// that case. Read fresh on every call; the About
    /// section calls it on appear, never caches.
    static func recentLines(limit: Int) -> [String] {
        let url = ModelStore.directory.appendingPathComponent("vision-trail.txt")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        return Array(lines.suffix(limit))
    }
}

/// The on-device engine: LlamaVisionEngine is the only
/// VisionDescribing in this build, and GUSVisionDescribe
/// (GUSVisionShim) is the only door it knocks on.
final class LlamaVisionEngine: VisionDescribing {
    /// The one serial queue every vision call runs on.
    private static let queue = DispatchQueue(label: "gus.vision.serial")

    /// The watchdog. Generous on purpose — a CPU-bound 3B
    /// look at a photo is slow, and a finished answer beats
    /// a timeout line — but bounded: a turn never hangs
    /// the conversation forever.
    static let timeoutSeconds: UInt64 = 240

    /// The engine's input cap: photos are downscaled to
    /// this long edge before the C call (the chat's
    /// transport size is larger; vision wants small —
    /// fewer image tokens, less memory, same gist).
    static let maxLongEdge: CGFloat = 640

    /// One look at a time, refused plainly rather than
    /// queued (v0.100.13): Watch ticks + Analyze Photo +
    /// chat photos used to pile onto the serial queue,
    /// each loading the pair again behind the last.
    private static let busyLock = NSLock()
    private static var busy = false
    private static func claimLook() -> Bool {
        busyLock.lock(); defer { busyLock.unlock() }
        if busy { return false }
        busy = true; return true
    }
    private static func releaseLook() {
        busyLock.lock(); busy = false; busyLock.unlock()
    }

    /// Crash marker (v0.100.13): written before the C
    /// call, cleared after. A marker still standing at
    /// next launch means the last look took the app
    /// down — RootView says so plainly and Vision
    /// auto-start stays off until the person re-enables
    /// it, instead of crash-looping on every call.
    static var crashMarkerURL: URL {
        ModelStore.directory.appendingPathComponent("vision-look-in-progress.txt")
    }
    static func leftoverCrashMarker() -> String? {
        try? String(contentsOf: crashMarkerURL, encoding: .utf8)
    }
    static func clearCrashMarker() {
        try? FileManager.default.removeItem(at: crashMarkerURL)
    }

    func describe(image: Data, prompt: String,
                  modelURL: URL, projectorURL: URL) async -> Result<String, VisionError> {
        await describe(image: image, prompt: prompt,
                       modelURL: modelURL, projectorURL: projectorURL,
                       maxLongEdge: Self.maxLongEdge)
    }

    /// The capped look (v0.66.0): Watch's quality tiers
    /// arrive here with their own frame cap; everything
    /// else about the call — the serial queue, the
    /// watchdog, the one C call — is the standard look's.
    func describe(image: Data, prompt: String,
                  modelURL: URL, projectorURL: URL,
                  maxLongEdge: CGFloat) async -> Result<String, VisionError> {
        guard Self.claimLook() else {
            return .failure(.engine("GUS is already looking at something — one look at a time, so the phone doesn't run out of memory"))
        }
        defer { Self.releaseLook() }
        // Memory preflight (v0.100.13): refuse in plain
        // words instead of being jetsam-killed mid-look.
        // The pair's files + context/KV headroom must fit
        // in what iOS says this app may still allocate.
        let pairBytes = (try? FileManager.default.attributesOfItem(
            atPath: modelURL.path)[.size] as? NSNumber)??.int64Value ?? 0
        let projectorBytes = (try? FileManager.default.attributesOfItem(
            atPath: projectorURL.path)[.size] as? NSNumber)??.int64Value ?? 0
        let needed = UInt64(pairBytes + projectorBytes) + 900_000_000
        let available = os_proc_available_memory()
        if available > 0 && available < needed {
            VisionTrail.note("refused-memory")
            return .failure(.engine("there isn't enough free memory to look safely right now — end the call or close some apps, then try again"))
        }
        try? "look started \(Int(Date().timeIntervalSince1970))"
            .write(to: Self.crashMarkerURL, atomically: true, encoding: .utf8)
        let result = await withCheckedContinuation { continuation in
            let resumeOnce = ResumeOnce(continuation)
            Self.queue.async {
                resumeOnce.resume(Self.perform(
                    image: image, prompt: prompt,
                    modelURL: modelURL, projectorURL: projectorURL,
                    maxLongEdge: maxLongEdge))
            }
            Task.detached {
                try? await Task.sleep(nanoseconds: Self.timeoutSeconds * 1_000_000_000)
                resumeOnce.resume(.failure(.timedOut))
            }
        }
        Self.clearCrashMarker()
        return result
    }

    /// The blocking work, on the serial queue: downscale,
    /// then the one C call, then translate its outcome.
    private static func perform(image: Data, prompt: String,
                                modelURL: URL, projectorURL: URL,
                                maxLongEdge: CGFloat) -> Result<String, VisionError> {
        guard let jpeg = downscaledJPEG(image, maxLongEdge: min(maxLongEdge, 640)) else {
            return .failure(.engine("that photo couldn't be read"))
        }
        var errorBuffer = [CChar](repeating: 0, count: 512)
        let resultPointer: UnsafeMutablePointer<CChar>? = jpeg.withUnsafeBytes { raw in
            guard let baseAddress = raw.baseAddress else { return nil }
            return GUSVisionDescribe(
                modelURL.path,
                projectorURL.path,
                baseAddress.assumingMemoryBound(to: UInt8.self),
                jpeg.count,
                prompt,
                &errorBuffer,
                errorBuffer.count)
        }
        guard let resultPointer else {
            let reason = errorBuffer.prefix(while: { $0 != 0 })
            let message = String(decoding: reason.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            return .failure(.engine(message.isEmpty ? "the vision engine couldn't start" : message))
        }
        let text = String(cString: resultPointer)
        GUSVisionFree(resultPointer)
        return .success(text)
    }

    /// Downscale to the given cap and re-encode as JPEG.
    /// A photo already under the cap still re-encodes, so
    /// the C side always receives the one format the
    /// pipeline is exercised against. Nil when the bytes
    /// aren't an image this phone can decode.
    private static func downscaledJPEG(_ data: Data, maxLongEdge: CGFloat) -> Data? {
        guard let image = UIImage(data: data) else { return nil }
        let longEdge = max(image.size.width, image.size.height)
        guard longEdge > maxLongEdge else {
            return image.jpegData(compressionQuality: 0.8)
        }
        let scale = maxLongEdge / longEdge
        let size = CGSize(width: image.size.width * scale,
                          height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let resized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }

    /// First resume wins; the loser (a late engine result
    /// after the watchdog, or the watchdog after a result)
    /// is dropped on the floor. This is what makes the
    /// timeout honest: the continuation — the chat's turn —
    /// completes exactly once, on whichever came first.
    private final class ResumeOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<Result<String, VisionError>, Never>?

        init(_ continuation: CheckedContinuation<Result<String, VisionError>, Never>) {
            self.continuation = continuation
        }

        func resume(_ result: Result<String, VisionError>) {
            lock.lock()
            let pending = continuation
            continuation = nil
            lock.unlock()
            pending?.resume(returning: result)
        }
    }
}
