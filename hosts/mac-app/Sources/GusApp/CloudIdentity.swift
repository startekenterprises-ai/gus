import AppKit
import SwiftUI

/// Cloud account (Google) on the Mac — v0.100.40 prep.
///
/// The honest shape of this build: the StarTek identity
/// service at id.startekenterprises.com serves a live web
/// Google login, and the iPhone signs in against the same
/// account. This Mac app cannot yet complete that sign-in
/// in-app: the service has no app-redirect callback for the
/// Mac bundle, so an ASWebAuthenticationSession would open a
/// page that never hands a session back, and the iOS OAuth
/// client's reversed-scheme redirect belongs to the iOS
/// bundle, not this one. Faking either would strand the
/// operator on a spinner or, worse, imply a linked session
/// that does not exist.
///
/// So "Continue with Google" here does the one real thing
/// available without a backend change: it opens the live
/// login page in the default browser (NSWorkspace, the same
/// browser-handoff pattern the Gmail connect flow uses).
/// Signing in there signs in the web — it does NOT link a
/// session to this Mac app, does NOT lift the local launch
/// gate, and changes no local provider. Mac session linking
/// is the next step, and the copy below says exactly that.
///
/// Family check-ins (v0.100.42) get the same surface
/// here as on iPhone — Settings → Cloud account →
/// Family check-ins, with Refresh — but the honest Mac
/// state: this Mac holds no cloud session/JWT, so it
/// cannot fetch check-ins yet and says so instead of
/// showing an empty list. The daughter sees Mom's
/// check-ins on iPhone (or web) signed in as the family
/// account (customer_admin) until Mac session linking
/// lands; Refresh re-reads the local link state.
///
/// Status is read-only and paste-free: if a future linking
/// step stores the account's non-secret display fields
/// locally (email / display name / role / tenant), they show
/// here; until then the pane says "not linked" and leaves
/// role and tenant blank rather than inventing them. No
/// credential of any kind is read, stored, or shown by this
/// file, and no synthetic/demo account is ever presented as
/// the operator's own.
enum CloudIdentity {
    /// The live web login. The /login page is the entry the
    /// service itself offers a browser; the app never builds
    /// its own OAuth URL and never embeds an OAuth client id.
    static let loginURLString = "https://id.startekenterprises.com/login"

    /// Open the login page in the default browser. Returns
    /// false when the browser could not be opened, so the
    /// caller can say so instead of implying a sign-in
    /// started.
    @discardableResult
    static func openGoogleLogin() -> Bool {
        guard let url = URL(string: loginURLString) else { return false }
        return NSWorkspace.shared.open(url)
    }
}

/// The locally stored cloud-account display fields, if a
/// linking step has written them. Every field is optional
/// and blank reads as absent — an empty string on file must
/// never render as a linked account.
struct CloudIdentityStatus {
    var email: String?
    var displayName: String?
    var role: String?
    var tenant: String?

    /// Linked means an account identity is actually on file
    /// for this Mac. Role or tenant alone never implies it.
    var isLinked: Bool { email != nil }

    var headline: String {
        guard isLinked else { return "Not linked on this Mac yet" }
        if let displayName, let email {
            return "Linked on this Mac: \(displayName) (\(email))"
        }
        return "Linked on this Mac: \(email ?? "")"
    }
}

enum CloudIdentityStore {
    // Display fields only, under the app's usual gus.* key
    // shape. There is deliberately no credential key here:
    // when Mac session linking lands, any session material
    // belongs in the Keychain/vault, never in UserDefaults.
    static let emailKey = "gus.cloudIdentity.email"
    static let displayNameKey = "gus.cloudIdentity.displayName"
    static let roleKey = "gus.cloudIdentity.role"
    static let tenantKey = "gus.cloudIdentity.tenant"

    static func load(defaults: UserDefaults = .standard) -> CloudIdentityStatus {
        CloudIdentityStatus(
            email: cleaned(defaults.string(forKey: emailKey)),
            displayName: cleaned(defaults.string(forKey: displayNameKey)),
            role: cleaned(defaults.string(forKey: roleKey)),
            tenant: cleaned(defaults.string(forKey: tenantKey))
        )
    }

