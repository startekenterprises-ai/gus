import AVFoundation
import Foundation
import WatchConnectivity
import WatchKit

/// The wrist communicator's state (v0.92.2): who is
/// picked, what was said, what came back, and where the
/// conversation stands — Listening, Thinking, Speaking.
///
/// The Watch holds no brain: an utterance goes to the
/// iPhone as a live WatchConnectivity message, the phone
/// runs it through the Shield gate and the persona's
/// brain route exactly as a typed chat message, and the
/// reply comes back to be shown and spoken here. If the
/// phone can't be reached the send fails in plain words —
/// there is no queue and no cloud path to fall back to,
/// by design.
///
/// Kept state (recent turns, the display board, the shelf
/// pick) persists in the app group the Watch app shares
/// with its complications, so it survives relaunch and
/// never leaves the wrist.
@MainActor
final class WatchCommunicatorModel: NSObject, ObservableObject {
    enum Phase: Equatable {
        case idle
        case listening
        case thinking
        case speaking

        /// The state in plain words, under the avatar.
        var label: String {
            switch self {
            case .idle: return "Tap the mic and talk"
            case .listening: return "Listening…"
            case .thinking: return "Thinking…"
            case .speaking: return "Speaking…"
            }
        }
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var turns: [WatchTurn] = []
    @Published private(set) var board: WatchDisplayBoard = .empty
    @Published var selectedPersonaID: String {
        didSet {
            groupDefaults?.set(selectedPersonaID, forKey: WatchLink.personaPickDefaultsKey)
        }
    }
    /// Plain words when the last exchange could not happen.
    @Published private(set) var errorLine: String?
    /// Call mode: dictation → reply → spoken, looping
    /// until End. An honest loop, not a streaming call —
    /// the phase label always says which leg it is on.
    @Published private(set) var callActive = false
    /// Raised when a call leg finishes speaking and the
    /// next dictation should open; the view observes and
    /// clears it. The model never presents UI itself.
    @Published var needsDictation = false

    private let synthesizer = AVSpeechSynthesizer()
    private var groupDefaults: UserDefaults? {
        UserDefaults(suiteName: WatchLink.appGroup)
    }

    override init() {
        selectedPersonaID = UserDefaults(suiteName: WatchLink.appGroup)?
            .string(forKey: WatchLink.personaPickDefaultsKey) ?? "gus"
        super.init()
        synthesizer.delegate = self
        if let data = groupDefaults?.data(forKey: WatchLink.turnsDefaultsKey),
           let saved = try? JSONDecoder().decode([WatchTurn].self, from: data) {
            turns = saved
        }
        if let data = groupDefaults?.data(forKey: WatchLink.displayBoardDefaultsKey),
           let saved = try? JSONDecoder().decode(WatchDisplayBoard.self, from: data) {
            board = saved
        }
    }

    // MARK: - Shelf

    /// The shelf to show: the phone's published personas,
    /// or Gus alone before the first snapshot.
    func shelf(from snapshot: WatchSnapshot?) -> [WatchPersona] {
        guard let snapshot, !snapshot.personas.isEmpty else {
            return WatchPersona.fallbackShelf
        }
        return snapshot.personas
    }

    /// The picked persona on a shelf — the saved pick when
    /// the shelf still carries it, else the phone's active
    /// persona, else the shelf's first seat. Never nobody.
    func selectedPersona(in shelf: [WatchPersona], snapshot: WatchSnapshot?) -> WatchPersona {
        if let picked = shelf.first(where: { $0.id == selectedPersonaID }) {
            return picked
        }
        if let active = snapshot?.activePersonaID,
           let persona = shelf.first(where: { $0.id == active }) {
            return persona
        }
        return shelf.first ?? WatchPersona.fallbackShelf[0]
    }

    /// Move the pick along the shelf (crown or swipe),
    /// wrapping at both ends.
    func stepPersona(by delta: Int, in shelf: [WatchPersona], snapshot: WatchSnapshot?) {
        guard shelf.count > 1 else { return }
        let current = selectedPersona(in: shelf, snapshot: snapshot)
        guard let index = shelf.firstIndex(where: { $0.id == current.id }) else { return }
        let next = (index + delta + shelf.count) % shelf.count
        selectedPersonaID = shelf[next].id
        WKInterfaceDevice.current().play(.click)
    }

    // MARK: - Talking

