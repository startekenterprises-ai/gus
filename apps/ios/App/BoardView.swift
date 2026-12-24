import SwiftUI
import WebKit

/// Endeavor board + intake portal (v0.100.1) — additive and
/// toggle-gated (Settings → Board & intake, `gus.board.enabled`,
/// default ON so Glenn sees it; flip it off and the tab is gone
/// and GUS is exactly v0.99.1). Call/chat/brains never import
/// this file.
///
/// Auth: a PER-USER Portal token the operator pastes here,
/// held in this iPhone's Keychain (`gus.board.token`) — never
/// baked into the app, never shown back, never logged. The
/// slot is shaped for Google sign-in to replace the pasted
/// token once the server wires OIDC. No token = connect state
/// only, no board data. Tenant isolation is server-side: the
/// app sends no tenant id and shows only rows the server
/// scopes to this credential.
///
/// Writes (claim/release/post/add blocker) go through the
/// Portal API, which Shield-scans and audit-logs them; the
/// server receipt id is shown after each write.
enum BoardSettings {
    static var token: String {
        get { Keychain.read("gus.board.token") ?? "" }
        set { Keychain.write("gus.board.token", newValue) }
    }
    static var portalURL: String {
        get { UserDefaults.standard.string(forKey: "gus.board.portalURL")
            ?? "https://portal.startekenterprises.com" }
        set { UserDefaults.standard.set(newValue, forKey: "gus.board.portalURL") }
    }
    static var intakeURL: String {
        get { UserDefaults.standard.string(forKey: "gus.board.intakeURL")
            ?? "https://port-concept.startekenterprises.com" }
        set { UserDefaults.standard.set(newValue, forKey: "gus.board.intakeURL") }
    }
    static var isConnected: Bool { !token.trimmingCharacters(in: .whitespaces).isEmpty }
}

struct BoardRow: Decodable, Identifiable {
    let id: Int
    let title: String
    let status: String?
    let priority: Int?
    let owners: [String]?
    let next_todo: String?
    let todo_owner: String?
    let due_date: String?
    let parent_id: Int?
    var isBlockerish: Bool {
        title.uppercased().hasPrefix("BLOCKER:") || title.uppercased().hasPrefix("DECISION:")
    }
}

private struct BoardListResponse: Decodable { let endeavors: [BoardRow]? }

/// Minimal Portal REST client. Named User-Agent (the Portal
/// refuses default library UAs), Bearer per-user token,
/// redirects left to URLSession's default for GET reads; the
/// server scopes every row to the credential's tenant.
struct BoardClient {
    enum BoardError: Error, LocalizedError {
        case notConnected
        case http(Int)
        var errorDescription: String? {
            switch self {
            case .notConnected: return "Board not connected — paste your Portal token first."
            case .http(let code): return "Portal answered \(code) — check the token and try again."
            }
        }
    }

    private func request(_ path: String, method: String = "GET",
                         body: [String: Any]? = nil) async throws -> Data {
        guard BoardSettings.isConnected,
              let url = URL(string: "https://portal.startekenterprises.com/api" + path)
        else { throw BoardError.notConnected }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(BoardSettings.token.trimmingCharacters(in: .whitespaces))",
                     forHTTPHeaderField: "authorization")
        req.setValue("GUS-Board/1.0 (StarTek-Portal-Agent/1.0)",
                     forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw BoardError.http(code) }
        return data
    }

    func activeRows() async throws -> [BoardRow] {
        let data = try await request("/endeavors?status=Active")
        if let wrapped = try? JSONDecoder().decode(BoardListResponse.self, from: data),
           let rows = wrapped.endeavors { return rows }
        return try JSONDecoder().decode([BoardRow].self, from: data)
    }

    /// One write; returns the server Shield/audit receipt id
    /// when the response carries one.
    @discardableResult
    func write(_ path: String, body: [String: Any]) async throws -> String? {
        let data = try await request(path, method: "POST", body: body)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let shield = json?["shield"] as? [String: Any]
        return shield?["receipt_id"] as? String
    }
}

struct BoardView: View {
    @State private var rows: [BoardRow] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var receiptText: String?
    @State private var tokenDraft = ""
    @State private var showPortal = false
    @State private var showIntake = false
    @State private var connected = BoardSettings.isConnected

