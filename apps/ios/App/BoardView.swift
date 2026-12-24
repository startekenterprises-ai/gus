import SwiftUI
import WebKit

/// Endeavor board + intake portal (v0.100.4) — additive and
/// toggle-gated (Settings → Board & intake, `gus.board.enabled`,
/// Board is a proper navigation destination: the glance is
/// home, Full board / Intake PUSH full-screen inside this
/// tab and stay until explicit Back (Glenn field feedback:
/// the old Done-sheet popups vanished).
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
    let revenuePotential: Double?
    let revenueActual: Double?
    var isDone: Bool {
        let s = (status ?? "").lowercased()
        return s.contains("done") || s.contains("complete") || s == "closed"
    }
    var isBlockerish: Bool {
        title.uppercased().hasPrefix("BLOCKER:") || title.uppercased().hasPrefix("DECISION:")
    }

    // Tolerant decode (v0.100.4, Glenn field error "data
    // couldn't be read because it isn't in the correct
    // format" after pasting a fresh Portal token): the
    // Portal wraps rows in an ok/result envelope and
    // field types vary (owners array or comma string,
    // id/priority/parent_id Int or String). Unknown
    // fields are ignored; missing optionals stay nil.
    private enum CodingKeys: String, CodingKey {
        case id, title, name, status, priority, owners
        case next_todo, todo_owner, due_date, parent_id
        case revenue_potential, revenuePotential, revenue
        case revenue_actual, revenueActual
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = Self.flexInt(c, .id) ?? 0
        title = Self.flexString(c, .title)
            ?? Self.flexString(c, .name) ?? "(untitled)"
        status = Self.flexString(c, .status)
        priority = Self.flexInt(c, .priority)
        if let list = try? c.decode([String].self, forKey: .owners) {
            owners = list
        } else if let joined = Self.flexString(c, .owners) {
            owners = joined.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        } else {
            owners = nil
        }
        next_todo = Self.flexString(c, .next_todo)
        todo_owner = Self.flexString(c, .todo_owner)
        due_date = Self.flexString(c, .due_date)
        parent_id = Self.flexInt(c, .parent_id)
        revenuePotential = Self.flexDouble(c, .revenue_potential)
            ?? Self.flexDouble(c, .revenuePotential)
            ?? Self.flexDouble(c, .revenue)
        revenueActual = Self.flexDouble(c, .revenue_actual)
            ?? Self.flexDouble(c, .revenueActual)
    }

    private static func flexDouble(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys) -> Double? {
        if let v = try? c.decode(Double.self, forKey: key) { return v }
        if let s = try? c.decode(String.self, forKey: key) {
            return Double(s.filter { $0.isNumber || $0 == "." || $0 == "-" })
        }
        return nil
    }

    private static func flexInt(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys) -> Int? {
        if let v = try? c.decode(Int.self, forKey: key) { return v }
        if let s = try? c.decode(String.self, forKey: key) {
            return Int(s.trimmingCharacters(in: .whitespaces))
        }
        if let d = try? c.decode(Double.self, forKey: key) { return Int(d) }
        return nil
    }

    private static func flexString(
        _ c: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys) -> String? {
        if let s = try? c.decode(String.self, forKey: key) { return s }
        if let v = try? c.decode(Int.self, forKey: key) { return String(v) }
        return nil
    }
}

/// Envelope-tolerant list: bare array, {endeavors:[...]},
/// or wrapped {ok:true,result:{endeavors:[...]}} /
/// {data:...} (the Portal's real shape), recursively.
private struct BoardRowListResponse: Decodable {
    let endeavors: [BoardRow]?
    private enum CodingKeys: String, CodingKey {
        case endeavors, result, data, items, rows
    }
    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let arr = try? single.decode([BoardRow].self) {
            endeavors = arr
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let rows = try? c.decode([BoardRow].self, forKey: .endeavors) {
            endeavors = rows
            return
        }
        for key in [CodingKeys.result, .data, .items, .rows] {
            if let rows = try? c.decode([BoardRow].self, forKey: key) {
                endeavors = rows
                return
            }
            if let nested = try? c.decode(BoardRowListResponse.self, forKey: key),
               let rows = nested.endeavors {
                endeavors = rows
                return
            }
        }
        endeavors = nil
    }
}

/// Minimal Portal REST client. Named User-Agent (the Portal
/// refuses default library UAs), Bearer per-user token,
/// redirects left to URLSession's default for GET reads; the
/// server scopes every row to the credential's tenant.
struct BoardClient {
    enum BoardError: Error, LocalizedError {
        case notConnected
        case http(Int)
        case badShape(String)
        var errorDescription: String? {
            switch self {
            case .notConnected: return "Board not connected — paste your Portal token first."
            case .http(let code):
                return code == 401 || code == 403
                    ? "Portal answered \(code) — the token was rejected (it may have been regenerated). Paste a fresh token."
                    : "Portal answered \(code) — check the token and try again."
            case .badShape(let shape):
                return "Portal answered, but the board data shape wasn't recognized (\(shape)). The token may be fine — report this shape."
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
        try await rows("/endeavors?status=Active")
    }
    func allRows() async throws -> [BoardRow] {
        if let all = try? await rows("/endeavors"), !all.isEmpty { return all }
        return try await activeRows()
    }
    private func rows(_ path: String) async throws -> [BoardRow] {
        let data = try await request(path)
        if let wrapped = try? JSONDecoder().decode(BoardRowListResponse.self, from: data),
           let rows = wrapped.endeavors { return rows }
        let shape: String
        if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            shape = "top-level keys: " + obj.keys.sorted().joined(separator: ", ")
        } else if (try? JSONSerialization.jsonObject(with: data)) is [Any] {
            shape = "top-level array"
        } else {
            shape = "not JSON, \(data.count) bytes"
        }
        throw BoardError.badShape(shape)
    }

