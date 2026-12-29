import Foundation
import WatchConnectivity

/// The phone half of the Watch link (v0.25.0): hands each
/// new WatchSnapshot to WatchConnectivity as the application
/// context — the system's latest-state channel. The Watch
/// gets the newest snapshot when it wakes, and only the
/// newest: contexts replace, they don't queue, which is
/// exactly right for a status glance.
///
/// The bridge holds the last published snapshot so a Watch
/// that activates its session late (first launch, a reboot)
/// still receives the current picture the moment it checks
/// in, without waiting for the next rebuild.
final class WatchBridge: NSObject, WCSessionDelegate {
    static let shared = WatchBridge()

    private var lastSnapshot: WatchSnapshot?
    private var activated = false

    /// Performs a Watch-requested approval resolution
    /// (v0.27.0), installed by the snapshot builder — the
    /// component that owns the session state and the core
    /// client. The bridge itself resolves nothing: it carries
    /// the wrist's request to the resolver and the resolver's
    /// answer back, verbatim. Nil until the builder starts;
    /// a request that arrives before that is answered
    /// honestly rather than dropped.
    var approvalResolver: (@MainActor (String, Bool) async -> (ok: Bool, detail: String))?

    /// Answers a wrist communicator utterance (v0.92.2),
    /// installed by the snapshot builder beside the
    /// approval resolver. The bridge carries words both
    /// ways and decides nothing: the handler runs the
    /// Shield gate and the persona brain route.
    /// Wrist persona/brain picks (v0.100.32), installed
    /// by the builder; phone confirms via snapshot.
    var personaPickHandler: (@MainActor (String) -> Void)?
    var brainModeHandler: (@MainActor (String) -> Void)?

    var utteranceHandler: (@MainActor (String, String, String) async
        -> (ok: Bool, reply: String, personaName: String, detail: String))?

    /// Answers a recorded wrist utterance (v0.92.6):
    /// the audio file arrives by transfer (Speech does
    /// not exist on watchOS), the handler transcribes
    /// and answers, and the bridge sends the reply
    /// back as a live message — a file transfer has
    /// no reply handler of its own.
    var utteranceAudioHandler: (@MainActor (URL, String, String) async
        -> (ok: Bool, reply: String, personaName: String,
            detail: String, userText: String))?

    private override init() { super.init() }

    func activate() {
        guard WCSession.isSupported(), !activated else { return }
        activated = true
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    /// Publish a snapshot to the paired Watch. A phone with
    /// no Watch paired is a no-op — the snapshot is kept for
    /// a later activation, and nothing here may ever fail
    /// loudly into the phone's own flows.
    func publish(_ snapshot: WatchSnapshot) {
        lastSnapshot = snapshot
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated,
              let data = try? JSONEncoder().encode(snapshot)
        else { return }
        // Throws when no Watch is paired or the Watch app
        // isn't installed — a normal state, not an error
        // worth surfacing.
        try? session.updateApplicationContext([WatchLink.contextKey: data])
    }

    /// Phone voice-call state to the wrist (v0.100.1):
    /// live message, best-effort — captions on the
    /// Watch while the iPhone call runs. No Watch
    /// reachable is a normal state, never an error.
    func publishPhoneCall(active: Bool, caption: String) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated, session.isReachable
        else { return }
        session.sendMessage(
            [WatchLink.phoneCallKey: ["active": active, "caption": caption]],
            replyHandler: nil, errorHandler: nil)
    }

    /// Send one reply-audio sentence to the wrist
    /// (v0.92.3): a file transfer, queued and reliable,
    /// metadata carrying exchange + sequence so the
    /// wrist queues sentences in order. Best-effort —
    /// the wrist falls back to its system voice with a
    /// label if audio never lands.
    func transferReplyAudio(
        fileURL: URL, exchangeID: String, sequence: Int, total: Int
    ) {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        session.transferFile(fileURL, metadata: [
            WatchLink.fileKindKey: WatchLink.audioFileKind,
            WatchLink.exchangeIDKey: exchangeID,
            WatchLink.sequenceKey: sequence,
            WatchLink.totalKey: total,
        ])
    }

    /// Sync the imported-avatar portrait to the wrist
    /// (v0.92.3) when its revision moves: the operator's
    /// own imported file, captured on this phone and
    /// sent device-to-device at runtime — never
    /// bundled. Personal-use license; replace with a
    /// licensed avatar before App Store distribution.
    func syncCustomAvatarPortrait(revision: Int, jpeg: Data, force: Bool = false) {
        let sentKey = "gus.watch.avatarPortraitSentRevision"
        guard force || UserDefaults.standard.integer(forKey: sentKey) != revision,
              WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gus-custom-avatar.jpg")
        guard (try? jpeg.write(to: url, options: .atomic)) != nil else { return }
        session.transferFile(url, metadata: [
            WatchLink.fileKindKey: WatchLink.avatarFileKind,
            WatchLink.revisionKey: revision,
        ])
        UserDefaults.standard.set(revision, forKey: sentKey)
    }

    /// Sync the display-board image to the wrist
    /// (v0.92.12) when its revision moves: the
    /// operator's own photo/logo, picked in Settings,
    /// downscaled on this phone, sent device-to-device
    /// at runtime — never bundled. Nil data at a newer
    /// revision removes it on the wrist.
    func syncBoardImage(revision: Int, jpeg: Data?, force: Bool = false) {
        let sentKey = "gus.watch.boardImageSentRevision"
        guard force || UserDefaults.standard.integer(forKey: sentKey) != revision,
              WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("gus-board-image.jpg")
        guard (try? (jpeg ?? Data()).write(to: url, options: .atomic)) != nil else { return }
        session.transferFile(url, metadata: [
            WatchLink.fileKindKey: WatchLink.boardImageFileKind,
            WatchLink.revisionKey: revision,
        ])
        UserDefaults.standard.set(revision, forKey: sentKey)
    }

