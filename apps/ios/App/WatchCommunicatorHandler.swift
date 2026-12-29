import Foundation
import ShieldKit
import Speech

/// The iPhone half of the wrist communicator (v0.92.2):
/// an utterance dictated on the Watch arrives here and
/// runs the SAME route a typed chat message runs — the
/// Shield gate first (receipt either way), then the
/// persona's brain: on-device or Core, whichever the
/// operator's mode picker says — and the reply is
/// Shield-scanned on the way out before it rides back
/// to the wrist to be shown and spoken.
///
/// The persona is the one picked ON THE WRIST, which
/// need not be the phone's current pick: the shelf is
/// the kick-it-up, so the prompt composes for that
/// persona (their words, their memories, their brain
/// assignment) without moving the phone's own pick.
///
/// History discipline mirrors chat: the exchange is born
/// as sync records in the one conversation (so the desk
/// and the phone chat see it like any other turn), except
/// in incognito, where nothing is recorded and receipts
/// are ephemeral — the wrist does not get a back door
/// around either rule. No new cloud path exists here:
/// the only doors are the on-device brain and the
/// operator's own core, exactly as chat.
@MainActor
final class WatchCommunicatorHandler {
    static let shared = WatchCommunicatorHandler()

    /// Installed by the snapshot builder, which owns the
    /// session state provider. Nil until it starts.
    var stateProvider: (() -> SessionModel.State)?

    private let store = ChatHistoryStore.shared
    private let client = GUSClient.shared
    /// The kept on-device brain and what it was loaded
    /// for — a persona switch on the wrist reloads it,
    /// the same staleness discipline the chat keeps.
    private var brain: LocalBrain?
    private var brainKey: String?
    /// One wrist exchange at a time: the brain runs one
    /// generation at a time, and a second utterance
    /// queues behind the first rather than colliding.
    private var chain: Task<Void, Never>?

