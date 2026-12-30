import AVFoundation
import ImageIO
import UIKit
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
            case .idle: return "Tap Call and talk"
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
    /// Mute (v0.92.12, Glenn): the mic button is a
    /// mute toggle now, not push-to-talk. Muted stops
    /// the recorder outright — nothing is captured,
    /// nothing rides to the phone — and unmuting
    /// resumes listening in a live call. It can be
    /// set before a call, too: the call then starts
    /// muted and stays that way until unmuted.
    @Published private(set) var muted = false
    /// Display-board keep-showing (v0.92.12): persisted
    /// on the wrist, default off. See boardAppeared().
    @Published var boardAlwaysOn: Bool {
        didSet {
            groupDefaults?.set(boardAlwaysOn, forKey: WatchLink.boardAlwaysOnDefaultsKey)
            if boardAlwaysOn {
                if boardVisible { startBoardSession() }
            } else {
                stopBoardSession()
            }
        }
    }
    /// Plain words when watchOS would not keep the
    /// board session — never a silent no-op.
    @Published private(set) var boardSessionNote: String?
    private var boardVisible = false
    /// The synced display-board image (v0.92.12).
    @Published private(set) var boardImageData: Data?
    /// Tap-to-talk options (v0.92.12), persisted on
    /// the wrist. Defaults: double-tap on, long-press
    /// off, chirp on — usage will tell which survive.
    @Published var doubleTapCall: Bool {
        didSet { groupDefaults?.set(doubleTapCall, forKey: WatchLink.doubleTapCallDefaultsKey) }
    }
    @Published var longPressCall: Bool {
        didSet { groupDefaults?.set(longPressCall, forKey: WatchLink.longPressCallDefaultsKey) }
    }
    @Published var chirpOnCallStart: Bool {
        didSet { groupDefaults?.set(chirpOnCallStart, forKey: WatchLink.chirpDefaultsKey) }
    }
    /// Launch-into-call (v0.92.13), persisted on the
    /// wrist, default off: opening GUS starts the
    /// call immediately (the Siri "open GUS" route).
    @Published var launchIntoCall: Bool {
        didSet { groupDefaults?.set(launchIntoCall, forKey: WatchLink.launchIntoCallDefaultsKey) }
    }
    /// Call playback volume 0…1 (v0.92.13): the crown
    /// turns this during a call instead of paging.
    /// watchOS gives apps no system-volume control, so
    /// this is the reply player's own volume — Kokoro
    /// sentences, the chirp, and the fallback voice.
    @Published private(set) var callVolume: Float = 1 {
        didSet {
            groupDefaults?.set(
                Double(callVolume), forKey: "gus.watch.callVolume")
        }
    }
    /// When the crown last turned, so the view can
    /// show the volume pill briefly and let it fade.
    @Published private(set) var volumeChangedAt: Date?
    private var chirpPlayer: AVAudioPlayer?
    /// Test-sound diagnostic result (v0.100.36).
    @Published private(set) var testSoundNote: String?
    private var boardSession: WKExtendedRuntimeSession?
    /// Raised when a call leg finishes speaking and the
    /// next dictation should open; the view observes and
    /// clears it. The model never presents UI itself.
    @Published var needsDictation = false
    /// Mic level 0…1 while recording (v0.92.6). There
    /// is no live transcript on the wrist — Speech does
    /// not exist on watchOS — so the level meter is the
    /// honest sign it is hearing you; your iPhone turns
    /// the recording into words.
    @Published private(set) var listeningLevel: Double = 0
    /// Which voice is speaking, honestly (v0.92.3): the
    /// persona's Kokoro voice from the phone, or the
    /// Watch system voice when Kokoro was unavailable
    /// or too slow — never a silent substitution.
    @Published private(set) var voiceLabel: String?
    /// Phone voice call live state (v0.100.1): set by
    /// the iPhone over WatchConnectivity while its call
    /// runs; the wrist auto-shows captions (wearable
    /// badge). Cleared when the phone call ends.
    @Published private(set) var phoneCallActive = false
    @Published private(set) var phoneCaption = ""
    /// Speaking level 0…1 for the portrait's jaw pulse
    /// (v0.92.3): amplitude-driven, viseme-lite. True
    /// lip-sync needs a rigged model on the wrist,
    /// which is later work, said plainly.
    @Published private(set) var jawLevel: Double = 0
    /// The operator's imported-avatar portrait, synced
    /// from the phone at runtime (v0.92.3) — their own
    /// file, personal-use license, never bundled.
    /// Replace with a licensed avatar before App Store
    /// distribution.
    @Published private(set) var customAvatarData: Data?
    private var callPersona: WatchPersona?
    private var recorder = WatchUtteranceRecorder()
    private var recordingAvailable = true
    private var currentExchangeID: String?
    private var pendingPersona: WatchPersona?
    private var fallbackExchangeID: String?
    private var audioQueue: [Int: URL] = [:]
    private var audioNextSequence = 0
    private var audioTotal = 0
    private var audioPlayer: AVAudioPlayer?
    private var fallbackTimer: Timer?
    private var replyTextForFallback = ""
    private var thinkingTimer: Timer?
    /// Last watch-exchange step (v0.100.32 breadcrumb):
    /// sent/thinking/reply/timeout + persona, in app
    /// group defaults so a stuck call can say where.
    private func breadcrumb(_ step: String) {
        groupDefaults?.set(
            "\(step) persona=\(callPersona?.id ?? pendingPersona?.id ?? "?") at=\(Date())",
            forKey: "gus.watch.exchangeBreadcrumb")
    }
    /// Thinking never spins forever (v0.100.32): 25 s
    /// with no reply fails loud with retry words.
    private func armThinkingTimeout(exchangeID: String) {
        thinkingTimer?.invalidate()
        breadcrumb("thinking")
        thinkingTimer = Timer.scheduledTimer(
            withTimeInterval: 25, repeats: false
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.phase == .thinking,
                      self.currentExchangeID == exchangeID else { return }
                self.breadcrumb("timeout-25s")
                self.fail("No reply from your iPhone in 25 seconds — open GUS on iPhone, check the brain is loaded, then tap Call to retry.")
            }
        }
    }
    private var meterTimer: Timer?

    private let synthesizer = AVSpeechSynthesizer()
    private var groupDefaults: UserDefaults? {
        UserDefaults(suiteName: WatchLink.appGroup)
    }

    override init() {
        selectedPersonaID = UserDefaults(suiteName: WatchLink.appGroup)?
            .string(forKey: WatchLink.personaPickDefaultsKey) ?? "gus"
        boardAlwaysOn = UserDefaults(suiteName: WatchLink.appGroup)?
            .bool(forKey: WatchLink.boardAlwaysOnDefaultsKey) ?? false
        let defaults = UserDefaults(suiteName: WatchLink.appGroup)
        doubleTapCall = defaults?.object(forKey: WatchLink.doubleTapCallDefaultsKey) as? Bool ?? true
        longPressCall = defaults?.object(forKey: WatchLink.longPressCallDefaultsKey) as? Bool ?? false
        chirpOnCallStart = defaults?.object(forKey: WatchLink.chirpDefaultsKey) as? Bool ?? true
        launchIntoCall = defaults?.object(forKey: WatchLink.launchIntoCallDefaultsKey) as? Bool ?? false
        callVolume = Float(defaults?.object(
            forKey: "gus.watch.callVolume") as? Double ?? 1)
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
        customAvatarData = groupDefaults?.data(
            forKey: WatchLink.customAvatarDefaultsKey)
            ?? Self.avatarPortraitFileData()
        // Sanitized on load (v0.94.11): a board image
        // stored by an older build can be full-size;
        // decoding it in the board view's body was a
        // wrist jetsam on launch. Bounded thumbnail
        // or nothing.
        boardImageData = Self.sanitizedBoardImage(
            groupDefaults?.data(
                forKey: WatchLink.boardImageDefaultsKey))
        recorder.onLevel = { [weak self] level in
            Task { @MainActor in self?.listeningLevel = level }
        }
        recorder.onUtteranceAudio = { [weak self] url in
            Task { @MainActor in
                guard let self, !self.muted, let persona = self.callPersona else { return }
                self.listeningLevel = 0
                self.sendAudio(url, to: persona)
            }
        }
        recorder.onUnavailable = { [weak self] words in
            Task { @MainActor in
                guard let self else { return }
                self.recordingAvailable = false
                self.errorLine = words
                self.listeningLevel = 0
                self.phase = .idle
                // Fall back to the dictation sheet — the
                // call continues the v0.92.2 way.
                if self.callActive { self.needsDictation = true }
            }
        }
        NotificationCenter.default.addObserver(
            forName: .gusWatchReplyReceived, object: nil, queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            Task { @MainActor in self?.handleReplyMessage(info) }
        }
        NotificationCenter.default.addObserver(
            forName: .gusWatchFileReceived, object: nil, queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            Task { @MainActor in self?.handleReceivedFile(info) }
        }
        NotificationCenter.default.addObserver(
            forName: .gusWatchPhoneCall, object: nil, queue: .main
        ) { [weak self] note in
            let info = note.userInfo ?? [:]
            Task { @MainActor in
                guard let self else { return }
                self.phoneCallActive = info["active"] as? Bool ?? false
                self.phoneCaption = info["caption"] as? String ?? ""
                if !self.phoneCallActive { self.phoneCaption = "" }
            }
        }
    }

    private static var avatarPortraitFileURL: URL? {
        FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: WatchLink.appGroup)?
            .appendingPathComponent("custom-avatar-portrait.jpg")
    }

    private static func avatarPortraitFileData() -> Data? {
        avatarPortraitFileURL.flatMap { try? Data(contentsOf: $0) }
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
        // One persona truth (v0.100.32): a phone pick
        // newer than the wrist's last pick wins and is
        // adopted; a wrist pick sends to the phone.
        if let snapshot, let active = snapshot.activePersonaID,
           active != selectedPersonaID,
           shelf.contains(where: { $0.id == active }) {
            let pickAt = groupDefaults?.object(
                forKey: "gus.watch.personaPickAt") as? Date
                ?? .distantPast
            if snapshot.generatedAt > pickAt,
               let persona = shelf.first(where: { $0.id == active }) {
                return persona
            }
        }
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
        groupDefaults?.set(Date(), forKey: "gus.watch.personaPickAt")
        sendPickToPhone(key: WatchLink.personaPickKey,
                        value: shelf[next].id)
        WKInterfaceDevice.current().play(.click)
    }

    /// Adopt a newer phone pick (v0.100.32), called
    /// when a snapshot lands — never during render.
    func applySnapshotPersona(_ snapshot: WatchSnapshot?) {
        guard let snapshot, let active = snapshot.activePersonaID,
              active != selectedPersonaID else { return }
        let pickAt = groupDefaults?.object(
            forKey: "gus.watch.personaPickAt") as? Date ?? .distantPast
        guard snapshot.generatedAt > pickAt else { return }
        selectedPersonaID = active
        groupDefaults?.set(
            snapshot.generatedAt, forKey: "gus.watch.personaPickAt")
    }

    /// Wrist pick -> phone (v0.100.32): live when
    /// reachable, queued userInfo otherwise; the
    /// phone confirms by snapshot either way.
    func sendPickToPhone(key: String, value: String) {
        let session = WCSession.default
        guard WCSession.isSupported(),
              session.activationState == .activated else { return }
        if session.isReachable {
            session.sendMessage(
                [key: value], replyHandler: nil, errorHandler: nil)
        } else {
            session.transferUserInfo([key: value])
        }
    }

    func toggleBrainMode(current: String?) {
        sendPickToPhone(
            key: WatchLink.brainModeKey,
            value: current == "core" ? "onDevice" : "core")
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

    /// The status line under the persona's name: the
    /// phase in plain words, or Muted while muted —
    /// a muted wrist never claims to be listening.
    var statusLabel: String {
        if muted && callActive { return "Muted — tap the mic to talk" }
        return phase.label
    }

    /// Flip mute (v0.92.12). Muting stops recording
    /// at once and drops the level meter; unmuting
    /// in a live, idle call resumes listening.
    func toggleMute() {
        muted.toggle()
        WKInterfaceDevice.current().play(.click)
        if muted {
            recorder.stop()
            listeningLevel = 0
            if phase == .listening { phase = .idle }
        } else if callActive && phase == .idle {
            beginListening()
        }
    }

    /// Crown volume (v0.92.13, Glenn's field report:
    /// mid-call the crown paged avatar → messages →
    /// board → status instead of turning the sound).
    /// During a call the app locks paging and the
    /// crown lands here; the change applies to the
    /// sentence playing now and every one after.
    func setCallVolume(_ volume: Float) {
        callVolume = min(1, max(0, volume))
        audioPlayer?.volume = callVolume
        chirpPlayer?.volume = callVolume == 0 ? 0 : max(callVolume, 0.85)
        volumeChangedAt = Date()
    }

    /// Call mode (v0.92.6): the wrist records — speak
    /// naturally, a ~1.2 s pause ends the segment and
    /// the audio rides to the iPhone, which transcribes
    /// it (Speech does not exist on watchOS), answers,
    /// and streams the reply back sentence by sentence
    /// in the persona's Kokoro voice; listening resumes.
    /// If the mic is denied or unavailable, the
    /// dictation sheet loop takes over and says why.
    func startCall(to persona: WatchPersona) {
        // Breadcrumb (v0.100.33): reachability +
        // phone-call state at tap time, so a
        // blocked Watch call names its blocker.
        // Reachable = phone app foreground OR
        // minimized-but-running; WCSession wakes
        // it for the exchange either way.
        breadcrumb("call-start reachable=\(WCSession.default.isReachable) phoneCall=\(phoneCallActive)")
        callActive = true
        callPersona = persona
        errorLine = nil
        if chirpOnCallStart {
            playChirp()
            // Let the chirp finish before the mic opens,
            // so the wrist doesn't record its own hello.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.beginListening()
            }
        } else {
            beginListening()
        }
    }

    /// Communicator chirps (v0.100.38, Glenn: a tad
    /// TNG badge-like; original synthesized tones, no
    /// sample, same on watch, iPhone, and Mac): open
    /// is a quick bright ascending double-chirp with
    /// pitch glide, close is the descending variant.
    /// ~0.25 s, sine + soft harmonics, not harsh.
    private func playChirp() {
        playTones([(1_760, 2_093, 0.09), (0, 0, 0.03), (2_093, 2_637, 0.11)])
    }

    /// Chirps are call start/stop ONLY (v0.100.36,
    /// Glenn: tones during Speaking, then no words).
    /// Voice always wins: any chirp still sounding is
    /// killed before reply playback or system voice,
    /// so a chirp session can never block the speaker.
    private func stopChirp() {
        chirpPlayer?.stop()
        chirpPlayer = nil
    }

    private func playCloseTone() {
        playTones([(2_093, 1_760, 0.09), (0, 0, 0.03), (1_568, 1_318, 0.11)])
    }

    /// Play test sound (v0.100.36 diagnostic, status
    /// page): chirp tones then the Watch voice, same
    /// session path as replies. The note names system
    /// volume + route so silent-with-crown-at-100%
    /// separates app volume from Watch volume.
    func playTestSound() {
        let session = AVAudioSession.sharedInstance()
        let sysPct = Int(session.outputVolume * 100)
        testSoundNote = "Test sound playing — Watch media volume \(sysPct)%, app volume \(Int(callVolume * 100))%. Media volume is separate from the crown: if silent, raise it in Watch Settings → Sounds & Haptics and check Silent Mode is off."
        breadcrumb("test-sound sysVol=\(session.outputVolume) route=\(session.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ","))")
        playChirp()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            self?.speak("GUS test sound. If you can hear this, Watch audio works.")
        }
    }

    /// Playback session, honestly (v0.100.32): after
    /// recording (.playAndRecord) a bare category
    /// change while active can fail silently and
    /// Speaking played nothing. Deactivate, set
    /// .playback, reactivate; report success.
    @discardableResult
    private func activatePlayback() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setActive(false, options: .notifyOthersOnDeactivation)
            try session.setCategory(.playback, mode: .default)
            try session.setActive(true)
            breadcrumb("audio-session-ok vol=\(callVolume) sysVol=\(session.outputVolume) route=\(session.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ","))")
            return true
        } catch {
            breadcrumb("audio-session-failed")
            return false
        }
    }

    /// Segments are (startHz, endHz, seconds); a
    /// zero segment is a silent gap between chirps.
    private func playTones(_ segments: [(Double, Double, Double)]) {
        let sampleRate = 22_050
        let seconds = segments.reduce(0) { $0 + $1.2 }
        let frames = Int(Double(sampleRate) * seconds)
        var samples = Data(capacity: frames * 2)
        var phase = 0.0
        for segment in segments {
            let segmentFrames = Int(Double(sampleRate) * segment.2)
            for offset in 0..<segmentFrames {
                let progress = Double(offset) / Double(max(1, segmentFrames))
                let frequency = segment.0 + (segment.1 - segment.0) * progress
                phase += 2 * .pi * frequency / Double(sampleRate)
                let envelope = sin(.pi * progress)
                let tone = sin(phase) + 0.25 * sin(2 * phase) + 0.08 * sin(3 * phase)
                let value = Int16(max(-1, min(1, tone / 1.33)) * envelope * 0.9 * 32_767)
                withUnsafeBytes(of: value.littleEndian) { samples.append(contentsOf: $0) }
            }
        }
        var wav = Data()
        func append32(_ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
        }
        func append16(_ value: UInt16) {
            withUnsafeBytes(of: value.littleEndian) { wav.append(contentsOf: $0) }
        }
        wav.append(Data("RIFF".utf8)); append32(UInt32(36 + samples.count))
        wav.append(Data("WAVEfmt ".utf8)); append32(16); append16(1); append16(1)
        append32(UInt32(sampleRate)); append32(UInt32(sampleRate * 2))
        append16(2); append16(16)
        wav.append(Data("data".utf8)); append32(UInt32(samples.count))
        wav.append(samples)
        activatePlayback()
        chirpPlayer = try? AVAudioPlayer(data: wav)
        chirpPlayer?.volume = callVolume
        chirpPlayer?.prepareToPlay()
        if chirpPlayer?.play() != true {
            breadcrumb("chirp-play-failed")
        }
    }

    func endCall() {
        thinkingTimer?.invalidate()
        let wasActive = callActive
        callActive = false
        muted = false
        needsDictation = false
        recorder.stop()
        stopPlayback()
        synthesizer.stopSpeaking(at: .immediate)
        // Close tone LAST (v0.100.36): recorder/playback
        // teardown after it raced its session and the
        // chirp came out faint or not at all.
        if wasActive, chirpOnCallStart { playCloseTone() }
        listeningLevel = 0
        phase = .idle
    }

    private func beginListening() {
        guard callActive, !muted else { return }
        if recordingAvailable {
            phase = .listening
            listeningLevel = 0
            recorder.start()
        } else {
            needsDictation = true
        }
    }

    /// Barge-in (v0.92.3): tap the avatar while it
    /// speaks and playback stops; in a call, listening
    /// resumes at once.
    func bargeIn() {
        guard phase == .speaking else { return }
        stopPlayback()
        synthesizer.stopSpeaking(at: .immediate)
        fallbackTimer?.invalidate()
        if let currentExchangeID { fallbackExchangeID = currentExchangeID }
        phase = .idle
        if callActive { beginListening() }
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
        let exchangeID = UUID().uuidString
        currentExchangeID = exchangeID
        armThinkingTimeout(exchangeID: exchangeID)
        audioQueue = [:]
        audioNextSequence = 0
        audioTotal = 0
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated else {
            fail("iPhone unreachable — open GUS on iPhone.")
            return
        }
        let message: [String: Any] = [
            WatchLink.utteranceKey: ["text": text, "personaID": persona.id,
                                     WatchLink.exchangeIDKey: exchangeID],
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
                    self.awaitPersonaVoice(
                        replyText: replyText, personaName: persona.name,
                        exchangeID: exchangeID)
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

    /// Send one recorded utterance to the iPhone
    /// (v0.92.6): the audio file transfers with the
    /// exchange id; the phone transcribes, answers,
    /// and sends the reply back as a live message.
    /// The wrist shows Thinking until it lands.
    private func sendAudio(_ url: URL, to persona: WatchPersona) {
        errorLine = nil
        phase = .thinking
        let exchangeID = UUID().uuidString
        currentExchangeID = exchangeID
        pendingPersona = persona
        armThinkingTimeout(exchangeID: exchangeID)
        audioQueue = [:]
        audioNextSequence = 0
        audioTotal = 0
        let session = WCSession.default
        guard WCSession.isSupported(), session.activationState == .activated else {
            fail("iPhone unreachable — open GUS on iPhone.")
            return
        }
        breadcrumb("send-audio reachable=\(session.isReachable)")
        session.transferFile(url, metadata: [
            WatchLink.fileKindKey: WatchLink.utteranceAudioFileKind,
            WatchLink.exchangeIDKey: exchangeID,
            WatchLink.personaIDKey: persona.id,
        ])
    }

    /// The phone's reply to a recorded utterance
    /// (v0.92.6), posted by the snapshot model which
    /// owns the session delegate.
    private func handleReplyMessage(_ info: [AnyHashable: Any]) {
        guard let exchangeID = info[WatchLink.exchangeIDKey] as? String,
              exchangeID == currentExchangeID,
              let persona = pendingPersona else { return }
        let ok = info["ok"] as? Bool ?? false
        let replyText = info["reply"] as? String ?? ""
        let userText = info["userText"] as? String ?? ""
        let detail = info["detail"] as? String
        if ok, !replyText.isEmpty {
            recordTurn(
                persona: persona,
                userText: userText.isEmpty ? "(spoken)" : userText,
                replyText: replyText)
            WKInterfaceDevice.current().play(.success)
            awaitPersonaVoice(
                replyText: replyText, personaName: persona.name,
                exchangeID: exchangeID)
        } else {
            fail(detail ?? "GUS didn't reply to that.")
        }
    }

    private func fail(_ line: String) {
        thinkingTimer?.invalidate()
        breadcrumb("failed")
        errorLine = line
        callActive = false
        muted = false
        recorder.stop()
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

    /// Wait briefly for the persona's Kokoro voice from
    /// the phone (v0.92.3): sentence audio rides file
    /// transfers behind the text reply. If the first
    /// sentence hasn't started within ~4 s — Kokoro
    /// unavailable or slow — the Watch system voice
    /// speaks instead and the label says so; late audio
    /// for that exchange is ignored, never doubled.
    private func awaitPersonaVoice(
        replyText: String, personaName: String, exchangeID: String
    ) {
        thinkingTimer?.invalidate()
        breadcrumb("reply")
        replyTextForFallback = replyText
        if callVolume == 0 {
            errorLine = "Watch volume is 0 — turn the crown up to hear replies."
        } else if AVAudioSession.sharedInstance().outputVolume < 0.15 {
            // Crown sets only the player's volume; the
            // Watch system volume caps everything and
            // apps cannot raise it (v0.100.36).
            errorLine = "Watch media volume is low (separate from the crown) — raise it in Watch Settings → Sounds & Haptics."
            breadcrumb("sys-vol-low \(AVAudioSession.sharedInstance().outputVolume)")
        }
        phase = .speaking
        voiceLabel = "Waiting for voice…"
        fallbackTimer?.invalidate()
        fallbackTimer = Timer.scheduledTimer(
            withTimeInterval: 4, repeats: false
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self,
                      self.currentExchangeID == exchangeID,
                      self.audioPlayer == nil,
                      self.phase == .speaking else { return }
                self.fallbackExchangeID = exchangeID
                self.voiceLabel = "Watch voice"
                self.speak(replyText)
            }
        }
        playNextAudioIfReady()
    }

    /// A file landed from the phone (v0.92.3): reply
    /// audio queues by sentence sequence; the imported
    /// portrait replaces the kept copy.
    private func handleReceivedFile(_ info: [AnyHashable: Any]) {
        guard let kind = info[WatchLink.fileKindKey] as? String,
              let url = info["url"] as? URL else { return }
        if kind == WatchLink.avatarFileKind {
            if let data = try? Data(contentsOf: url) {
                customAvatarData = data
                groupDefaults?.set(data, forKey: WatchLink.customAvatarDefaultsKey)
                // File backup in the app group (v0.92.16):
                // defaults alone lost the portrait across
                // reinstalls; the file survives where the
                // group container does, and the phone
                // re-sends on launch regardless.
                if let file = Self.avatarPortraitFileURL {
                    try? data.write(to: file, options: .atomic)
                }
                if let revision = info[WatchLink.revisionKey] as? Int {
                    groupDefaults?.set(
                        revision, forKey: WatchLink.customAvatarRevisionKey)
                }
            }
            return
        }
        if kind == WatchLink.boardImageFileKind {
            let raw = (try? Data(contentsOf: url)) ?? Data()
            // Bounded before it is kept or shown
            // (v0.94.11): oversized or unreadable
            // transfers clear the board image instead
            // of crashing the wrist on decode.
            let data = raw.isEmpty
                ? nil : Self.sanitizedBoardImage(raw)
            boardImageData = data
            if let data {
                groupDefaults?.set(data, forKey: WatchLink.boardImageDefaultsKey)
            } else {
                groupDefaults?.removeObject(forKey: WatchLink.boardImageDefaultsKey)
            }
            if let revision = info[WatchLink.revisionKey] as? Int {
                groupDefaults?.set(
                    revision, forKey: WatchLink.boardImageRevisionKey)
            }
            return
        }
        guard kind == WatchLink.audioFileKind,
              let exchangeID = info[WatchLink.exchangeIDKey] as? String,
              exchangeID == currentExchangeID,
              exchangeID != fallbackExchangeID,
              let sequence = info[WatchLink.sequenceKey] as? Int
        else { return }
        audioTotal = info[WatchLink.totalKey] as? Int ?? audioTotal
        audioQueue[sequence] = url
        playNextAudioIfReady()
    }

    /// Offline WAV peak (v0.100.36): decode the
    /// 16-bit PCM samples BEFORE playing. The .35
    /// metering guard could be fooled (chirp peak,
    /// route metering) and Glenn heard bleeps then
    /// silence; a file whose own samples are near
    /// silent never plays — Watch voice speaks the
    /// same words at once instead.
    private func wavPeak(_ url: URL) -> Float {
        guard let data = try? Data(contentsOf: url),
              data.count > 44 else { return 0 }
        var peak: Float = 0
        var i = 44
        while i + 1 < data.count {
            let v = Int16(bitPattern: UInt16(data[i])
                | (UInt16(data[i + 1]) << 8))
            peak = max(peak, abs(Float(v)) / 32_767)
            i += 2
        }
        return peak
    }

    private func playNextAudioIfReady() {
        stopChirp()
        guard audioPlayer == nil,
              let url = audioQueue.removeValue(forKey: audioNextSequence)
        else { return }
        do {
            guard activatePlayback() else {
                throw NSError(domain: "gus.watch.audio", code: 1)
            }
            // Loud and clear (v0.92.16, Glenn: 100% was
            // still quiet): the Kokoro WAV is peak-normalized
            // on the phone before it rides over, which is the
            // real gain. (v0.92.17: no explicit speaker route —
            // overrideOutputAudioPort(.speaker) is unavailable
            // on watchOS and failed Glenn's archive; the
            // playback category already routes to the watch
            // speaker when no headphones are connected.)
            let filePeak = wavPeak(url)
            let player = try AVAudioPlayer(contentsOf: url)
            breadcrumb("audio-offline peak=\(filePeak) dur=\(player.duration) sysVol=\(AVAudioSession.sharedInstance().outputVolume)")
            // Silent/too-short persona file: do not
            // play bleeps-then-nothing. Watch voice
            // speaks the whole reply now; late files
            // for this exchange are ignored.
            if filePeak < 0.02
                || (player.duration < 0.3
                    && replyTextForFallback.count > 12) {
                breadcrumb("audio-file-silent peak=\(filePeak)")
                if let currentExchangeID {
                    fallbackExchangeID = currentExchangeID
                }
                audioQueue = [:]
                voiceLabel = "Watch voice"
                speak(replyTextForFallback)
                return
            }
            let bytes = (try? FileManager.default.attributesOfItem(
                atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
            breadcrumb("audio-file bytes=\(bytes) dur=\(player.duration) fmt=\(player.format.sampleRate)Hz/\(player.format.channelCount)ch")
            player.delegate = self
            player.volume = callVolume == 0 ? 0 : max(callVolume, 0.9)
            player.isMeteringEnabled = true
            audioPlayer = player
            fallbackTimer?.invalidate()
            voiceLabel = "Persona voice"
            phase = .speaking
            player.prepareToPlay()
            if player.play() {
                breadcrumb("audio-playing vol=\(callVolume)")
                startMetering()
            } else {
                // Fail loud, never silent Speaking.
                breadcrumb("audio-play-failed")
                audioPlayer = nil
                voiceLabel = "Watch voice"
                errorLine = "Watch audio didn't start — turn the crown up and tap Call to retry."
                speak(replyTextForFallback)
            }
        } catch {
            breadcrumb("audio-error")
            audioNextSequence += 1
            if audioQueue[audioNextSequence] != nil {
                playNextAudioIfReady()
            } else {
                voiceLabel = "Watch voice"
                speak(replyTextForFallback)
            }
        }
    }

    private var meterTicks = 0
    private var meterPeak: Float = -160
    private func startMetering() {
        meterTicks = 0
        meterPeak = -160
        meterTimer?.invalidate()
        meterTimer = Timer.scheduledTimer(
            withTimeInterval: 0.08, repeats: true
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, let player = self.audioPlayer else { return }
                player.updateMeters()
                let power = player.averagePower(forChannel: 0)
                self.jawLevel = min(1, max(0, Double((power + 50) / 50)))
                // Silent-file guard (v0.100.36): play()
                // said yes but nothing is sounding —
                // peak still near silence after ~0.6 s
                // means the persona file is silent or
                // routed nowhere; speak the same words
                // in the Watch voice at once, loud.
                self.meterTicks += 1
                self.meterPeak = max(
                    self.meterPeak, player.peakPower(forChannel: 0))
                if self.meterTicks == 15,
                   player.currentTime < 0.2,
                   self.phase == .speaking {
                    self.breadcrumb("audio-no-progress t=\(player.currentTime)")
                    self.stopPlayback()
                    if let id = self.currentExchangeID {
                        self.fallbackExchangeID = id
                    }
                    self.voiceLabel = "Watch voice"
                    self.speak(self.replyTextForFallback)
                    return
                }
                if self.meterTicks == 5, self.meterPeak < -40,
                   self.phase == .speaking {
                    self.breadcrumb("audio-silent peak=\(self.meterPeak)")
                    self.stopPlayback()
                    self.voiceLabel = "Watch voice"
                    self.speak(self.replyTextForFallback)
                }
            }
        }
    }

    private func stopPlayback() {
        audioPlayer?.stop()
        audioPlayer = nil
        audioQueue = [:]
        meterTimer?.invalidate()
        jawLevel = 0
    }

    /// The fallback voice: the Watch's own system voice,
    /// labeled as such whenever it speaks.
    private func speak(_ text: String) {
        stopChirp()
        guard !text.isEmpty else { phase = .idle; return }
        phase = .speaking
        if !activatePlayback() {
            errorLine = "Watch audio didn't start — turn the crown up and tap Call to retry."
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        utterance.volume = callVolume == 0 ? 0 : max(callVolume, 0.9)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        breadcrumb("system-voice-speak vol=\(utterance.volume)")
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

    /// Keep-showing (v0.92.12, Glenn's jewelry case):
    /// while the board is on screen and the toggle is
    /// on, a frontmost extended-runtime session keeps
    /// GUS the front app so the board is simply there
    /// on wrist-raise instead of relaunching. Honest
    /// limit, said in the toggle's own copy: watchOS
    /// owns the screen — no app can force it bright
    /// or stop the wrist-down dim; the session keeps
    /// the board frontmost (self-care sessions run up
    /// to 10 minutes and renew while shown), and the
    /// view holds full contrast in the dimmed state.
    /// It uses more battery; default off.
    func boardAppeared() {
        boardVisible = true
        if boardAlwaysOn { startBoardSession() }
    }

    func boardDisappeared() {
        boardVisible = false
        stopBoardSession()
    }

    private func startBoardSession() {
        guard boardSession == nil else { return }
        let session = WKExtendedRuntimeSession()
        session.delegate = self
        boardSession = session
        boardSessionNote = nil
        session.start()
    }

    private func stopBoardSession() {
        boardSession?.invalidate()
        boardSession = nil
    }

    private func persistBoard() {
        if let data = try? JSONEncoder().encode(board) {
            groupDefaults?.set(data, forKey: WatchLink.displayBoardDefaultsKey)
        }
    }
}

// MARK: - Board keep-showing session

extension WatchCommunicatorModel: WKExtendedRuntimeSessionDelegate {
    nonisolated func extendedRuntimeSessionDidStart(
        _ extendedRuntimeSession: WKExtendedRuntimeSession
    ) {
        Task { @MainActor in self.boardSessionNote = nil }
    }

    nonisolated func extendedRuntimeSessionWillExpire(
        _ extendedRuntimeSession: WKExtendedRuntimeSession
    ) {
        // Renew before the limit lands, while the board
        // is still shown and the toggle still on.
        Task { @MainActor in
            guard self.boardAlwaysOn, self.boardVisible,
                  self.boardSession === extendedRuntimeSession else { return }
            self.boardSession = nil
            self.startBoardSession()
            extendedRuntimeSession.invalidate()
        }
    }

    nonisolated func extendedRuntimeSession(
        _ extendedRuntimeSession: WKExtendedRuntimeSession,
        didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
        error: Error?
    ) {
        Task { @MainActor in
            guard self.boardSession === extendedRuntimeSession else { return }
            self.boardSession = nil
            if self.boardAlwaysOn && self.boardVisible && reason != .none {
                self.boardSessionNote =
                    "watchOS ended keep-showing — the board still works, it just dims on the usual schedule."
            }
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
        jawLevel = 0
        // In a call, the next leg is listening again.
        if callActive {
            beginListening()
        }
    }
}


extension Notification.Name {
    /// A file transfer from the iPhone landed on the
    /// wrist (v0.92.3); userInfo carries kind + copied
    /// file URL + metadata. Posted by the snapshot
    /// model, which owns the session delegate.
    static let gusWatchFileReceived =
        Notification.Name("gus.watch.fileReceived")
    /// The phone's reply to a recorded utterance
    /// (v0.92.6); userInfo carries the reply payload.
    static let gusWatchReplyReceived =
        Notification.Name("gus.watch.replyReceived")
    /// Phone voice-call state (v0.100.1); userInfo
    /// carries active + caption. Posted by the
    /// snapshot model, which owns the session delegate.
    static let gusWatchPhoneCall =
        Notification.Name("gus.watch.phoneCall")
}

extension WatchCommunicatorModel: AVAudioPlayerDelegate {
    nonisolated func audioPlayerDidFinishPlaying(
        _ player: AVAudioPlayer, successfully flag: Bool
    ) {
        Task { @MainActor in
            self.audioPlayer = nil
            self.meterTimer?.invalidate()
            self.jawLevel = 0
            self.audioNextSequence += 1
            if self.audioQueue[self.audioNextSequence] != nil {
                self.playNextAudioIfReady()
            } else if self.audioTotal > 0,
                      self.audioNextSequence >= self.audioTotal {
                self.phase = .idle
                if self.callActive { self.beginListening() }
            }
            // Otherwise the next sentence is still in
            // flight; its arrival restarts playback.
        }
    }
}

/// Wrist utterance recorder for Call mode (v0.92.6):
/// Speech does not exist on watchOS, so the wrist
/// records and the iPhone transcribes. AVAudioRecorder
/// with metering — speech above the threshold arms
/// the segment, ~1.2 s of quiet after it ends the
/// segment and hands the audio file up. A 30 s cap
/// keeps one segment one thought. Mic denied or a
/// recorder that won't start reports in plain words
/// and the model falls back to the dictation sheet.
final class WatchUtteranceRecorder {
    var onLevel: ((Double) -> Void)?
    var onUtteranceAudio: ((URL) -> Void)?
    var onUnavailable: ((String) -> Void)?

    private var recorder: AVAudioRecorder?
    private var meterTimer: Timer?
    private var heardSpeech = false
    private var quietSince: Date?
    private var startedAt: Date?
    private var running = false

    /// Average power (dBFS) that counts as speech.
    private static let speechThreshold: Float = -35
    private static let silenceSeconds: TimeInterval = 1.2
    private static let maxSeconds: TimeInterval = 30

    func start() {
        Task {
            let granted = await AVAudioApplication.requestRecordPermission()
            await MainActor.run {
                guard granted else {
                    self.onUnavailable?(
                        "The microphone is off for GUS on this Watch — using dictation instead. Allow it in Watch Settings → Privacy → Microphone to call hands-free.")
                    return
                }
                self.begin()
            }
        }
    }

    private func begin() {
        stop()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("gus-utterance-\(UUID().uuidString).m4a")
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
            ]
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.record() else {
                onUnavailable?(
                    "The Watch microphone couldn't start — using dictation instead.")
                return
            }
            self.recorder = recorder
            heardSpeech = false
            quietSince = nil
            startedAt = Date()
            running = true
            meterTimer = Timer.scheduledTimer(
                withTimeInterval: 0.1, repeats: true
            ) { [weak self] _ in
                self?.tick()
            }
        } catch {
            onUnavailable?(
                "The Watch microphone couldn't start — using dictation instead.")
        }
    }

    private func tick() {
        guard running, let recorder else { return }
        recorder.updateMeters()
        let power = recorder.averagePower(forChannel: 0)
        onLevel?(min(1, max(0, Double((power + 60) / 60))))
        let now = Date()
        if power > Self.speechThreshold {
            heardSpeech = true
            quietSince = nil
        } else if heardSpeech {
            if quietSince == nil { quietSince = now }
            if let quietSince,
               now.timeIntervalSince(quietSince) >= Self.silenceSeconds {
                finish()
                return
            }
        }
        if let startedAt,
           now.timeIntervalSince(startedAt) >= Self.maxSeconds {
            if heardSpeech {
                finish()
            } else {
                // Half a minute of nothing is a hang-up
                // in everything but name; restart the
                // segment rather than sending silence.
                begin()
            }
        }
    }

    private func finish() {
        guard let recorder else { return }
        let url = recorder.url
        stop()
        onUtteranceAudio?(url)
    }

    func stop() {
        meterTimer?.invalidate()
        meterTimer = nil
        recorder?.stop()
        recorder = nil
        running = false
        heardSpeech = false
        quietSince = nil
    }
}


extension WatchCommunicatorModel {
    /// Board-image bound (v0.94.11): ImageIO
    /// thumbnail decode to 512 px, re-encoded JPEG
    /// under 1.5 MB. Anything oversized, unreadable,
    /// or not an image returns nil — the board shows
    /// its pick-on-iPhone words instead of crashing.
    static func sanitizedBoardImage(_ data: Data?) -> Data? {
        guard let data, !data.isEmpty,
              data.count <= 25_000_000,
              let source = CGImageSourceCreateWithData(
                data as CFData, nil),
              CGImageSourceGetCount(source) > 0
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(
            source, 0, options as CFDictionary),
            let jpeg = UIImage(cgImage: thumb)
                .jpegData(compressionQuality: 0.75),
            jpeg.count <= 1_500_000
        else { return nil }
        return jpeg
    }
}