    private static func cleaned(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// The shared cloud-account block: the login screen shows it
/// compact, Settings → Devices & identity shows it in full,
/// and both use these exact words so the two surfaces can
/// never disagree about what Google sign-in does on a Mac
/// today. "Check again" is the paste-free status check — it
/// re-reads the locally stored display fields and nothing
/// else; it cannot see the browser's web session and does
/// not pretend to.
struct CloudIdentityStatusView: View {
    let compact: Bool
    @State private var status = CloudIdentityStore.load()
    @State private var note: String?

    var body: some View {
        VStack(alignment: compact ? .center : .leading, spacing: 6) {
            if !compact {
                Text("Cloud account (Google)")
                    .fontWeight(.semibold)
            }
            Text(status.headline)
                .font(.callout)
                .foregroundColor(status.isLinked ? .primary : .secondary)
                .multilineTextAlignment(compact ? .center : .leading)
            if compact {
                Text("Role: \(status.role ?? "— not known on this Mac yet") · Tenant: \(status.tenant ?? "— not known on this Mac yet")")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                SettingsRow(title: "Email",
                            value: status.email ?? "— not known on this Mac yet")
                SettingsRow(title: "Role",
                            value: status.role ?? "— not known on this Mac yet")
                SettingsRow(title: "Tenant",
                            value: status.tenant ?? "— not known on this Mac yet")
            }
            Text("Continue with Google opens id.startekenterprises.com/login in your browser — sign in on web/iPhone with the same Google account. That web sign-in does not yet link a session to this Mac app; Mac session linking is next, so role and tenant stay blank here until this Mac itself is linked. Nothing to paste, and no synthetic/demo account is shown as yours.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(compact ? .center : .leading)
                .frame(maxWidth: compact ? 430 : .infinity,
                       alignment: compact ? .center : .leading)
            HStack(spacing: 10) {
                Button {
                    if CloudIdentity.openGoogleLogin() {
                        note = "Opened id.startekenterprises.com/login in your browser. After signing in there, come back here — this Mac still opens with Continue on this Mac or your local password until Mac session linking lands."
                    } else {
                        note = "Could not open your browser to id.startekenterprises.com/login. Nothing was changed — Continue on this Mac still works."
                    }
                } label: {
                    Text("Continue with Google")
                        .frame(maxWidth: compact ? 280 : 220)
                }
                .buttonStyle(.bordered)
                .help("Opens the live Google login at id.startekenterprises.com in your browser. It signs in the web; linking that session to this Mac app is the next step.")
                Button("Check again") {
                    status = CloudIdentityStore.load()
                    note = status.isLinked
                        ? "A cloud account is on file for this Mac (shown above)."
                        : "Still not linked on this Mac — the browser's web sign-in is separate, and Mac session linking is next. Nothing to paste."
                }
                .buttonStyle(.plain)
                .foregroundColor(.accentColor)
                .font(.callout)
                .help("Re-reads the cloud account stored on this Mac. Paste-free: it asks for no code and cannot see your browser's session.")
            }
            if !compact {
                Divider()
                HStack(spacing: 10) {
                    Text("Family check-ins")
                        .fontWeight(.semibold)
                    Spacer()
                    Button("Refresh") {
                        status = CloudIdentityStore.load()
                        note = status.isLinked
                            ? "A cloud account is on file for this Mac, but no cloud session is linked yet, so family check-ins still can't load here. On iPhone, Settings, Cloud account, Family check-ins shows them for the family account (customer_admin)."
                            : "Still not linked on this Mac, so family check-ins can't load here yet. On iPhone, Settings, Cloud account, Family check-ins shows them for the family account (customer_admin). Nothing to paste."
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.accentColor)
                    .font(.callout)
                    .help("Re-checks whether this Mac is linked to the cloud account. Family check-ins load here once Mac session linking lands.")
                }
                Text("Mom's Caretaker check-ins post to the family cloud from her iPad when it is signed in with Google, and the family account (customer_admin) sees them under Family check-ins. This Mac is not linked to that account yet — no cloud session on this Mac — so the list can't load here; use iPhone or the web signed in as the family account. Synthetic/demo check-ins only — no real health data.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if !compact {
                MacCloudChatView()
                ConnectBoardKeysView()
            }
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(compact ? .center : .leading)
                    .frame(maxWidth: compact ? 430 : .infinity,
                           alignment: compact ? .center : .leading)
            }
        }
        .onAppear { status = CloudIdentityStore.load() }
    }
}

/// Mac device-code linking + cloud chat history (v0.100.43).
/// Start: POST /auth/device/start, show userCode, human
/// approves at id.startekenterprises.com/device signed in
/// with Google; poll claims device credential ONCE into
/// Keychain (never UserDefaults). Chat: tenant+user scoped
/// history from /api/chat/* — text-first, brain stays on
/// this Mac, local-only chats never upload.
enum MacCloudLink {
    static let base = "https://id.startekenterprises.com"
    static let deviceIdKey = "gus.cloudIdentity.deviceId"
    static let credentialKeychain = "gus.cloudIdentity.deviceCredential"
    static let jwtKeychain = "gus.cloudIdentity.jwt"

    static func post(_ path: String, _ body: [String: Any],
                     jwt: String? = nil) async -> [String: Any]? {
        guard let url = URL(string: base + path),
              let data = try? JSONSerialization.data(withJSONObject: body)
        else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        if let jwt { req.setValue("Bearer " + jwt, forHTTPHeaderField: "authorization") }
        req.httpBody = data
        guard let (out, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any]
        else { return nil }
        return obj
    }

    static func get(_ path: String, jwt: String) async -> [String: Any]? {
        guard let url = URL(string: base + path) else { return nil }
        var req = URLRequest(url: url)
        req.setValue("Bearer " + jwt, forHTTPHeaderField: "authorization")
        guard let (out, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let obj = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any]
        else { return nil }
        return obj
    }

    static func freshJWT() async -> String? {
        if let jwt = MacBoardKeychain.read(jwtKeychain), !jwt.isEmpty,
           await get("/api/me", jwt: jwt) != nil { return jwt }
        guard let deviceId = UserDefaults.standard.string(forKey: deviceIdKey),
              let credential = MacBoardKeychain.read(credentialKeychain),
              !credential.isEmpty,
              let reply = await post("/auth/refresh",
                  ["deviceId": deviceId, "deviceCredential": credential]),
              let jwt = reply["jwt"] as? String
        else { return nil }
        MacBoardKeychain.write(jwtKeychain, jwt)
        return jwt
    }

    static func storeClaim(_ reply: [String: Any]) {
        if let deviceId = reply["deviceId"] as? String {
            UserDefaults.standard.set(deviceId, forKey: deviceIdKey)
        }
        if let credential = reply["deviceCredential"] as? String {
            MacBoardKeychain.write(credentialKeychain, credential)
        }
        if let jwt = reply["jwt"] as? String {
            MacBoardKeychain.write(jwtKeychain, jwt)
        }
        let defaults = UserDefaults.standard
        defaults.set("Linked Google account", forKey: CloudIdentityStore.emailKey)
        if let role = reply["role"] as? String {
            defaults.set(role, forKey: CloudIdentityStore.roleKey)
        }
        if let tenant = reply["tenantId"] as? String {
            defaults.set(tenant, forKey: CloudIdentityStore.tenantKey)
        }
    }
}

struct MacCloudChatView: View {
    @State private var userCode: String?
    @State private var note: String?
    @State private var lines: [String] = []
    @State private var draft = ""
    @State private var conversationId: String?
    @State private var linking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("Link this Mac + cloud chat history")
                .fontWeight(.semibold)
            Text("One Google login everywhere. Link this Mac with a short code (approve at id.startekenterprises.com/device), then chat history syncs phone/Mac/web — text-first, photo thumbnails only, 5MB cap per space. Brain stays on this Mac; local-only chats never upload.")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 10) {
                Button(linking ? "Waiting for approval…" : "Link this Mac") {
                    Task { await link() }
                }
                .disabled(linking)
                Button("Load cloud chat") { Task { await loadChat() } }
            }
            if let userCode {
                Text("Enter this code at id.startekenterprises.com/device: \(userCode)")
                    .font(.title3).fontWeight(.bold)
            }
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line).font(.callout)
            }
            HStack(spacing: 8) {
                TextField("Message to cloud history", text: $draft)
                Button("Send") { Task { await send() } }
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let note {
                Text(note).font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func link() async {
        linking = true
        defer { linking = false }
        guard let start = await MacCloudLink.post("/auth/device/start",
                ["deviceName": Host.current().localizedName ?? "Mac"]),
              let deviceCode = start["deviceCode"] as? String,
              let code = start["userCode"] as? String
        else { note = "Could not start linking — check connection."; return }
        userCode = code
        note = "Approve the code in your browser (same Google account). Waiting…"
        for _ in 0..<100 {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let reply = await MacCloudLink.post("/auth/device/poll",
                    ["deviceCode": deviceCode]) else {
                note = "Code expired or refused — tap Link this Mac again."
                userCode = nil
                return
            }
            if reply["status"] as? String == "approved" {
                MacCloudLink.storeClaim(reply)
                userCode = nil
                note = "This Mac is linked. Role: \(reply["role"] as? String ?? "?"). Load cloud chat below."
                await loadChat()
                return
            }
        }
        note = "Code expired — tap Link this Mac again."
        userCode = nil
    }

    private func loadChat() async {
        guard let jwt = await MacCloudLink.freshJWT() else {
            note = "Not linked yet — link this Mac first."
            return
        }
        guard let reply = await MacCloudLink.get("/api/chat/conversations", jwt: jwt),
              let convs = reply["conversations"] as? [[String: Any]]
        else { note = "Could not load cloud chat."; return }
        guard let first = convs.first, let id = first["id"] as? String else {
            lines = []
            note = "No cloud conversations yet — send a message below to start one."
            return
        }
        conversationId = id
        guard let msgs = await MacCloudLink.get(
                "/api/chat/conversations/\(id)/messages", jwt: jwt),
              let rows = msgs["messages"] as? [[String: Any]]
        else { note = "Could not load messages."; return }
        lines = rows.map { "\($0["role"] as? String ?? "?"): \($0["text"] as? String ?? "")" }
        note = "\(first["title"] as? String ?? "Conversation") · \(lines.count) messages · storage \(reply["storageBytes"] as? Int ?? 0) bytes"
    }

    private func send() async {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, let jwt = await MacCloudLink.freshJWT() else {
            note = "Not linked yet — link this Mac first."
            return
        }
        if conversationId == nil {
            let created = await MacCloudLink.post("/api/chat/conversations",
                ["title": "Mac chat"], jwt: jwt)
            conversationId = created?["id"] as? String
        }
        guard let id = conversationId else { note = "Could not create conversation."; return }
        let reply = await MacCloudLink.post(
            "/api/chat/conversations/\(id)/messages",
            ["role": "user", "text": text,
             "clientId": "mac-" + UUID().uuidString], jwt: jwt)
        if reply != nil {
            draft = ""
            await loadChat()
        } else {
            note = "Send refused — storage cap or connection. Nothing faked."
        }
    }
}

/// Crew Pair redeem + Keys & connections health (v0.100.46).
/// One paste, no babysitting: mint in Portal -> Agents &
/// Access, paste here within 15 minutes, the scoped key
/// lands in the core vault and is never shown back. Keys
/// health lists presence/dates only — never values — with a
/// refresh FYI 30 days before expiry, yearly otherwise
/// (succession-friendly: long-
/// lived keys, refresh when reminded, nothing breaks if a
/// reminder is missed). Renew = mint a fresh invite and
/// paste again; revoke lives in Portal -> Agents & Access.
struct ConnectBoardKeysView: View {
    @State private var paste = ""
    @State private var note: String?
    @State private var busy = false
    @State private var entries: [KeyHealthEntry] = []
    @State private var showAdvanced = false

    struct KeyHealthEntry: Decodable, Identifiable {
        var name: String
        var present: Bool
        var detail: String
        var pairedAt: String?
        var expiresAt: String?
        var refreshDue: Bool
        var id: String { name }
    }
    private struct KeysHealthReply: Decodable { var entries: [KeyHealthEntry] }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
            Text("Connect GUS to board + Keys & connections").fontWeight(.semibold)
            Text("Your Google sign-in is your board access — no second login, no paste. One tap also connects GUS's own board tools with a scoped key in the vault, never shown back. Keys are long-lived; refresh FYI 30 days before expiry, not a deadline.")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 10) {
                Button(busy ? "Connecting…" : "Connect GUS to board") { connectGoogle() }
                    .disabled(busy)
                Button("Refresh keys list") { loadKeys() }
                    .buttonStyle(.plain).foregroundColor(.accentColor).font(.callout)
            }
            DisclosureGroup("Advanced: paste invite (fallback)", isExpanded: $showAdvanced) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Only if one-tap connect isn't available: Portal Agents & Access, create GUS invite (key days 365), paste within 15 minutes.")
                        .font(.caption).foregroundColor(.secondary)
                    SecureField("Paste invite", text: $paste)
                    HStack(spacing: 10) {
                        Button(busy ? "Connecting…" : "Connect with invite") { pair() }
                            .disabled(busy || paste.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if let url = URL(string: "https://portal.startekenterprises.com/app/#agents") {
                            Link("Open Agents & Access", destination: url).font(.callout)
                        }
                    }
                }
            }
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(entry.present ? "✓" : "○") \(entry.name)\(entry.refreshDue ? " — refresh FYI due" : "")")
                        .font(.callout).fontWeight(.medium)
                    Text(entry.detail).font(.caption).foregroundColor(.secondary)
                }
            }
            Text("Cloud identity: \(CloudIdentityStore.load().isLinked ? "linked on this Mac (one Google sign-in)" : "not linked on this Mac yet — Link this Mac above"). Board token in this Mac's Keychain: \(MacBoardSettings.isConnected ? "present" : "absent"). Values are never shown.")
                .font(.caption).foregroundColor(.secondary)
            CloudRelayView()
            AiEvidenceView()
            if let note {
                Text(note).font(.caption).foregroundColor(.secondary)
            }
        }
        .onAppear { loadKeys() }
    }

    private func connectGoogle() {
        busy = true
        Task {
            let jwt = await MacCloudLink.freshJWT()
            DispatchQueue.main.async {
                guard let jwt else {
                    busy = false
                    note = "Sign in with Google first — Link this Mac above — then tap Connect GUS to board."
                    return
                }
                PanelClient().post("/api/board/connect-google", jsonBody: ["jwt": jwt]) { result in
                    DispatchQueue.main.async {
                        busy = false
                        switch result {
                        case .success(let reply): note = reply.detail; loadKeys()
                        case .failure: note = "GUS core didn't answer — is GUS running? Your Google board sign-in still works in the browser."
                        }
                    }
                }
            }
        }
    }

    private func pair() {
        busy = true
        let value = paste
        paste = ""
        PanelClient().post("/api/crew-pair/redeem", jsonBody: ["paste": value]) { result in
            DispatchQueue.main.async {
                busy = false
                switch result {
                case .success(let reply):
                    note = reply.detail
                    loadKeys()
                case .failure:
                    note = "GUS core didn't answer — is GUS running? Nothing was sent to the Portal from here; if the code's 15 minutes pass, mint a fresh invite."
                }
            }
        }
    }

    private func loadKeys() {
        PanelClient().get("/api/keys-health", as: KeysHealthReply.self) { result in
            DispatchQueue.main.async {
                if case .success(let reply) = result { entries = reply.entries }
            }
        }
    }
}

