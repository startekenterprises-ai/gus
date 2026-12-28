import Foundation
import Security

// GUS panel API client for the unified iOS app (v0.15.0, R4).
//
// Two layers, named honestly — the mistake the retired companion
// made was letting them blur together:
//
//   1. TRANSPORT: the panel's bearer credential. Every panel
//      route sits behind `Authorization: Bearer …`; the phone
//      carries the operator's panel token (from the Mac's
//      ~/.gus/state/panel-token) in the Keychain and reaches the
//      core at its address (the Mac's Tailscale name today; a
//      hosted core later). This credential says "this request
//      may reach the core" — it is not who you are.
//
//   2. IDENTITY: the ONE GUS identity (v0.13.0, R1). The login
//      screen signs in through /api/identity/login; the core
//      keeps the session in its own state dir (the token never
//      leaves the core), and GET /api/identity/session is how
//      this app learns, at launch, that it is still signed in —
//      log in once, stay logged in, exactly like the Mac app.
//
// The client holds none of GUS's vault secrets. Losing the phone
// loses a bearer credential: rotate panel-token on the Mac and
// restart the control plane.

// MARK: - Models (mirror packages/panel/src/types.ts)

struct ActionResult: Decodable { let ok: Bool; let detail: String }

/// GET /api/identity/session — the launch-gate readout. A live
/// `session` means this install is signed in; `provider` is the
/// identity's ACTIVE provider ("local", "local-password", or a
/// hosted seam kind this build cannot use yet).
struct IdentitySessionStatus: Decodable {
    struct Session: Decodable {
        let provider: String
        let createdAt: Double
    }
    let welcomedAt: Double?
    let provider: String
    let session: Session?
    let launchGateEnabled: Bool
}

/// POST /api/identity/login — ok + plain detail; a session rides
/// along on success. A refusal answers 401 with this same shape.
struct IdentityLoginResult: Decodable {
    let ok: Bool
    let detail: String
    let session: IdentitySessionStatus.Session?
}

struct PanelStatus: Decodable {
    let version: String
    let killed: Bool
    /// v0.100.7: device-safe connector presence from
    /// /api/status (labels only, no secrets).
    let settings: Settings?
    struct Settings: Decodable {
        let telegramConfigured: Bool?
        let connectors: Connectors?
        let activity: Activity?
        struct Activity: Decodable { let note: String; let at: Double; let startedAt: Double }
        struct Connectors: Decodable {
            let gmail: Gmail
            /// v0.100.26: Microsoft presence (optional so an
            /// older core still decodes).
            let microsoft: Microsoft?
            let telegramConfigured: Bool?
            struct Microsoft: Decodable {
                let configured: Bool
                let connected: Bool
                let account: String?
            }
            struct Gmail: Decodable {
                let connected: Bool
                let accounts: [Account]
                struct Account: Decodable {
                    let label: String
                    let email: String
                }
            }
        }
    }
}

struct PanelJob: Decodable, Identifiable {
    let id: String
    let kind: String
    let state: String
    let updatedAt: Double
}

/// GET /api/approvals — one parked approval, exactly as the
/// panel's own list serves it (packages/control-plane's
/// approvals()): what job it belongs to, what it wants to
/// do, why it needs the operator, and its two clocks in
/// epoch milliseconds. This is the same record every
/// operator surface reads — the Watch snapshot (v0.27.0)
/// is filled from it, never from a second model.
struct PanelApproval: Decodable, Identifiable {
    let id: String
    let jobId: String
    let summary: String
    let reason: String
    let createdAt: Double
    let expiresAt: Double
}