    /// One write; returns the server Shield/audit receipt id
    /// when the response carries one.
    @discardableResult
    func write(_ path: String, body: [String: Any]) async throws -> String? {
        let data = try await request(path, method: "POST", body: body)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let result = json?["result"] as? [String: Any]
        let shield = (json?["shield"] as? [String: Any])
            ?? (result?["shield"] as? [String: Any])
        return shield?["receipt_id"] as? String
    }
}

struct BoardView: View {
    @State private var rows: [BoardRow] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var receiptText: String?
    @State private var tokenDraft = ""
    @State private var path: [BoardDestination] = []
    @State private var connected = BoardSettings.isConnected
    @State private var allRows: [BoardRow] = []
    @AppStorage("gus.board.statsBanner") private var statsBanner = "full"

    private var blockers: [BoardRow] {
        rows.filter { $0.isBlockerish || ($0.priority ?? 9) <= 1 }
            .sorted { ($0.due_date ?? "9999", $0.priority ?? 9) < ($1.due_date ?? "9999", $1.priority ?? 9) }
    }
    private var waiting: [BoardRow] {
        rows.filter { $0.todo_owner != nil && $0.isBlockerish }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if !connected {
                    connectState
                } else {
                    glanceList
                }
            }
            .navigationTitle("Endeavor board")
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
            .navigationDestination(for: BoardDestination.self) { dest in
                switch dest {
                case .portal:
                    BoardWebPage(title: "Endeavor board",
                                 urlString: BoardSettings.portalURL)
                case .intake:
                    BoardWebPage(title: "Intake portal",
                                 urlString: BoardSettings.intakeURL)
                }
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

    private var statsSource: [BoardRow] { allRows.isEmpty ? rows : allRows }
    private var statCards: [(String, String)] {
        let open = statsSource.filter { !$0.isDone }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        let today = fmt.string(from: Date())
        func money(_ v: Double) -> String {
            v == 0 ? "$0" : "$" + NumberFormatter.localizedString(
                from: NSNumber(value: v), number: .decimal)
        }
        return [
            ("\(open.filter { ($0.priority ?? 9) <= 1 }.count)", "P1 OPEN"),
            ("\(open.filter { $0.isBlockerish }.count)", "WAITING / BLOCKED"),
            ("\(open.filter { ($0.due_date ?? "9999") < today }.count)", "OVERDUE"),
            ("\(statsSource.filter { $0.isDone }.count)", "DONE"),
            (money(statsSource.compactMap { $0.revenuePotential }.reduce(0, +)), "REVENUE POTENTIAL"),
            (money(statsSource.compactMap { $0.revenueActual }.reduce(0, +)), "REVENUE ACTUAL"),
        ]
    }

    private var glanceList: some View {
        List {
            Section {
                HStack {
                    Text("Endeavor board · \(statsSource.count) rows")
                        .font(.caption).fontWeight(.semibold)
                    Spacer()
                    Menu(statsBanner == "hidden" ? "Stats hidden"
                         : statsBanner == "mini" ? "Stats: mini" : "Stats: full") {
                        Button("Full") { statsBanner = "full" }
                        Button("Minimize") { statsBanner = "mini" }
                        Button("Hide") { statsBanner = "hidden" }
                    }
                    .font(.caption2)
                }
                if statsBanner == "mini" {
                    Text(statCards.map { "\($0.0) \($0.1.lowercased())" }
                        .joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary)
                } else if statsBanner != "hidden" {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(statCards.enumerated()), id: \.offset) { _, card in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(card.0).font(.title3).fontWeight(.bold)
                                    Text(card.1).font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(10)
                                .frame(minWidth: 104, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10)
                                    .fill(Color.primary.opacity(0.06)))
                            }
                        }
                    }
                }
            }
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
                NavigationLink(value: BoardDestination.portal) {
                    Label("Full Endeavor board (web, full features)", systemImage: "list.bullet.rectangle")
                }
                NavigationLink(value: BoardDestination.intake) {
                    Label("Intake portal", systemImage: "tray.and.arrow.down")
                }
                if let url = URL(string: BoardSettings.portalURL) {
                    Link(destination: url) {
                        Label("Open in browser instead",
                              systemImage: "safari")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Button("Disconnect Endeavor board", role: .destructive) {
                    BoardSettings.token = ""
                    rows = []
                    path = []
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
            allRows = (try? await BoardClient().allRows()) ?? rows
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

/// Pushed destinations inside the Board tab (v0.100.4).
/// A push, not a sheet: the page stays put until the
/// operator taps Back to the glance — nothing auto-dismisses.
enum BoardDestination: Hashable {
    case portal
    case intake
}

/// Embedded portal/intake page, pushed full-screen in the
/// Board tab. Persistent data store, so the login session
/// survives across visits; Back returns to the glance,
/// reload is explicit, browser is the secondary escape.
struct BoardWebPage: View {
    let title: String
    let urlString: String
    @State private var reloadToken = 0

    var body: some View {
        BoardWebView(urlString: urlString, reloadToken: reloadToken)
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { reloadToken += 1 } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Reload")
                }
                if let url = URL(string: urlString) {
                    ToolbarItem(placement: .topBarTrailing) {
                        Link(destination: url) {
                            Image(systemName: "safari")
                        }
                        .accessibilityLabel("Open in browser")
                    }
                }
            }
    }
}

struct BoardWebView: UIViewRepresentable {
    let urlString: String
    var reloadToken: Int = 0

    final class Coordinator {
        var lastReloadToken = 0
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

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

    func updateUIView(_ webView: WKWebView, context: Context) {
        if reloadToken != context.coordinator.lastReloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.reload()
        }
    }
}