/// Cloud relay (v0.100.53): this Mac as GUS's dedicated box.
/// Link once with the Google login (device code approved at
/// id.startekenterprises.com/device); after that the phone
/// sends tasks through the spine queue and this Mac polls
/// outbound — no Tailscale, no inbound ports. Permissive by
/// default here; hard gates still stop. For full GUI control
/// keep this Mac logged in and unlocked, auto-login on, and
/// grant Accessibility + Screen Recording to GUS.
struct CloudRelayView: View {
    @State private var note: String?
    @State private var busy = false
    @State private var linked = false
    @State private var started = false

    private struct StatusReply: Decodable { var linked: Bool; var detail: String }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text("Cloud relay — tasks from your phone").fontWeight(.semibold)
            Text(linked
                 ? "Linked. Your phone (Settings, Cloud account, Send task to my Mac) can send this Mac tasks from anywhere — no Tailscale. This Mac polls outbound every 15 seconds."
                 : "Make this GUS's dedicated Mac: link once with your Google login, then send it tasks from your phone from anywhere — no Tailscale, no inbound ports.")
                .font(.caption).foregroundColor(.secondary)
            Text("Dedicated-Mac setup for full control: auto-login on, never lock, keep it somewhere physically secure, and grant GUS Accessibility + Screen Recording in System Settings, Privacy & Security.")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 10) {
                Button(busy ? "Working…" : "Link this Mac") { start() }.disabled(busy)
                if started {
                    Button("Finish linking") { finish() }.disabled(busy)
                }
                if let url = URL(string: "https://id.startekenterprises.com/device") {
                    Link("Approve code", destination: url).font(.callout)
                }
            }
            if let note { Text(note).font(.caption).foregroundColor(.secondary) }
        }
        .onAppear { load() }
    }

    private func load() {
        PanelClient().get("/api/cloud-relay/status", as: StatusReply.self) { result in
            DispatchQueue.main.async {
                if case .success(let reply) = result { linked = reply.linked }
            }
        }
    }
    private func start() {
        busy = true
        PanelClient().post("/api/cloud-relay/link-start", jsonBody: [:]) { result in
            DispatchQueue.main.async {
                busy = false
                switch result {
                case .success(let reply): started = reply.ok; note = reply.detail
                case .failure: note = "GUS core didn't answer — is GUS running?"
                }
            }
        }
    }
    private func finish() {
        busy = true
        PanelClient().post("/api/cloud-relay/link-finish", jsonBody: [:]) { result in
            DispatchQueue.main.async {
                busy = false
                switch result {
                case .success(let reply):
                    note = reply.detail
                    if reply.ok { started = false; load() }
                case .failure: note = "GUS core didn't answer — is GUS running?"
                }
            }
        }
    }
}