    // MARK: WCSessionDelegate

    /// A resolution request from the Watch (v0.27.0). The
    /// Watch sends it as a live message precisely so it gets
    /// a live answer: the reply handler carries the core's
    /// own verdict (ok + its words) back to the wrist, and
    /// if this phone can't be reached the Watch's send fails
    /// on its side and says so — a resolution is never queued
    /// silently for later, because the operator decided NOW,
    /// about the approval as it stands NOW.
    func session(
        _ session: WCSession,
        didReceiveMessage message: [String: Any],
        replyHandler: @escaping ([String: Any]) -> Void
    ) {
        // A communicator utterance (v0.92.2): live message,
        // live answer — the reply handler carries the
        // persona's post-Shield words back to the wrist.
        if let personaID = message[WatchLink.personaPickKey] as? String {
            Task { @MainActor in self.personaPickHandler?(personaID) }
            replyHandler(["ok": true])
            return
        }
        if let mode = message[WatchLink.brainModeKey] as? String {
            Task { @MainActor in self.brainModeHandler?(mode) }
            replyHandler(["ok": true])
            return
        }
        if let payload = message[WatchLink.utteranceKey] as? [String: Any] {
            guard let text = payload["text"] as? String,
                  let personaID = payload["personaID"] as? String
            else {
                replyHandler(["ok": false, "reply": "", "personaName": "Gus",
                              "detail": "That couldn't be read — nothing was sent."])
                return
            }
            guard let utteranceHandler else {
                replyHandler(["ok": false, "reply": "", "personaName": "Gus",
                              "detail": "Open GUS on your iPhone to talk from your wrist."])
                return
            }
            Task { @MainActor in
                let exchangeID = payload[WatchLink.exchangeIDKey] as? String ?? ""
                let result = await utteranceHandler(text, personaID, exchangeID)
                replyHandler([
                    "ok": result.ok, "reply": result.reply,
                    "personaName": result.personaName, "detail": result.detail,
                ])
            }
            return
        }
        guard let payload = message[WatchLink.resolutionKey] as? [String: Any],
              let id = payload["id"] as? String, !id.isEmpty,
              let approve = payload["approve"] as? Bool
        else {
            replyHandler(["ok": false, "detail": "That request couldn't be read — nothing was resolved."])
            return
        }
        guard let approvalResolver else {
            replyHandler(["ok": false, "detail": "Open GUS on your iPhone to resolve approvals."])
            return
        }
        Task { @MainActor in
            let result = await approvalResolver(id, approve)
            replyHandler(["ok": result.ok, "detail": result.detail])
        }
    }

    func session(
        _ session: WCSession,
        activationDidCompleteWith activationState: WCSessionActivationState,
        error: Error?
    ) {
        if activationState == .activated, let lastSnapshot {
            publish(lastSnapshot)
        }
    }

    /// A recorded utterance from the wrist (v0.92.6).
    /// The system deletes the delivered file when this
    /// returns, so copy it first; the reply rides back
    /// as a live message carrying the exchange id.
    func session(
        _ session: WCSession,
        didReceive file: WCSessionFile
    ) {
        let metadata = file.metadata ?? [:]
        guard metadata[WatchLink.fileKindKey] as? String
                == WatchLink.utteranceAudioFileKind,
              let exchangeID = metadata[WatchLink.exchangeIDKey] as? String,
              let personaID = metadata[WatchLink.personaIDKey] as? String
        else { return }
        let copy = FileManager.default.temporaryDirectory
            .appendingPathComponent("gus-wrist-\(exchangeID).m4a")
        guard (try? FileManager.default.copyItem(
            at: file.fileURL, to: copy)) != nil else { return }
        Task { @MainActor in
            let result: (ok: Bool, reply: String, personaName: String,
                         detail: String, userText: String)
            if let utteranceAudioHandler {
                result = await utteranceAudioHandler(copy, personaID, exchangeID)
            } else {
                result = (false, "", "Gus",
                          "Open GUS on your iPhone to talk from your wrist.", "")
            }
            guard WCSession.default.activationState == .activated else { return }
            WCSession.default.sendMessage(
                [WatchLink.replyKey: [
                    WatchLink.exchangeIDKey: exchangeID,
                    "ok": result.ok, "reply": result.reply,
                    "personaName": result.personaName,
                    "detail": result.detail, "userText": result.userText,
                ]],
                replyHandler: nil, errorHandler: nil)
        }
    }

    /// Queued wrist picks (v0.100.32) when the phone
    /// was unreachable at tap time.
    func session(
        _ session: WCSession,
        didReceiveUserInfo userInfo: [String: Any]
    ) {
        if let personaID = userInfo[WatchLink.personaPickKey] as? String {
            Task { @MainActor in self.personaPickHandler?(personaID) }
        }
        if let mode = userInfo[WatchLink.brainModeKey] as? String {
            Task { @MainActor in self.brainModeHandler?(mode) }
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // The pairing changed under us — re-activate so the
        // new Watch starts receiving snapshots.
        WCSession.default.activate()
    }
}
