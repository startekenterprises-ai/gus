import Security
import SwiftUI
import WebKit

/// Endeavor board + intake portal (v0.100.1), Mac mirror of
/// the iPhone Board tab — additive and toggle-gated
/// (`gus.board.enabled`, default ON; the sidebar tab carries
/// its own off switch, and off = exactly v0.99.1). Chat,
/// calls and brains never import this file.
///
/// Auth: a PER-USER Portal token pasted here, held in this
/// Mac's Keychain (`gus.board.token`) — never baked into the
/// app, never shown back, never logged. Google sign-in
/// replaces the pasted token once the server wires OIDC. No
/// token = connect state only, no board data. Tenant
/// isolation is server-side; the app sends no tenant id.
enum MacBoardSettings {
    static var token: String {
        get { MacBoardKeychain.read("gus.board.token") ?? "" }
        set { MacBoardKeychain.write("gus.board.token", newValue) }
    }
    static var portalURL: String {
        UserDefaults.standard.string(forKey: "gus.board.portalURL")
            ?? "https://portal.startekenterprises.com"
    }
    static var intakeURL: String {
        UserDefaults.standard.string(forKey: "gus.board.intakeURL")
            ?? "https://port-concept.startekenterprises.com"
    }
    static var isConnected: Bool { !token.trimmingCharacters(in: .whitespaces).isEmpty }
}

