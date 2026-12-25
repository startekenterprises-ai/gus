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
///
/// Phone is a MOBILE view (v0.100.12, Glenn): vertical
/// highlight cards tap-to-filter, row tap opens a detail
/// sheet, and Claim/Release live ONLY inside that detail
/// behind a confirmation naming the row — too powerful to
/// fire from the list without seeing details. Full
/// functionality is one prominent tap away in Safari;
/// the embedded page defaults to a mobile user agent so
/// the Portal serves its mobile layout, with a persisted
/// Desktop site toggle. Mac keeps the full embedded board.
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
    @State private var filter: BoardFilter?
    @State private var selectedRow: BoardRow?
    @AppStorage("gus.board.statsBanner") private var statsBanner = "full"

    private var blockers: [BoardRow] {
        rows.filter { $0.isBlockerish || ($0.priority ?? 9) <= 1 }
            .sorted { ($0.due_date ?? "9999", $0.priority ?? 9) < ($1.due_date ?? "9999", $1.priority ?? 9) }
    }
    private var waiting: [BoardRow] {
        rows.filter { $0.todo_owner != nil && $0.isBlockerish }
    }

    /// Rows behind the tapped highlight card (v0.100.12).
    private var filteredRows: [BoardRow] {
        guard let filter else { return [] }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        let today = fmt.string(from: Date())
        let open = statsSource.filter { !$0.isDone }
        let picked: [BoardRow]
        switch filter {
        case .p1: picked = open.filter { ($0.priority ?? 9) <= 1 }
        case .waiting: picked = open.filter { $0.isBlockerish }
        case .overdue: picked = open.filter { ($0.due_date ?? "9999") < today }
        case .done: picked = statsSource.filter { $0.isDone }
        case .revenuePotential:
            picked = statsSource.filter { ($0.revenuePotential ?? 0) > 0 }
        case .revenueActual:
            picked = statsSource.filter { ($0.revenueActual ?? 0) > 0 }
        }
        return picked.sorted {
            ($0.priority ?? 9, $0.due_date ?? "9999", $0.title)
                < ($1.priority ?? 9, $1.due_date ?? "9999", $1.title)
        }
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
            .sheet(item: $selectedRow) { row in
                BoardRowDetail(row: row) { action in
                    await write(action == .claim ? "/claim_rows" : "/release_rows",
                                ["ids": [row.id]],
                                "\(action == .claim ? "Claimed" : "Released") #\(row.id)")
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
    private var statCards: [(BoardFilter, String, String)] {
        let open = statsSource.filter { !$0.isDone }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        let today = fmt.string(from: Date())
        func money(_ v: Double) -> String {
            v == 0 ? "$0" : "$" + NumberFormatter.localizedString(
                from: NSNumber(value: v), number: .decimal)
        }
        return [
            (.p1, "\(open.filter { ($0.priority ?? 9) <= 1 }.count)", "P1 OPEN"),
            (.waiting, "\(open.filter { $0.isBlockerish }.count)", "WAITING / BLOCKED"),
            (.overdue, "\(open.filter { ($0.due_date ?? "9999") < today }.count)", "OVERDUE"),
            (.done, "\(statsSource.filter { $0.isDone }.count)", "DONE"),
            (.revenuePotential, money(statsSource.compactMap { $0.revenuePotential }.reduce(0, +)), "REVENUE POTENTIAL"),
            (.revenueActual, money(statsSource.compactMap { $0.revenueActual }.reduce(0, +)), "REVENUE ACTUAL"),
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
                    Text(statCards.map { "\($0.1) \($0.2.lowercased())" }
                        .joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary)
                } else if statsBanner != "hidden" {
                    // Vertical highlight squares (v0.100.12):
                    // full-width, tap to filter the list below,
                    // tap again to clear.
                    VStack(spacing: 8) {
                        ForEach(statCards, id: \.0) { card in
                            Button {
                                filter = filter == card.0 ? nil : card.0
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(card.1).font(.title3).fontWeight(.bold)
                                        Text(card.2).font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Image(systemName: filter == card.0
                                          ? "checkmark.circle.fill" : "chevron.right")
                                        .foregroundStyle(filter == card.0
                                                         ? Color.accentColor : .secondary)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10)
                                    .fill(Color.primary.opacity(
                                        filter == card.0 ? 0.12 : 0.06)))
                                .overlay(RoundedRectangle(cornerRadius: 10)
                                    .stroke(filter == card.0
                                            ? Color.accentColor : .clear,
                                            lineWidth: 1.5))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(card.2): \(card.1). Tap to filter.")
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
            Section {
                if let url = URL(string: BoardSettings.portalURL) {
                    Link(destination: url) {
                        Label("Open full board in Safari",
                              systemImage: "safari")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Text("Full functionality lives in the cloud board. This phone view is highlights + details; a few actions work here.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            if let filter {
                Section {
                    HStack {
                        Text(filter.title).fontWeight(.semibold)
                        Spacer()
                        Button("Show all") { self.filter = nil }
                            .font(.footnote)
                    }
                    if filteredRows.isEmpty && !loading {
                        Text("Nothing here.").foregroundStyle(.secondary)
                    }
                    ForEach(filteredRows) { row in rowView(row) }
                }
            } else {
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
            }
            Section("Full views") {
                NavigationLink(value: BoardDestination.portal) {
                    Label("Full Endeavor board (in app)", systemImage: "list.bullet.rectangle")
                }
                NavigationLink(value: BoardDestination.intake) {
                    Label("Intake portal", systemImage: "tray.and.arrow.down")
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
        Button { selectedRow = row } label: {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).font(.subheadline).fontWeight(.medium)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                    if let next = row.next_todo, !next.isEmpty {
                        Text(next).font(.footnote).foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                    }
                    HStack(spacing: 8) {
                        if let due = row.due_date { Text("Due \(due)") }
                        if let owner = row.todo_owner { Text("Waiting: \(owner)") }
                        Text("#\(row.id)")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens details. Claim and Release live inside.")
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

/// Highlight-card filters (v0.100.12): tapping a vertical
/// card filters the list to the rows behind that number.
enum BoardFilter: String, Hashable {
    case p1, waiting, overdue, done, revenuePotential, revenueActual
    var title: String {
        switch self {
        case .p1: return "P1 open"
        case .waiting: return "Waiting / blocked"
        case .overdue: return "Overdue"
        case .done: return "Done"
        case .revenuePotential: return "Revenue potential"
        case .revenueActual: return "Revenue actual"
        }
    }
}

enum BoardRowAction { case claim, release }

/// Row detail sheet (v0.100.12): every field first, then
/// Claim/Release — only here, each behind a confirmation
/// naming the exact row (Glenn: too powerful from the list
/// without seeing more details).
struct BoardRowDetail: View {
    let row: BoardRow
    let perform: (BoardRowAction) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pending: BoardRowAction?
    @State private var working = false

    var body: some View {
        NavigationStack {
            List {
                Section { Text(row.title).font(.headline) }
                Section("Details") {
                    detailRow("Status", row.status)
                    detailRow("Priority", row.priority.map { "P\($0)" })
                    detailRow("Owners", row.owners?.joined(separator: ", "))
                    detailRow("Next todo", row.next_todo)
                    detailRow("Todo owner / waiting on", row.todo_owner)
                    detailRow("Due", row.due_date)
                    detailRow("Parent", row.parent_id.map { "#\($0)" })
                    detailRow("Revenue potential",
                              row.revenuePotential.map { "$\(Int($0))" })
                    detailRow("Revenue actual",
                              row.revenueActual.map { "$\(Int($0))" })
                    detailRow("Row", "#\(row.id)")
                }
                Section {
                    Button("Claim this row") { pending = .claim }
                    Button("Release this row") { pending = .release }
                    if let url = URL(string: BoardSettings.portalURL) {
                        Link(destination: url) {
                            Label("Open full board in Safari",
                                  systemImage: "safari")
                        }
                    }
                } footer: {
                    Text("Claim/Release ask first and name the row. Everything else — editing, filters, columns — is in the full board.")
                }
            }
            .navigationTitle("Endeavor #\(row.id)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
            .confirmationDialog(
                pending == .claim ? "Claim this row?" : "Release this row?",
                isPresented: Binding(get: { pending != nil },
                                     set: { if !$0 { pending = nil } }),
                titleVisibility: .visible) {
                if let action = pending {
                    Button(action == .claim ? "Claim #\(row.id)" : "Release #\(row.id)") {
                        pending = nil
                        working = true
                        Task {
                            await perform(action)
                            working = false
                            dismiss()
                        }
                    }
                }
                Button("Cancel", role: .cancel) { pending = nil }
            } message: {
                Text("\(row.title) (#\(row.id))")
            }
            .overlay { if working { ProgressView() } }
        }
    }

    @ViewBuilder
    private func detailRow(_ label: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.subheadline)
            }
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
    /// Mobile layout by default (mobile UA); Desktop site
    /// is an explicit, remembered choice (v0.100.12).
    @AppStorage("gus.board.desktopSite") private var desktopSite = false

    var body: some View {
        BoardWebView(urlString: urlString, reloadToken: reloadToken,
                     desktopSite: desktopSite)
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
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Toggle("Desktop site", isOn: $desktopSite)
                        if let url = URL(string: urlString) {
                            Link(destination: url) {
                                Label("Open in Safari", systemImage: "safari")
                            }
                        }
                    } label: {
                        Image(systemName: desktopSite
                              ? "desktopcomputer" : "iphone")
                    }
                    .accessibilityLabel(desktopSite
                        ? "Desktop site on" : "Mobile site")
                }
            }
    }
}

struct BoardWebView: UIViewRepresentable {
    let urlString: String
    var reloadToken: Int = 0
    var desktopSite: Bool = false

    /// Mobile Safari UA by default so the Portal serves
    /// its mobile layout; desktop UA only on request.
    static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/18.0 Mobile/15E148 Safari/604.1"
    static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) "
        + "Version/18.0 Safari/605.1.15"

    final class Coordinator {
        var lastReloadToken = 0
        var lastDesktopSite: Bool?
    }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.defaultWebpagePreferences.preferredContentMode =
            desktopSite ? .desktop : .mobile
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = desktopSite
            ? Self.desktopUserAgent : Self.mobileUserAgent
        context.coordinator.lastDesktopSite = desktopSite
        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if desktopSite != context.coordinator.lastDesktopSite {
            context.coordinator.lastDesktopSite = desktopSite
            webView.customUserAgent = desktopSite
                ? Self.desktopUserAgent : Self.mobileUserAgent
            webView.reload()
            return
        }
        if reloadToken != context.coordinator.lastReloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.reload()
        }
    }
}