    func setListening(_ listening: Bool) {
        if listening {
            phase = .listening
        } else if phase == .listening {
            phase = .idle
        }
    }

    func startCall() {
        callActive = true
        errorLine = nil
        needsDictation = true
    }

    func endCall() {
        callActive = false
        needsDictation = false
        synthesizer.stopSpeaking(at: .immediate)
        phase = .idle
    }

    /// Send one utterance to the iPhone and speak what
    /// comes back. The phone's answer is shown verbatim —
    /// post-Shield words, or its plain refusal.
    func send(_ rawText: String, to persona: WatchPersona) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            if callActive { endCall() }
            return
        }
        errorLine = nil
        phase = .thinking
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated else {
            fail("iPhone unreachable — open GUS on iPhone.")
            return
        }
        let message: [String: Any] = [
            WatchLink.utteranceKey: ["text": text, "personaID": persona.id],
        ]
        session.sendMessage(message, replyHandler: { [weak self] reply in
            let ok = reply["ok"] as? Bool ?? false
            let replyText = reply["reply"] as? String ?? ""
            let detail = reply["detail"] as? String
            Task { @MainActor in
                guard let self else { return }
                if ok, !replyText.isEmpty {
                    self.recordTurn(
                        persona: persona, userText: text, replyText: replyText)
                    WKInterfaceDevice.current().play(.success)
                    self.speak(replyText)
                } else {
                    self.fail(detail ?? "GUS didn't reply to that.")
                }
            }
        }, errorHandler: { [weak self] _ in
            Task { @MainActor in
                self?.fail("iPhone unreachable — open GUS on iPhone.")
            }
        })
    }

    private func fail(_ line: String) {
        errorLine = line
        callActive = false
        needsDictation = false
        phase = .idle
        WKInterfaceDevice.current().play(.failure)
    }

    private func recordTurn(persona: WatchPersona, userText: String, replyText: String) {
        turns.append(WatchTurn(
            id: UUID(), date: Date(),
            personaID: persona.id, personaName: persona.name,
            userText: userText, replyText: replyText))
        if turns.count > WatchTurn.keepLimit {
            turns.removeFirst(turns.count - WatchTurn.keepLimit)
        }
        if let data = try? JSONEncoder().encode(turns) {
            groupDefaults?.set(data, forKey: WatchLink.turnsDefaultsKey)
        }
    }

    /// Speak the reply on the wrist. The watch's own
    /// system voice for v1 — the persona's Kokoro voice
    /// lives on the phone, and streaming it here is a
    /// later upgrade, not a silent substitution.
    private func speak(_ text: String) {
        phase = .speaking
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    // MARK: - Display board

    func setBoard(nameTag: String? = nil, message: String? = nil) {
        if let nameTag { board.nameTag = nameTag }
        if let message { board.message = message }
        persistBoard()
    }

    /// Adopt the board the phone published, when it is
    /// newer than the last one adopted — a wrist-dictated
    /// edit stands until the phone actually changes its
    /// words, instead of being overwritten by every
    /// snapshot that repeats the old ones.
    func applyPhoneBoard(from snapshot: WatchSnapshot?) {
        guard let snapshot else { return }
        let phone = WatchDisplayBoard(nameTag: snapshot.boardName, message: snapshot.boardMessage)
        guard !phone.nameTag.isEmpty || !phone.message.isEmpty else { return }
        let appliedKey = WatchLink.displayBoardDefaultsKey + ".appliedPhone"
        if let data = groupDefaults?.data(forKey: appliedKey),
           let applied = try? JSONDecoder().decode(WatchDisplayBoard.self, from: data),
           applied.nameTag == phone.nameTag, applied.message == phone.message {
            return
        }
        board = phone
        persistBoard()
        if let data = try? JSONEncoder().encode(phone) {
            groupDefaults?.set(data, forKey: appliedKey)
        }
    }

    private func persistBoard() {
        if let data = try? JSONEncoder().encode(board) {
            groupDefaults?.set(data, forKey: WatchLink.displayBoardDefaultsKey)
        }
    }
}

// MARK: - Speech finishing

extension WatchCommunicatorModel: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in self.speechEnded() }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        didCancel utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in self.speechEnded() }
    }

    private func speechEnded() {
        guard phase == .speaking else { return }
        phase = .idle
        // In a call, the next leg is listening again.
        if callActive {
            needsDictation = true
        }
    }
}