enum MacBoardKeychain {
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

struct MacBoardRow: Decodable, Identifiable {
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
private struct MacBoardRowListResponse: Decodable {
    let endeavors: [MacBoardRow]?
    private enum CodingKeys: String, CodingKey {
        case endeavors, result, data, items, rows
    }
    init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let arr = try? single.decode([MacBoardRow].self) {
            endeavors = arr
            return
        }
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let rows = try? c.decode([MacBoardRow].self, forKey: .endeavors) {
            endeavors = rows
            return
        }
        for key in [CodingKeys.result, .data, .items, .rows] {
            if let rows = try? c.decode([MacBoardRow].self, forKey: key) {
                endeavors = rows
                return
            }
            if let nested = try? c.decode(MacBoardRowListResponse.self, forKey: key),
               let rows = nested.endeavors {
                endeavors = rows
                return
            }
        }
        endeavors = nil
    }
}

struct MacBoardClient {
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
        guard MacBoardSettings.isConnected,
              let url = URL(string: "https://portal.startekenterprises.com/api" + path)
        else { throw BoardError.notConnected }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("Bearer \(MacBoardSettings.token.trimmingCharacters(in: .whitespaces))",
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

    func activeRows() async throws -> [MacBoardRow] {
        try await rows("/endeavors?status=Active")
    }

    /// Every row (stats banner: done/revenue need more than
    /// Active); falls back to Active if the server refuses.
    func allRows() async throws -> [MacBoardRow] {
        if let all = try? await rows("/endeavors"), !all.isEmpty { return all }
        return try await activeRows()
    }

    private func rows(_ path: String) async throws -> [MacBoardRow] {
        let data = try await request(path)
        if let wrapped = try? JSONDecoder().decode(MacBoardRowListResponse.self, from: data),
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

struct BoardTabView: View {
    /// Toggle back-out hook: turning Board off returns to
    /// Chat (the rail entry disappears with the toggle).
    var onDisable: (() -> Void)? = nil
    @AppStorage("gus.board.enabled") private var boardEnabled = true
    /// v0.100.7: stats banner full/mini/hidden, persisted;
    /// placement main/side (side = glance panel beside Chat).
    @AppStorage("gus.board.statsBanner") private var statsBanner = "full"
    @AppStorage("gus.board.placement") private var placement = "main"
    @AppStorage("gus.board.sideVisible") private var sideVisible = true
    var compact = false
    var onPopToSide: (() -> Void)? = nil
    var onExpandMain: (() -> Void)? = nil
    @State private var allRows: [MacBoardRow] = []
    @State private var reloadToken = 0
    @State private var rows: [MacBoardRow] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var receiptText: String?
    @State private var tokenDraft = ""
    @State private var connected = MacBoardSettings.isConnected
    @State private var webURL: String?

    private var blockers: [MacBoardRow] {
        rows.filter { $0.isBlockerish || ($0.priority ?? 9) <= 1 }
            .sorted { ($0.due_date ?? "9999", $0.priority ?? 9) < ($1.due_date ?? "9999", $1.priority ?? 9) }
    }
    private var waiting: [MacBoardRow] {
        rows.filter { $0.todo_owner != nil && $0.isBlockerish }
    }
    private var statsSource: [MacBoardRow] { allRows.isEmpty ? rows : allRows }
    private var todayString: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }
    private var statCards: [(String, String, Color)] {
        let open = statsSource.filter { !$0.isDone }
        let potential = statsSource.compactMap { $0.revenuePotential }.reduce(0, +)
        let actual = statsSource.compactMap { $0.revenueActual }.reduce(0, +)
        func money(_ v: Double) -> String {
            v == 0 ? "$0" : "$" + NumberFormatter.localizedString(
                from: NSNumber(value: v), number: .decimal)
        }
        return [
            ("\(open.filter { ($0.priority ?? 9) <= 1 }.count)", "P1 OPEN", .red),
            ("\(open.filter { $0.isBlockerish }.count)", "WAITING / BLOCKED", .orange),
            ("\(open.filter { ($0.due_date ?? "9999") < todayString }.count)", "OVERDUE", .primary),
            ("\(statsSource.filter { $0.isDone }.count)", "DONE", .green),
            (money(potential), "REVENUE POTENTIAL", .primary),
            (money(actual), "REVENUE ACTUAL", .green),
        ]
    }

    @ViewBuilder
    private var statsBannerView: some View {
        if connected && statsBanner != "hidden" {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Endeavor board").font(.caption).fontWeight(.semibold)
                    Text("\(statsSource.count) rows").font(.caption2)
                        .foregroundColor(.secondary)
                    Spacer()
                    Menu(statsBanner == "mini" ? "Stats: mini" : "Stats: full") {
                        Button("Full") { statsBanner = "full" }
                        Button("Minimize") { statsBanner = "mini" }
                        Button("Hide") { statsBanner = "hidden" }
                    }
                    .font(.caption2)
                    .fixedSize()
                }
                if statsBanner == "mini" {
                    Text(statCards.map { "\($0.0) \($0.1.lowercased())" }
                        .joined(separator: " · "))
                        .font(.caption2).foregroundColor(.secondary)
                        .lineLimit(2)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Array(statCards.enumerated()), id: \.offset) { _, card in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(card.0).font(.title3).fontWeight(.bold)
                                        .foregroundColor(card.2)
                                    Text(card.1).font(.caption2)
                                        .foregroundColor(.secondary)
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
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Endeavor board").font(.headline)
                Spacer()
                if connected {
                    Button { Task { await load() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(12)
            HStack(spacing: 10) {
                if compact {
                    Button("Expand to main pane") {
                        placement = "main"; onExpandMain?()
                    }
                } else {
                    Button("Pop to side panel") {
                        placement = "side"; sideVisible = true; onPopToSide?()
                    }
                }
                if statsBanner == "hidden" {
                    Button("Show stats") { statsBanner = "full" }
                }
                Spacer()
            }
            .font(.caption).buttonStyle(.borderless)
            .padding(.horizontal, 12).padding(.bottom, 8)
            Divider()
            statsBannerView
            if let webURL {
                VStack(spacing: 0) {
                    HStack {
                        Button("‹ Endeavor board glance") { self.webURL = nil }
                            .buttonStyle(.borderless)
                        Spacer()
                        Button { reloadToken += 1 } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .buttonStyle(.borderless)
                        .help("Reload")
                        if let url = URL(string: webURL) {
                            Link("Open in browser", destination: url)
                        }
                    }
                    .padding(8)
                    BoardPortalWebView(urlString: webURL, reloadToken: reloadToken)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if !connected {
                connectState
            } else {
                glanceList
            }
            Divider()
            Toggle("Show Endeavor board (Settings → General brings it back)", isOn: Binding(
                get: { boardEnabled },
                set: { boardEnabled = $0; if !$0 { onDisable?() } }))
                .font(.caption)
                .padding(10)
        }
        .task { if connected { await load() } }
    }

    private var connectState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect your Endeavor board").font(.subheadline).fontWeight(.semibold)
            Text("Paste your personal Portal token. It lives in this Mac's Keychain — never in the app, never shown back. Google sign-in replaces this once the server wires it. Until you connect, no board data is shown.")
                .font(.caption)
                .foregroundColor(.secondary)
            SecureField("Portal token", text: $tokenDraft)
            Button("Connect") {
                MacBoardSettings.token = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                tokenDraft = ""
                connected = MacBoardSettings.isConnected
                Task { await load() }
            }
            .disabled(tokenDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            Spacer()
        }
        .padding(12)
    }

    private var glanceList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let errorText {
                    Text(errorText).foregroundColor(.red).font(.caption)
                }
                if let receiptText {
                    Text(receiptText).font(.caption).foregroundColor(.secondary)
                }
                section("Blockers & decisions", blockers)
                section("Waiting on you", waiting)
                VStack(alignment: .leading, spacing: 6) {
                    Text("FULL VIEWS").font(.caption2).foregroundColor(.secondary)
                    Button("Open full Endeavor board (web, full features)") { webURL = MacBoardSettings.portalURL }
                    Button("Open Intake portal") { webURL = MacBoardSettings.intakeURL }
                    Button("Disconnect Endeavor board", role: .destructive) {
                        MacBoardSettings.token = ""
                        rows = []
                        connected = false
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: 960, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .overlay { if loading { ProgressView() } }
    }

    @ViewBuilder
    private func section(_ title: String, _ items: [MacBoardRow]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption2).foregroundColor(.secondary)
            if items.isEmpty && !loading {
                Text("Nothing here.").font(.caption).foregroundColor(.secondary)
            }
            ForEach(items) { row in
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.title).font(.subheadline).fontWeight(.medium)
                    if let next = row.next_todo, !next.isEmpty {
                        Text(next).font(.caption).foregroundColor(.secondary)
                    }
                    HStack(spacing: 8) {
                        if let due = row.due_date { Text("Due \(due)") }
                        if let owner = row.todo_owner { Text("Waiting: \(owner)") }
                        Text("#\(row.id)")
                    }
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    HStack(spacing: 12) {
                        Button("Claim") { Task { await write("/claim_rows", ["ids": [row.id]], "Claimed #\(row.id)") } }
                        Button("Release") { Task { await write("/release_rows", ["ids": [row.id]], "Released #\(row.id)") } }
                    }
                    .font(.caption)
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            rows = try await MacBoardClient().activeRows()
            allRows = (try? await MacBoardClient().allRows()) ?? rows
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }

    private func write(_ path: String, _ body: [String: Any], _ label: String) async {
        do {
            let receipt = try await MacBoardClient().write(path, body: body)
            receiptText = receipt.map { "\(label) · receipt \($0)" } ?? label
            await load()
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// Embedded portal/intake web view (persistent store, so the
/// login session survives; browser link is the fallback).
struct BoardPortalWebView: NSViewRepresentable {
    let urlString: String
    var reloadToken: Int = 0

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.loadedURL = urlString
        load(webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if reloadToken != context.coordinator.lastReloadToken {
            context.coordinator.lastReloadToken = reloadToken
            webView.reload()
            return
        }
        guard context.coordinator.loadedURL != urlString else { return }
        context.coordinator.loadedURL = urlString
        load(webView)
    }

    private func load(_ webView: WKWebView) {
        guard let url = URL(string: urlString) else { return }
        var req = URLRequest(url: url)
        req.setValue("GUS-Board/1.0 (StarTek-Portal-Agent/1.0)",
                     forHTTPHeaderField: "User-Agent")
        webView.load(req)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var loadedURL: String?
        var lastReloadToken = 0
    }
}