/// The live-call session state (v0.9.1 protocol, unchanged):
/// phase is "listening" | "thinking" | "speaking" | "ended".
/// sttMode/ttsMode are the call's RESOLVED engines ("local" |
/// "endpoint") after the call-start probe — the app runs its own
/// recognizer when sttMode is "local" and speaks text segments
/// itself when ttsMode is "local".
struct VoiceSessionState: Decodable {
    struct Turn: Decodable, Identifiable {
        let index: Int
        let kind: String
        let detail: String
        let transcript: String?
        let replyText: String?
        let interrupted: Bool
        /// v0.36.0: photo count on a camera turn — the count
        /// crosses, never the image data (the call screen's
        /// own photo entry carries the thumbnail).
        let photos: Int?
        /// v0.37.0: this turn is an ambient Watch observation
        /// — nobody spoke; its replyText, when present, is
        /// the comment GUS spoke about the camera's view.
        let watch: Bool?
        /// v0.63.2/.3: explicit initializer — a `let` with a
        /// default value counts as already initialized, so
        /// the compiler leaves it out of the memberwise init
        /// AND refuses assignment in a custom init (the
        /// v0.63.0–.2 archives failed three ways on this).
        /// The properties therefore carry no defaults; the
        /// nil defaults live here, on the parameters, where
        /// the older 6-argument constructors in CallSession
        /// still find them. Decodable synthesis is
        /// unaffected: init(from:) is still the compiler's,
        /// and missing keys decode as nil for optionals.
        init(index: Int, kind: String, detail: String,
             transcript: String?, replyText: String?,
             interrupted: Bool, photos: Int? = nil,
             watch: Bool? = nil) {
            self.index = index
            self.kind = kind
            self.detail = detail
            self.transcript = transcript
            self.replyText = replyText
            self.interrupted = interrupted
            self.photos = photos
            self.watch = watch
        }
        var id: Int { index }
    }
    let ok: Bool
    let detail: String
    let active: Bool
    let sessionId: String?
    let phase: String?
    let sttMode: String?
    let ttsMode: String?
    let speechNotice: String?
    /// v0.37.0: the call's Watch summary — whether the
    /// camera view is streaming to the core, and which
    /// cameras the app said are live. The frames themselves
    /// never cross in state; this is all a poll ever sees.
    let watch: Watch?
    let turns: [Turn]

    struct Watch: Decodable {
        let on: Bool
        let cameras: [String]
        /// v0.45.0: whether the operator's screen is being
        /// shared into the call. Optional in the decode: a
        /// core older than screen viewing simply doesn't
        /// send it, and the call reads that as not sharing.
        let screen: Bool?
    }
}

/// GET /api/chat/history — the core's chat transcript (v0.6):
/// "in" is the operator's submitted text, "out" is what the
/// host delivered back (egress-screened before it was
/// recorded). Oldest first; the durable source is chat.jsonl
/// in the core's state. The jobs array rides along in the
/// response and is not decoded here — the Activity tab reads
/// jobs from /api/jobs.
struct PanelChatHistory: Decodable {
    struct Message: Decodable {
        let ts: Double
        let direction: String
        let text: String
    }
    let conversationId: String
    let messages: [Message]
}

/// One synced chat record (v0.26.0) — the wire shape of
/// chat-history sync, mirroring @gus/shared's
/// SyncedChatMessage: born with a UUID, the creating device's
/// ID, a per-device sequence, and a causal pointer (prevId);
/// ts is display-only. Photos ride as a count, never data.
struct ChatSyncMessage: Decodable {
    let id: String
    let deviceId: String
    let seq: Int
    let prevId: String?
    let ts: Double
    let direction: String
    let text: String
    let photos: Int?

    /// The JSON body shape for a push — prevId written
    /// explicitly (null at genesis), as the wire contract
    /// names it on every record.
    var wireDictionary: [String: Any] {
        var d: [String: Any] = [
            "id": id, "deviceId": deviceId, "seq": seq, "ts": ts,
            "direction": direction, "text": text,
        ]
        if let prevId {
            d["prevId"] = prevId
        } else {
            d["prevId"] = NSNull()
        }
        if let photos {
            d["photos"] = photos
        }
        return d
    }
}

/// One synced tombstone (v0.34.0) — the wire shape of a
/// deletion, mirroring @gus/shared's SyncedChatTombstone:
/// the same identity discipline as a message (UUID, device,
/// sequence, causal pointer) plus the target it kills. It
/// carries no content.
struct ChatSyncTombstone: Decodable {
    let id: String
    let deviceId: String
    let seq: Int
    let prevId: String?
    let ts: Double
    let targetId: String