/// AI evidence (v0.100.48), inside Keys & connections: the
/// approved AI tools/models actually configured on this Mac
/// core, the last access-review date (stamped locally in
/// the core state when the owner taps Review now), and who
/// reviews outputs. The list comes from the core — if the
/// core doesn't answer, nothing is listed rather than
/// guessing. On-device phone brains are chosen on the
/// phone and are not in this list. The framing line is
/// evidence gathered toward an audit, nothing beyond that.
struct AiEvidenceView: View {
    @State private var evidence: EvidenceReply?
    @State private var note: String?
    @State private var busy = false

    private struct EvidenceReply: Decodable {
        var approvedModels: [String]
        var approvedTools: [String]
        var lastAccessReview: String?
        var reviewerLine: String
        var evidenceLine: String
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text("AI evidence").fontWeight(.semibold)
            if let evidence {
                Text("Approved AI models (configured on this Mac core):")
                    .font(.callout).fontWeight(.medium)
                ForEach(evidence.approvedModels, id: \.self) { model in
                    Text("✓ \(model)").font(.callout)
                }
                Text("Approved AI tools — GUS's fixed tool set (\(evidence.approvedTools.count)), every call Shield-scanned, gated and receipted:")
                    .font(.callout).fontWeight(.medium)
                Text(evidence.approvedTools.joined(separator: ", "))
                    .font(.caption).foregroundColor(.secondary)
                    .textSelection(.enabled)
                Text("On-device phone brains are chosen on the phone and are not in this list.")
                    .font(.caption).foregroundColor(.secondary)
            } else {
                Text("Approved list unavailable — GUS core didn't answer, so nothing is listed rather than guessing. Is GUS running?")
                    .font(.caption).foregroundColor(.secondary)
            }
            HStack(spacing: 10) {
                Text("Last access review: \(lastReviewText)")
                    .font(.callout)
                Button(busy ? "Recording…" : "Review now") { reviewNow() }
                    .disabled(busy)
                    .help("Stamps today's date as the last access review, stored locally on this Mac, and receipts it.")
            }
            Text("Who reviews outputs: the owner approves spend, legal, delete, bulk and secrets; directed sends are receipted.")
                .font(.caption).foregroundColor(.secondary)
            Text("SOC 2 and HIPAA audit readiness")
                .font(.caption).foregroundColor(.secondary)
            if let note {
                Text(note).font(.caption).foregroundColor(.secondary)
            }
        }
        .onAppear { load() }
    }

    private var lastReviewText: String {
        guard let stamp = evidence?.lastAccessReview else {
            return "never recorded on this Mac"
        }
        return String(stamp.prefix(10))
    }

    private func load() {
        PanelClient().get("/api/ai-evidence", as: EvidenceReply.self) { result in
            DispatchQueue.main.async {
                if case .success(let reply) = result { evidence = reply }
            }
        }
    }

    private func reviewNow() {
        busy = true
        PanelClient().post("/api/ai-evidence/review", jsonBody: [:]) { result in
            DispatchQueue.main.async {
                busy = false
                switch result {
                case .success(let reply):
                    note = reply.detail
                    load()
                case .failure:
                    note = "GUS core didn't answer — the review date was not stamped. Is GUS running?"
                }
            }
        }
    }
}
