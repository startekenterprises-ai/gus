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
    var isBlockerish: Bool {
        title.uppercased().hasPrefix("BLOCKER:") || title.uppercased().hasPrefix("DECISION:")
    }
}

private struct MacBoardListResponse: Decodable { let endeavors: [MacBoardRow]? }

struct MacBoardClient {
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
        let data = try await request("/endeavors?status=Active")
        if let wrapped = try? JSONDecoder().decode(MacBoardListResponse.self, from: data),
           let rows = wrapped.endeavors { return rows }
        return try JSONDecoder().decode([MacBoardRow].self, from: data)
    }

    @discardableResult
    func write(_ path: String, body: [String: Any]) async throws -> String? {
        let data = try await request(path, method: "POST", body: body)
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let shield = json?["shield"] as? [String: Any]
        return shield?["receipt_id"] as? String
    }
}

struct BoardTabView: View {
    @AppStorage("gus.board.enabled") private var boardEnabled = true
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Board").font(.headline)
                Spacer()
                if connected {
                    Button { Task { await load() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(12)
            Divider()
            if let webURL {
                VStack(spacing: 0) {
                    HStack {
                        Button("‹ Glance") { self.webURL = nil }
                            .buttonStyle(.borderless)
                        Spacer()
                        if let url = URL(string: webURL) {
                            Link("Open in browser", destination: url)
                        }
                    }
                    .padding(8)
                    BoardPortalWebView(urlString: webURL)
                }
            } else if !connected {
                connectState
            } else {
                glanceList
            }
            Divider()
            Toggle("Board & intake tab", isOn: $boardEnabled)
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
                    Button("Open Portal (full board)") { webURL = MacBoardSettings.portalURL }
                    Button("Open Intake portal") { webURL = MacBoardSettings.intakeURL }
                    Button("Disconnect board", role: .destructive) {
                        MacBoardSettings.token = ""
                        rows = []
                        connected = false
                    }
                }
            }
            .padding(12)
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

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.loadedURL = urlString
        load(webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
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
    }
}