    private var blockers: [BoardRow] {
        rows.filter { $0.isBlockerish || ($0.priority ?? 9) <= 1 }
            .sorted { ($0.due_date ?? "9999", $0.priority ?? 9) < ($1.due_date ?? "9999", $1.priority ?? 9) }
    }
    private var waiting: [BoardRow] {
        rows.filter { $0.todo_owner != nil && $0.isBlockerish }
    }

    var body: some View {
        NavigationStack {
            Group {
                if !connected {
                    connectState
                } else {
                    glanceList
                }
            }
            .navigationTitle("Board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if connected {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { Task { await load() } } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                }
            }
            .sheet(isPresented: $showPortal) {
                BoardWebSheet(title: "Portal", urlString: BoardSettings.portalURL)
            }
            .sheet(isPresented: $showIntake) {
                BoardWebSheet(title: "Intake", urlString: BoardSettings.intakeURL)
            }
            .task { if connected { await load() } }
        }
    }

    private var connectState: some View {
        Form {
            Section {
                Text("Connect your Endeavor board")
                    .font(.headline)
                Text("Paste your personal Portal token. It lives in this iPhone's Keychain — never in the app, never shown back. Google sign-in replaces this once the server wires it. Until you connect, no board data is shown.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                SecureField("Portal token", text: $tokenDraft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Connect") {
                    BoardSettings.token = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    tokenDraft = ""
                    connected = BoardSettings.isConnected
                    Task { await load() }
                }
                .disabled(tokenDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private var glanceList: some View {
        List {
            if let errorText {
                Section { Text(errorText).foregroundStyle(.red).font(.footnote) }
            }
            if let receiptText {
                Section { Text(receiptText).font(.footnote).foregroundStyle(.secondary) }
            }
            Section("Blockers & decisions") {
                if blockers.isEmpty && !loading {
                    Text("Nothing blocking.").foregroundStyle(.secondary)
                }
                ForEach(blockers) { row in rowView(row) }
            }
            Section("Waiting on you") {
                if waiting.isEmpty && !loading {
                    Text("Nothing waiting.").foregroundStyle(.secondary)
                }
                ForEach(waiting) { row in rowView(row) }
            }
            Section("Full views") {
                Button("Open Portal (full board)") { showPortal = true }
                Button("Open Intake portal") { showIntake = true }
                if let url = URL(string: BoardSettings.portalURL) {
                    Link("Open in browser instead", destination: url)
                }
            }
            Section {
                Button("Disconnect board", role: .destructive) {
                    BoardSettings.token = ""
                    rows = []
                    connected = false
                }
            }
        }
        .overlay { if loading { ProgressView() } }
    }

    private func rowView(_ row: BoardRow) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(row.title).font(.subheadline).fontWeight(.medium)
            if let next = row.next_todo, !next.isEmpty {
                Text(next).font(.footnote).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                if let due = row.due_date { Text("Due \(due)") }
                if let owner = row.todo_owner { Text("Waiting: \(owner)") }
                Text("#\(row.id)")
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Button("Claim") { Task { await write("/claim_rows", ["ids": [row.id]], "Claimed #\(row.id)") } }
                Button("Release") { Task { await write("/release_rows", ["ids": [row.id]], "Released #\(row.id)") } }
            }
            .font(.footnote)
            .buttonStyle(.borderless)
        }
        .padding(.vertical, 2)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            rows = try await BoardClient().activeRows()
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func write(_ path: String, _ body: [String: Any], _ label: String) async {
        do {
            let receipt = try await BoardClient().write(path, body: body)
            receiptText = receipt.map { "\(label) · receipt \($0)" } ?? label
            await load()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Embedded portal/intake web view. Persistent data store, so
/// the login session survives across visits; the browser link
/// in the glance list is the fallback.
struct BoardWebSheet: View {
    let title: String
    let urlString: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            BoardWebView(urlString: urlString)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { dismiss() }
                    }
                }
        }
    }
}

struct BoardWebView: UIViewRepresentable {
    let urlString: String

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        if let url = URL(string: urlString) {
            var req = URLRequest(url: url)
            req.setValue("GUS-Board/1.0 (StarTek-Portal-Agent/1.0)",
                         forHTTPHeaderField: "User-Agent")
            webView.load(req)
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {}
}