    private init() {
        NotificationCenter.default.addObserver(
            forName: .gusReleaseOtherBrains, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.brain = nil
                self?.brainKey = nil
            }
        }
    }

    /// Answer one wrist utterance. Returns the persona's
    /// post-Shield words, or plain words for why not.
    func answer(
        text: String, personaID: String, exchangeID: String = ""
    ) async -> (ok: Bool, reply: String, personaName: String, detail: String) {
        // Serialize behind any exchange already running.
        let previous = chain
        var result: (ok: Bool, reply: String, personaName: String, detail: String)?
        let task = Task { @MainActor in
            await previous?.value
            result = await self.runExchange(
                text: text, personaID: personaID, exchangeID: exchangeID)
        }
        chain = task
        await task.value
        return result ?? (false, "", "Gus", "GUS didn't reply to that.")
    }

    /// Answer one recorded wrist utterance (v0.92.6):
    /// Speech does not exist on watchOS, so the wrist
    /// records and this phone transcribes with the same
    /// recognizer the call screen uses — on-device when
    /// the system allows it — then the words run the
    /// ordinary exchange. Transcription failure is
    /// plain words, never a guess.
    func answerAudio(
        fileURL: URL, personaID: String, exchangeID: String
    ) async -> (ok: Bool, reply: String, personaName: String,
                detail: String, userText: String) {
        switch await transcribe(fileURL: fileURL) {
        case .success(let text):
            let result = await answer(
                text: text, personaID: personaID, exchangeID: exchangeID)
            return (result.ok, result.reply, result.personaName,
                    result.detail, text)
        case .failure(let words):
            return (false, "", "Gus", words, "")
        }
    }

    /// Watch-exchange breadcrumb (v0.100.32): last
    /// step + brain actually used, defaults-kept.
    static func breadcrumb(_ step: String) {
        UserDefaults.standard.set(
            "\(step) brain=\(ActiveBrain.displayName(ActiveBrain.runningNowEntry())) at=\(Date())",
            forKey: "gus.watch.exchangeBreadcrumb")
    }

    private enum Transcription {
        case success(String)
        case failure(String)
    }

    private func transcribe(fileURL: URL) async -> Transcription {
        let status = await withCheckedContinuation {
            (c: CheckedContinuation<SFSpeechRecognizerAuthorizationStatus, Never>) in
            SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) }
        }
        guard status == .authorized else {
            return .failure(
                "Speech recognition isn't allowed for GUS on your iPhone — enable it in Settings → GUS → Speech Recognition, then call again. The Mic button's dictation still works.")
        }
        guard let recognizer = SFSpeechRecognizer(
                locale: Locale(identifier: "en-US")),
              recognizer.isAvailable else {
            return .failure(
                "Speech recognition isn't available on your iPhone right now — the Mic button's dictation still works.")
        }
        let request = SFSpeechURLRecognitionRequest(url: fileURL)
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        // v0.100.32: transcription times out in 15 s —
        // a recognizer that never finals must not hang
        // the wrist in Thinking forever.
        return await withCheckedContinuation { continuation in
            var resumed = false
            var task: SFSpeechRecognitionTask?
            DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
                guard !resumed else { return }
                resumed = true
                task?.cancel()
                Self.breadcrumb("transcribe-timeout-15s")
                continuation.resume(returning: .failure(
                    "I didn't catch that in time — try again, a little closer to the Watch."))
            }
            task = recognizer.recognitionTask(with: request) { result, error in
                guard !resumed else { return }
                if let result, result.isFinal {
                    resumed = true
                    let text = result.bestTranscription.formattedString
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: text.isEmpty
                        ? .failure("I didn't catch that — try again, a little closer to the Watch.")
                        : .success(text))
                } else if error != nil {
                    resumed = true
                    continuation.resume(returning: .failure(
                        "I didn't catch that — try again, a little closer to the Watch."))
                }
                _ = task
            }
        }
    }

    private func runExchange(
        text: String, personaID: String, exchangeID: String
    ) async -> (ok: Bool, reply: String, personaName: String, detail: String) {
        let persona = LocalBrain.starter(id: personaID)
            ?? LocalBrain.activeStarter
            ?? LocalBrain.personaStarters.first { $0.id == "gus" }
        let personaName = persona?.name ?? "Gus"
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return (false, "", personaName, "Nothing was said — nothing was sent.")
        }
        switch stateProvider?() ?? .checking {
        case .signedIn, .signedInOffline:
            break
        case .needsLogin, .needsConnection, .checking:
            return (false, "", personaName,
                    "Open GUS on your iPhone and sign in to talk from your wrist.")
        }
        Self.breadcrumb("exchange-start mode=\(CallMode.preferred.rawValue)")
        // Phone call already live (v0.100.33): one
        // brain resident, one conversation — the
        // wrist shows captions and hears plain
        // words instead of loading a second brain
        // beside the call (the "brain isn't
        // downloaded" complaint Glenn screenshotted
        // was this collision). Watch Call works
        // whenever no phone call is live, phone
        // app foreground or minimized.
        if CallSession.shared.phase == .live
            || CallSession.shared.phase == .connecting {
            Self.breadcrumb("phone-call-active-plain-status")
            return (false, "", personaName,
                    "On a call on iPhone — captions are on your wrist. End that call, then tap Call here and GUS answers from the Watch.")
        }
        let incognito = IncognitoMode.shared.isOn

        // Born as a sync record before the gate, like a
        // typed message: the gate governs dispatch, never
        // whether the operator's words exist in their own
        // history. Incognito is the one exception.
        var userRecord: SyncedChatRecord?
        if !incognito {
            userRecord = store.appendLocal(direction: "in", text: trimmed)
        }

        // Shield in — scanned before any brain sees it,
        // receipt written either way (ephemeral in
        // incognito). Blocked words never dispatch; held
        // words wait for the operator on the phone, and
        // the wrist hears exactly that.
        if ShieldSettings.enabled {
            let scan = ShieldScanner.scan(trimmed, posture: ShieldSettings.posture)
            record(scan, direction: .user, incognito: incognito)
            switch scan.verdict {
            case .block:
                return (false, "", personaName,
                        "Shield stopped that — it matched \(scan.primaryRuleID). It never reached the brain; the scan is in Settings → Security → Shield log.")
            case .quarantine:
                return (false, "", personaName,
                        "Shield held that for your OK — it matched \(scan.primaryRuleID). Nothing was sent; ask again from the phone chat to release it.")
            case .allow:
                break
            }
        }

        let reply: String
        // A Core reply is born in the store by sync ingest
        // itself; an on-device reply is appended below.
        // Never both — the history would say it twice.
        var replyAlreadyRecorded = false
        do {
            if CallMode.preferred == .core, !incognito {
                reply = try await coreReply(
                    text: trimmed, persona: persona, userRecord: userRecord)
                replyAlreadyRecorded = true
            } else {
                // Incognito answers on-device even when the
                // picker says Core — the chat's own rule.
                reply = try await onDeviceReply(text: trimmed, persona: persona)
            }
        } catch let failure as ExchangeFailure {
            return (false, "", personaName, failure.words)
        } catch {
            return (false, "", personaName,
                    "Couldn't reach your GUS core: \(error.localizedDescription)")
        }

        // Shield out — the reply is scanned before the
        // wrist hears it. A blocked reply becomes the
        // canned line, never the stopped words.
        var shown = reply
        if ShieldSettings.enabled, !reply.isEmpty {
            let scan = ShieldScanner.scan(reply, posture: ShieldSettings.posture)
            record(scan, direction: .assistant, incognito: incognito)
            if scan.verdict == .block {
                shown = "I stopped part of that reply — it matched a known injection pattern."
            }
        }
        guard !shown.isEmpty else {
            return (false, "", personaName, "GUS didn't reply to that.")
        }
        if !incognito, !replyAlreadyRecorded {
            store.appendLocal(direction: "out", text: shown)
        }
        // Persona Kokoro voice for the wrist (v0.92.3):
        // the reply is already Shield-scanned above —
        // synthesis only ever speaks post-Shield words.
        // Sentences synthesize and transfer one by one
        // so the wrist starts speaking on the first,
        // not after the last. Fire-and-forget beside
        // the text reply; the wrist's labeled system
        // voice covers any failure here.
        if !exchangeID.isEmpty {
            let voiceID = persona?.assignedVoiceID ?? KokoroVoice.selected.id
            Task { await self.sendKokoroAudio(
                reply: shown, voiceID: voiceID, exchangeID: exchangeID) }
        }
        return (true, shown, personaName, "")
    }

    private struct ExchangeFailure: Error {
        let words: String
    }

    private func record(_ scan: ShieldScanResult, direction: ShieldDirection, incognito: Bool) {
        if incognito {
            _ = ShieldReceiptLog.shared.recordEphemeral(scan, direction: direction)
        } else {
            _ = ShieldReceiptLog.shared.record(scan, direction: direction)
        }
    }

    // MARK: - On-device

    private func onDeviceReply(text: String, persona: PersonaStarter?) async throws -> String {
        // v0.100.33: no resolved-entry gate before
        // the fallback loader — that gate refused
        // ("brain isn't downloaded") even when a
        // downloaded brain could answer, which is
        // the Watch complaint Glenn kept hitting.
        // loadWithFallback(quietReceipt:) picks the
        // running/downloaded brain silently and
        // only fails when nothing can load.
        let prompt = persona.map {
            LocalBrain.composedPrompt($0.effectivePrompt, personaID: $0.id)
        } ?? LocalBrain.activePrompt
        let key = "\(persona?.id ?? "active")|\(prompt.hashValue)"
        var receipt: String? = nil
        if brain == nil || brainKey != key {
            // v0.94.21: fallback loader, same as call/chat.
            guard let loaded = LocalBrain.loadWithFallback(
                personaID: persona?.id,
                systemPrompt: prompt,
                generationPersonaID: persona?.id,
                quietReceipt: true)
            else {
                Self.breadcrumb("brain-load-failed")
                throw ExchangeFailure(words:
                    "No on-device brain would load just now — open GUS on iPhone and check Settings → On-device models, or switch to Core, then tap Call to retry.")
            }
            brain = loaded.brain
            brainKey = key
            receipt = loaded.receipt
        }
        guard let brain else {
            throw ExchangeFailure(words: "GUS didn't reply to that.")
        }
        PersonaSessionStyle.noteUserTurn(text)
        Self.breadcrumb("brain-respond")
        // 25 s cap: generation that hangs stops and
        // fails loud; wrist retries instead of spinning.
        let reply = await withTaskGroup(of: String?.self) { group in
            group.addTask { await brain.respond(to: text) { _ in } }
            group.addTask {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            if first == nil { brain.stop() }
            return first
        }
        guard let reply else {
            Self.breadcrumb("brain-timeout-25s")
            throw ExchangeFailure(words:
                "The \(ActiveBrain.displayName(ActiveBrain.runningNowEntry())) brain took too long — tap Call on the Watch to retry, or pick Everyday vision on iPhone.")
        }
        PersonaSessionStyle.noteReply(reply)
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        return receipt.map { "\($0) \(trimmed)" } ?? trimmed
    }

    // MARK: - Core

    /// Core answers asynchronously: the job is submitted
    /// with the message's sync identity and the persona
    /// composition (the chat's own transport discipline,
    /// cap included), then sync is polled until the
    /// core-born reply record lands. The wrist waits with
    /// its Thinking label up; a timeout says so in words
    /// rather than spinning forever.
    private func coreReply(
        text: String, persona: PersonaStarter?, userRecord: SyncedChatRecord?
    ) async throws -> String {
        let prompt = persona.map {
            LocalBrain.composedPrompt($0.effectivePrompt, personaID: $0.id)
        } ?? LocalBrain.activePrompt
        guard prompt.utf8.count <= PersonaContextTransport.maxBytes else {
            throw ExchangeFailure(words:
                "The persona context from your phone is over the 16 KB limit for one job — nothing was sent. Trim the persona's prompt or its remembered lines, then try again.")
        }
        let knownBefore = Set(store.allIds)
        let identity = userRecord.map {
            ChatSubmitSync(id: $0.id, deviceId: $0.deviceId, seq: $0.seq,
                           prevId: $0.prevId, ts: $0.ts)
        }
        let result = try await client.chat(
            text: text, images: [], sync: identity, personaContext: prompt)
        guard result.ok else {
            throw ExchangeFailure(words: result.detail)
        }
        // Poll sync for the reply record — a core-born
        // "out" record this phone did not hold before.
        for _ in 0..<60 {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            let sync = try await client.chatSync(
                deviceId: store.deviceId, haveIds: store.allIds, messages: [])
            _ = store.ingest(
                sync.missing.map { SyncedChatRecord(wire: $0) },
                tombstones: (sync.missingTombstones ?? []).map {
                    SyncedChatTombstone(wire: $0)
                },
                reactions: (sync.missingReactions ?? []).map {
                    SyncedChatReaction(wire: $0)
                })
            if let reply = store.ordered.last(where: {
                $0.direction == "out" && !knownBefore.contains($0.id)
            }) {
                return reply.text.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        throw ExchangeFailure(words:
            "Your core is still working on that — the reply will land in the phone chat when it finishes.")
    }
}


extension WatchCommunicatorHandler {
    /// Split a reply into speakable sentences (v0.92.3)
    /// — terminal punctuation ends one; a trailing
    /// fragment still speaks.
    static func sentences(in text: String) -> [String] {
        var out: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if ".!?…".contains(character) {
                let sentence = current.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                if !sentence.isEmpty { out.append(sentence) }
                current = ""
            }
        }
        let tail = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { out.append(tail) }
        return out.isEmpty ? [text] : out
    }

    /// Synthesize each sentence in the persona's Kokoro
    /// voice and transfer it to the wrist in order.
    /// A synthesis failure stops the stream quietly —
    /// the wrist's fallback label tells the truth.
    private func sendKokoroAudio(
        reply: String, voiceID: String, exchangeID: String
    ) async {
        let sentences = Self.sentences(in: reply)
        for (index, sentence) in sentences.enumerated() {
            do {
                let audio = try await KokoroRuntime.shared.synthesize(
                    sentence, voice: voiceID)
                // Never ship a silent file (v0.100.36):
                // Glenn heard bleeps then no words.
                // Near-silent synthesis stops the stream
                // and the wrist's Watch voice speaks the
                // reply instead of playing nothing.
                let synthPeak = audio.samples.map { abs($0) }.max() ?? 0
                guard synthPeak >= 0.01,
                      audio.samples.count > Int(audio.sampleRate * 0.2)
                else {
                    Self.breadcrumb("kokoro-silent peak=\(synthPeak) n=\(audio.samples.count)")
                    return
                }
                let wav = Self.wavData(
                    samples: audio.samples, sampleRate: audio.sampleRate)
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent(
                        "gus-reply-\(exchangeID)-\(index).wav")
                try wav.write(to: url, options: .atomic)
                WatchBridge.shared.transferReplyAudio(
                    fileURL: url, exchangeID: exchangeID,
                    sequence: index, total: sentences.count)
            } catch {
                return
            }
        }
    }

    /// 16-bit PCM mono WAV around Kokoro's float
    /// samples — the plainest container AVAudioPlayer
    /// on the wrist opens without argument.
    static func wavData(samples: [Float], sampleRate: Double) -> Data {
        var data = Data()
        let rate = UInt32(sampleRate)
        let byteCount = UInt32(samples.count * 2)
        func append(_ string: String) { data.append(Data(string.utf8)) }
        func append32(_ value: UInt32) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        func append16(_ value: UInt16) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        append("RIFF"); append32(36 + byteCount); append("WAVE")
        append("fmt "); append32(16); append16(1); append16(1)
        append32(rate); append32(rate * 2); append16(2); append16(16)
        append("data"); append32(byteCount)
        // Peak-normalize (v0.92.16, Glenn: wrist volume
        // at 100% was still low — Kokoro sentences sit
        // well under full scale). Gain brings the peak
        // to 0.95, capped at 2.5x so a near-silent
        // sentence isn't amplified into noise; the
        // crown still turns it down from there.
        let peak = samples.map { abs($0) }.max() ?? 0
        let gain: Float = peak > 0.003 ? min(4, 0.97 / peak) : 1
        for sample in samples {
            let clamped = min(1, max(-1, sample * gain))
            append16(UInt16(bitPattern: Int16(clamped * 32767)))
        }
        return data
    }
}