    /// The JSON body shape for a push — the kind
    /// discriminant rides along, as the wire contract names
    /// it on every tombstone.
    var wireDictionary: [String: Any] {
        var d: [String: Any] = [
            "kind": "tombstone",
            "id": id, "deviceId": deviceId, "seq": seq, "ts": ts,
            "targetId": targetId,
        ]
        if let prevId {
            d["prevId"] = prevId
        } else {
            d["prevId"] = NSNull()
        }
        return d
    }
}

/// One synced reaction (v0.91.4) — the wire shape of a
/// message grade, mirroring @gus/shared's
/// SyncedChatReaction: the same identity discipline plus
/// the target and one emote from the closed vocabulary
/// ("" = cleared). The standing reaction per message is
/// the latest such record.
struct ChatSyncReaction: Decodable {
    let id: String
    let deviceId: String
    let seq: Int
    let prevId: String?
    let ts: Double
    let targetId: String
    let reaction: String

    var wireDictionary: [String: Any] {
        var d: [String: Any] = [
            "kind": "reaction",
            "id": id, "deviceId": deviceId, "seq": seq, "ts": ts,
            "targetId": targetId, "reaction": reaction,
        ]
        if let prevId {
            d["prevId"] = prevId
        } else {
            d["prevId"] = NSNull()
        }
        return d
    }
}

/// POST /api/chat/sync — one exchange's answer: the records
/// the caller lacks, and the caller's IDs the core still
/// wants (sent in a follow-up exchange).
struct ChatSyncResponse: Decodable {
    let deviceId: String
    let missing: [ChatSyncMessage]
    /// v0.34.0: tombstones this phone lacks. Optional in the
    /// decode: a core older than the privacy pack sends
    /// none, and its absence means no deletions to apply —
    /// never a decode failure.
    let missingTombstones: [ChatSyncTombstone]?
    /// v0.91.4: reaction records this phone lacks. Optional
    /// in the decode, like missingTombstones: an older core
    /// sends none, and absence means no grades to apply.
    let missingReactions: [ChatSyncReaction]?
    let wantIds: [String]
    let conflicts: Int
}

/// The sync identity a live chat submission carries (v0.26.0)
/// — minted by the creating device (this phone, in
/// ChatHistoryStore) so the core records the message under
/// its birth identity instead of minting its own.
struct ChatSubmitSync {
    let id: String
    let deviceId: String
    let seq: Int
    let prevId: String?
    let ts: Double

    var wireDictionary: [String: Any] {
        var d: [String: Any] = [
            "id": id, "deviceId": deviceId, "seq": seq, "ts": ts,
        ]
        if let prevId {
            d["prevId"] = prevId
        } else {
            d["prevId"] = NSNull()
        }
        return d
    }
}

/// One spoken segment of a reply, in seq order: either audio
/// (audioBase64 + its content type) or — in built-in TTS mode —
/// a `text` the app speaks with its own synthesizer. ok with no
/// seq means nothing is ready yet.
struct VoiceAudioSegment: Decodable {
    let ok: Bool
    let detail: String
    let seq: Int?
    let audioBase64: String?
    let audioContentType: String?
    let text: String?
}

// MARK: - Settings (core address in defaults, token in Keychain)

enum GUSSettings {
    private static let urlKey = "gus.core.baseURL"

    /// Empty until the operator connects the phone to their core
    /// — there is no meaningful default address on a phone.
    static var baseURLString: String {
        get { UserDefaults.standard.string(forKey: urlKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: urlKey) }
    }

    static var baseURL: URL? {
        let s = baseURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : URL(string: s)
    }

    static var isConfigured: Bool { baseURL != nil && !token.isEmpty }

    static var token: String {
        get { Keychain.read("gus.core.token") ?? "" }
        set { Keychain.write("gus.core.token", newValue) }
    }
}

enum Keychain {
    static func read(_ key: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ key: String, _ value: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
        ]
        SecItemDelete(base as CFDictionary)
        guard !value.isEmpty else { return }
        var attrs = base
        attrs[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(attrs as CFDictionary, nil)
    }
}

// MARK: - Client

actor GUSClient {
    static let shared = GUSClient()

    enum ClientError: Error, LocalizedError {
        case notConfigured
        case http(Int, String)

        /// The error body's JSON object, when the body is
        /// the core's JSON answer shape at all (v0.50.1).
        private var bodyObject: [String: Any]? {
            guard case .http(_, let body) = self,
                  let data = body.data(using: .utf8),
                  let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            else { return nil }
            return object
        }

        /// The body's plain-words detail, when it carries
        /// one (v0.50.1): the core words every refusal in
        /// its `detail` field, so THAT is what the operator
        /// should read — never the raw body. Through
        /// v0.50.0 the description below interpolated the
        /// whole body, and a start refusal's JSON (session
        /// ids and all) landed on the call screen verbatim
        /// (field report, 2026-11-28).
        var bodyDetail: String? {
            guard let detail = bodyObject?["detail"] as? String,
                  !detail.isEmpty else { return nil }
            return detail
        }

        /// The live session's id when this error is the
        /// core's already-in-progress start refusal
        /// (v0.50.1): the refusal's body IS the live
        /// session's state — ok:false, active:true, and the
        /// session's id — so the call layer can offer to end
        /// that call and retry (CallSession's stuck-call
        /// recovery). Nil for every other error.
        var alreadyInProgressSessionId: String? {
            guard let object = bodyObject,
                  object["ok"] as? Bool == false,
                  object["active"] as? Bool == true,
                  let id = object["sessionId"] as? String,
                  !id.isEmpty else { return nil }
            return id
        }

        var errorDescription: String? {
            switch self {
            case .notConfigured: return "Connect this iPhone to your GUS core first (Settings, behind Chat's top-left menu)."
            case .http: return bodyDetail ?? "GUS on your Mac answered with an error — try again."
            }
        }
    }

    private func url(_ path: String, query: [String: String] = [:]) throws -> URL {
        guard let base = GUSSettings.baseURL, !GUSSettings.token.isEmpty else {
            throw ClientError.notConfigured
        }
        guard var comps = URLComponents(url: base, resolvingAgainstBaseURL: false) else {
            throw ClientError.notConfigured
        }
        let basePath = comps.path.hasSuffix("/") ? String(comps.path.dropLast()) : comps.path
        comps.path = basePath + path
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps.url else { throw ClientError.notConfigured }
        return url
    }

    /// One request; returns the body + status without throwing
    /// on HTTP errors, for the routes whose refusal IS the
    /// answer's shape (login). Everything else uses request().
    private func requestRaw(
        _ path: String,
        method: String = "GET",
        query: [String: String] = [:],
        jsonBody: [String: Any]? = nil,
        rawBody: Data? = nil,
        contentType: String? = nil
    ) async throws -> (Data, Int) {
        var req = URLRequest(url: try url(path, query: query))
        req.httpMethod = method
        // The panel's documented auth: Authorization: Bearer <token>.
        req.setValue("Bearer \(GUSSettings.token)", forHTTPHeaderField: "authorization")
        if let jsonBody {
            req.setValue("application/json", forHTTPHeaderField: "content-type")
            req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
        } else if let rawBody {
            if let contentType { req.setValue(contentType, forHTTPHeaderField: "content-type") }
            req.httpBody = rawBody
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        return (data, (resp as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private func request(
        _ path: String,
        method: String = "GET",
        query: [String: String] = [:],
        jsonBody: [String: Any]? = nil,
        rawBody: Data? = nil,
        contentType: String? = nil
    ) async throws -> Data {
        let (data, status) = try await requestRaw(
            path, method: method, query: query,
            jsonBody: jsonBody, rawBody: rawBody, contentType: contentType)
        guard (200..<300).contains(status) else {
            throw ClientError.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, _ data: Data) throws -> T {
        try JSONDecoder().decode(type, from: data)
    }

    // MARK: Identity (R1 — the same account as the Mac app)

    func identitySession() async throws -> IdentitySessionStatus {
        try decode(IdentitySessionStatus.self, await request("/api/identity/session"))
    }

    /// Sign-in answers 200 (signed in) or 401 (refused, with the
    /// reason in the same shape) — decode either way; a transport
    /// or HTTP failure above those is still an error.
    func login(username: String, password: String) async throws -> IdentityLoginResult {
        let (data, status) = try await requestRaw(
            "/api/identity/login", method: "POST",
            jsonBody: ["username": username, "password": password])
        guard status == 200 || status == 401 else {
            throw ClientError.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        return try decode(IdentityLoginResult.self, data)
    }

    @discardableResult
    func logout() async throws -> ActionResult {
        try decode(ActionResult.self, await request("/api/identity/logout", method: "POST"))
    }

    // MARK: Status + jobs (the Activity tab's scaffold feed)

    func status() async throws -> PanelStatus {
        try decode(PanelStatus.self, await request("/api/status"))
    }

    func jobs() async throws -> [PanelJob] {
        try decode([PanelJob].self, await request("/api/jobs"))
    }

    // MARK: Approvals (the panel's list + resolution)

    func approvals() async throws -> [PanelApproval] {
        try decode([PanelApproval].self, await request("/api/approvals"))
    }

    /// POST /api/approvals/<id>/approve|deny — the panel's
    /// own resolution route: the core re-validates everything
    /// (the approval must still be pending; the kill switch
    /// and expiry bind), so a stale id resolves nothing. The
    /// route answers 200 when the resolution landed and 409
    /// when it refused, with the SAME ActionResult body both
    /// ways — the refusal's detail ("not pending", "kill
    /// switch on") is the answer the operator must see, so
    /// both statuses decode instead of the refusal throwing.
    func resolveApproval(id: String, approve: Bool) async throws -> ActionResult {
        let escaped = id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id
        let (data, status) = try await requestRaw(
            "/api/approvals/\(escaped)/\(approve ? "approve" : "deny")", method: "POST")
        guard status == 200 || status == 409 else {
            throw ClientError.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        return try decode(ActionResult.self, data)
    }

    // MARK: Chat (the panel's Chat channel, v0.6)

    /// Submit one typed chat message to the core. The reply
    /// is NOT in this response: the core's chat channel is
    /// asynchronous — the message goes through the same scan,
    /// job pipeline, and receipts as any channel message, and
    /// the answer lands in chatHistory() as an "out" message.
    /// A refusal (empty, or over the 8,000-character limit)
    /// answers 400 with this same shape — decode either way.
    ///
    /// v0.24.0: `images` carries the message's photos (JPEG
    /// data, downscaled and re-encoded by the chat view at
    /// attach time). They ride the same POST as base64 and the
    /// core presents them to its brain as image input; the
    /// core's transcript records only the count. A photo-only
    /// message (empty text) is a valid submission.
    /// v0.40.0: `personaContext` is the phone's composed
    /// persona prompt for this job (LocalBrain.activePrompt,
    /// via PersonaContextTransport — already cap-checked by
    /// the caller, refused there in words when over). The
    /// core frames it as the job's persona layer; it is never
    /// recorded with the transcript there.
    func chat(text: String, images: [Data] = [], sync: ChatSubmitSync? = nil, personaContext: String? = nil) async throws -> ActionResult {
        var body: [String: Any] = ["text": text]
        if !images.isEmpty {
            body["images"] = images.map {
                ["mediaType": "image/jpeg", "data": $0.base64EncodedString()]
            }
        }
        if let sync {
            body["sync"] = sync.wireDictionary
        }
        if let personaContext {
            body["personaContext"] = personaContext
        }
        let (data, status) = try await requestRaw(
            "/api/chat", method: "POST", jsonBody: body)
        guard status == 200 || status == 400 else {
            throw ClientError.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        return try decode(ActionResult.self, data)
    }

    /// One chat-history sync exchange (v0.26.0): name the
    /// record IDs this phone holds, optionally push records
    /// the core wants; the answer carries the records this
    /// phone lacks plus the IDs the core still wants. Pushed
    /// records are HISTORY on the core — recorded verbatim,
    /// never emitted as channel events (they were answered,
    /// or deliberately never dispatched, where they were
    /// born). Live dispatch is chat() above, never this.
    ///
    /// v0.34.0: `tombstones` pushes deletions the same way —
    /// the core applies them before filing anything else in
    /// the exchange, and its answer's missingTombstones are
    /// the deletions this phone has not applied yet.
    func chatSync(deviceId: String, haveIds: [String], messages: [ChatSyncMessage], tombstones: [ChatSyncTombstone] = [], reactions: [ChatSyncReaction] = []) async throws -> ChatSyncResponse {
        var body: [String: Any] = ["deviceId": deviceId, "haveIds": haveIds]
        if !messages.isEmpty {
            body["messages"] = messages.map { $0.wireDictionary }
        }
        if !tombstones.isEmpty {
            body["tombstones"] = tombstones.map { $0.wireDictionary }
        }
        // v0.91.4: grades push the same way — history on the
        // core, never a channel event.
        if !reactions.isEmpty {
            body["reactions"] = reactions.map { $0.wireDictionary }
        }
        return try decode(ChatSyncResponse.self, await request("/api/chat/sync", method: "POST", jsonBody: body))
    }

    func chatHistory() async throws -> PanelChatHistory {
        try decode(PanelChatHistory.self, await request("/api/chat/history"))
    }

    // MARK: The live call (voice session protocol, v0.9.1)

    /// v0.40.0: the call's opening persona context rides the
    /// start body (the phone's composed persona prompt, via
    /// PersonaContextTransport). The session holds it in
    /// memory only and carries it on every turn. Absent
    /// (nil) the post is body-less, exactly as before.
    /// v0.84.0: incognito rides the same body — true tells
    /// the core this call's turns are never recorded into
    /// the chat transcript (a normal Core call's turns are,
    /// core-side, as they settle). Only true is sent; a
    /// normal call's body is unchanged in shape.
    func voiceSessionStart(personaContext: String? = nil,
                           incognito: Bool = false,
                           dogCompanion: Bool = false) async throws -> VoiceSessionState {
        var body: [String: Any] = [:]
        if let personaContext {
            body["personaContext"] = personaContext
        }
        if incognito {
            body["incognito"] = true
        }
        // v0.91.6: a Dog Companion session says so — the
        // core exempts it from the auto hang-up clocks.
        // Only true is sent, the incognito rule.
        if dogCompanion {
            body["dogCompanion"] = true
        }
        if !body.isEmpty {
            return try decode(VoiceSessionState.self, await request(
                "/api/voice/session/start", method: "POST",
                jsonBody: body))
        }
        return try decode(VoiceSessionState.self, await request("/api/voice/session/start", method: "POST"))
    }

    /// A persona-context update for a live call (v0.40.0):
    /// the phone posts its newly composed prompt when it
    /// changes mid-session (a persona switch, a memory
    /// write); the session applies it to subsequent turns
    /// only. A nil context clears the session's held one.
    /// The route answers 409 with the refusal's own words
    /// (an over-cap update keeps the context the call already
    /// had) — decoded either way, like chat().
    @discardableResult
    func voiceSessionContext(sessionId: String, personaContext: String?) async throws -> ActionResult {
        var body: [String: Any] = ["sessionId": sessionId]
        if let personaContext {
            body["personaContext"] = personaContext
        }
        let (data, status) = try await requestRaw(
            "/api/voice/session/context", method: "POST", jsonBody: body)
        guard status == 200 || status == 409 else {
            throw ClientError.http(status, String(data: data, encoding: .utf8) ?? "")
        }
        return try decode(ActionResult.self, data)
    }

    func voiceSessionState(sessionId: String) async throws -> VoiceSessionState {
        try decode(VoiceSessionState.self, await request("/api/voice/session/state", query: ["session": sessionId]))
    }

    func voiceSessionNextAudio(sessionId: String, afterSeq: Int) async throws -> VoiceAudioSegment {
        try decode(VoiceAudioSegment.self, await request(
            "/api/voice/session/next-audio",
            query: ["session": sessionId, "after": String(afterSeq)]))
    }

    /// A final transcript from this phone's own recognizer, for
    /// calls whose resolved STT mode is "local" — it takes the
    /// identical session turn a transcribed utterance takes.
    ///
    /// v0.36.0: `images` carries an in-call camera photo
    /// (JPEG data, downscaled and re-encoded by the same
    /// transport treatment a chat photo gets). It rides the
    /// same POST as base64 and takes the same session turn;
    /// the core presents it to its brain as image input and
    /// its turn record keeps only the count. A photo-only
    /// post (empty text) is a valid turn.
    @discardableResult
    func voiceSessionTranscript(sessionId: String, text: String, images: [Data] = []) async throws -> ActionResult {
        var body: [String: Any] = ["sessionId": sessionId, "text": text]
        if !images.isEmpty {
            body["images"] = images.map {
                ["mediaType": "image/jpeg", "data": $0.base64EncodedString()]
            }
        }
        return try decode(ActionResult.self, await request(
            "/api/voice/session/transcript", method: "POST",
            jsonBody: body))
    }

    /// Watch mode (v0.37.0): the per-call camera toggle.
    /// Turning it on names the cameras about to stream (the
    /// app's mode); turning it off drops the frames the core
    /// holds — the eyes close and nothing of them remains.
    /// The toggle carries no image data.
    @discardableResult
    func voiceSessionWatch(sessionId: String, on: Bool, cameras: [String]) async throws -> ActionResult {
        try decode(ActionResult.self, await request(
            "/api/voice/session/watch", method: "POST",
            jsonBody: ["sessionId": sessionId, "on": on, "cameras": cameras]))
    }

    /// One Watch frame (v0.37.0): one camera's latest view —
    /// a small JPEG (long edge ≤768, q0.4, encoded by
    /// WatchFrameEncoder), its perceptual hash, and whether
    /// it is a turn refresh (the fresh grab taken as the
    /// operator finished a turn: it updates the session's
    /// eyes but never starts an ambient observation of its
    /// own). The core holds frames in memory only.
    @discardableResult
    func voiceSessionWatchFrame(sessionId: String, camera: String, image: Data, hash: String, turnRefresh: Bool) async throws -> ActionResult {
        try decode(ActionResult.self, await request(
            "/api/voice/session/watch-frame", method: "POST",
            jsonBody: [
                "sessionId": sessionId,
                "camera": camera,
                "image": ["mediaType": "image/jpeg", "data": image.base64EncodedString()],
                "hash": hash,
                "turnRefresh": turnRefresh,
            ]))
    }

    /// Screen sharing (v0.45.0): the app's word that the
    /// operator's ReplayKit broadcast started or stopped.
    /// The broadcast extension posts the frames themselves
    /// to the watch-frame route (camera "screen"); this
    /// route carries no image data — it is how the core
    /// learns sharing ENDED, because the extension process
    /// is torn down as the broadcast finishes and its own
    /// goodbye can't be relied on. Turning it off drops
    /// the screen frame the core holds.
    @discardableResult
    func voiceSessionScreenShare(sessionId: String, on: Bool) async throws -> ActionResult {
        try decode(ActionResult.self, await request(
            "/api/voice/session/screen-share", method: "POST",
            jsonBody: ["sessionId": sessionId, "on": on]))
    }

    /// A raw PCM16 audio chunk, for calls whose resolved STT
    /// mode is "endpoint" — the session id rides the query
    /// string; the body is the breath, not a document.
    @discardableResult
    func voiceSessionAudio(sessionId: String, chunk: Data) async throws -> ActionResult {
        try decode(ActionResult.self, await request(
            "/api/voice/session/audio", method: "POST",
            query: ["session": sessionId], rawBody: chunk, contentType: "audio/pcm"))
    }

    /// Barge-in: cut the reply's speech. Deliberately NOT a
    /// stop — a running job keeps running; only the talking ends.
    @discardableResult
    func voiceSessionInterrupt(sessionId: String) async throws -> ActionResult {
        try decode(ActionResult.self, await request(
            "/api/voice/session/interrupt", method: "POST",
            jsonBody: ["sessionId": sessionId]))
    }

    @discardableResult
    func voiceSessionEnd(sessionId: String) async throws -> ActionResult {
        try decode(ActionResult.self, await request(
            "/api/voice/session/end", method: "POST",
            jsonBody: ["sessionId": sessionId]))
    }
}
