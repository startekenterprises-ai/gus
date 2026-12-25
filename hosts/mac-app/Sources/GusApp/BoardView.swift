import Security
import SwiftUI
import WebKit

/// Endeavor board + intake portal (v0.100.1; main pane =
/// full Portal board, glance = side panel, v0.100.10) —
/// additive and toggle-gated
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


/// Excel-like board display options (v0.100.13, Glenn:
/// row 1 notes made the row overly tall; the horizontal
/// slider hides too fast). A host-gated user script styles
/// ONLY the Portal host — sign-in pages on other hosts
/// (Google/Cloudflare) never see it, and on the Portal it
/// touches presentation only: wrap on/off, row height
/// Compact (2 lines) / Normal (4) / Expanded with a
/// per-cell more/less, an always-visible thick horizontal
/// scrollbar plus fixed ◀ ▶ scroll buttons, and a sticky
/// first column. Choices persist in Settings; changing
/// them re-applies live without a reload.
enum MacBoardDisplay {
    static func script(host: String, wrap: Bool, rowHeight: String,
                       scrollbar: Bool, sticky: Bool) -> String {
        let cfg = "{host:'\(host)',wrap:\(wrap),rowHeight:'\(rowHeight)',"
            + "scrollbar:\(scrollbar),sticky:\(sticky)}"
        return "window.__gusBoardCfg=\(cfg);"
            + "if(window.__gusBoardDisplay){window.__gusBoardDisplay(window.__gusBoardCfg);}"
            + body
    }

    static func applyJS(wrap: Bool, rowHeight: String,
                        scrollbar: Bool, sticky: Bool) -> String {
        "window.__gusBoardDisplay&&window.__gusBoardDisplay("
            + "{wrap:\(wrap),rowHeight:'\(rowHeight)',"
            + "scrollbar:\(scrollbar),sticky:\(sticky)});"
    }

    private static let body = #"""
    (function(){
      if(window.__gusBoardInstalled)return;
      window.__gusBoardInstalled=true;
      var cfg=window.__gusBoardCfg||{};
      function lines(){return cfg.rowHeight==='normal'?4:2;}
      function apply(next){
        if(next){for(var k in next)cfg[k]=next[k];}
        if(cfg.host&&location.hostname!==cfg.host)return;
        var h=document.documentElement;if(!h)return;
        h.classList.toggle('gus-wrap-on',!!cfg.wrap);
        h.classList.toggle('gus-wrap-off',!cfg.wrap);
        h.classList.toggle('gus-rows-compact',cfg.rowHeight==='compact');
        h.classList.toggle('gus-rows-normal',cfg.rowHeight==='normal');
        h.classList.toggle('gus-rows-expanded',cfg.rowHeight==='expanded');
        h.classList.toggle('gus-scrollbars',!!cfg.scrollbar);
        h.classList.toggle('gus-sticky',!!cfg.sticky);
        style();clamp();buttons();
      }
      window.__gusBoardDisplay=apply;
      function style(){
        if(document.getElementById('gus-board-style'))return;
        var s=document.createElement('style');s.id='gus-board-style';
        s.textContent=[
        'html.gus-wrap-on td,html.gus-wrap-on th{white-space:normal!important;overflow-wrap:anywhere;word-break:break-word}',
        'html.gus-wrap-off td,html.gus-wrap-off th{white-space:nowrap!important;max-width:340px;overflow:hidden;text-overflow:ellipsis}',
        'html.gus-wrap-off .gus-clamp{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}',
        '.gus-clamp{display:-webkit-box;-webkit-box-orient:vertical;overflow:hidden}',
        'html.gus-rows-compact .gus-clamp{-webkit-line-clamp:2}',
        'html.gus-rows-normal .gus-clamp{-webkit-line-clamp:4}',
        'html.gus-rows-expanded .gus-clamp,html .gus-clamp.gus-open{-webkit-line-clamp:unset;display:block}',
        '.gus-more{display:block;margin-top:2px;padding:0;border:0;background:none;color:#4da3ff;font:inherit;font-size:11px;cursor:pointer}',
        'html.gus-scrollbars *{scrollbar-width:auto!important}',
        'html.gus-scrollbars *::-webkit-scrollbar{height:14px!important;width:14px!important}',
        'html.gus-scrollbars *::-webkit-scrollbar-thumb{background:rgba(140,140,140,.85);border-radius:7px;border:2px solid transparent;background-clip:padding-box}',
        'html.gus-scrollbars *::-webkit-scrollbar-track{background:rgba(140,140,140,.25)}',
        'html.gus-sticky table th:first-child,html.gus-sticky table td:first-child{position:sticky;left:0;z-index:2;background-color:color-mix(in srgb,Canvas 92%,transparent)}',
        '#gus-scroll-btns{position:fixed;right:14px;bottom:54px;z-index:2147483000;display:flex;gap:6px}',
        '#gus-scroll-btns button{width:40px;height:40px;border-radius:20px;border:1px solid rgba(140,140,140,.6);background:rgba(30,30,30,.82);color:#fff;font-size:17px;cursor:pointer}'
        ].join('\n');
        (document.head||document.documentElement).appendChild(s);
      }
      function clamp(){
        if(cfg.rowHeight==='expanded')return;
        var cells=document.querySelectorAll('table td,table th');
        cells.forEach(function(cell){
          if(cell.querySelector('button,input,select,textarea'))return;
          var wrap=cell.querySelector(':scope > .gus-clamp');
          if(!wrap){
            if((cell.textContent||'').trim().length<60)return;
            wrap=document.createElement('div');wrap.className='gus-clamp';
            while(cell.firstChild)wrap.appendChild(cell.firstChild);
            cell.appendChild(wrap);
          }
          var btn=cell.querySelector(':scope > .gus-more');
          var clipped=wrap.scrollHeight>wrap.clientHeight+4;
          if(clipped&&!btn){
            btn=document.createElement('button');btn.className='gus-more';
            btn.type='button';btn.textContent='more';
            btn.addEventListener('click',function(ev){
              ev.preventDefault();ev.stopPropagation();
              var open=wrap.classList.toggle('gus-open');
              btn.textContent=open?'less':'more';
            });
            cell.appendChild(btn);
          }else if(!clipped&&btn&&!wrap.classList.contains('gus-open')){
            btn.remove();
          }
        });
      }
      function widest(){
        var best=document.scrollingElement,bestOver=0;
        document.querySelectorAll('*').forEach(function(el){
          var over=el.scrollWidth-el.clientWidth;
          if(over>bestOver&&el.clientWidth>200){bestOver=over;best=el;}
        });
        return best;
      }
      function buttons(){
        var box=document.getElementById('gus-scroll-btns');
        var show=cfg.scrollbar&&document.querySelector('table');
        if(!show){if(box)box.style.display='none';return;}
        if(!box){
          box=document.createElement('div');box.id='gus-scroll-btns';
          [['◀',-420,'Scroll board left'],['▶',420,'Scroll board right']]
          .forEach(function(spec){
            var b=document.createElement('button');b.type='button';
            b.textContent=spec[0];b.title=spec[2];
            b.setAttribute('aria-label',spec[2]);
            b.addEventListener('click',function(){
              var el=widest();
              if(el)el.scrollBy({left:spec[1],behavior:'smooth'});
            });
            box.appendChild(b);
          });
          document.body.appendChild(box);
        }
        box.style.display='flex';
      }
      var timer=null;
      function schedule(){
        if(timer)return;
        timer=setTimeout(function(){timer=null;apply();},300);
      }
      function start(){
        apply();
        if(document.body){
          new MutationObserver(schedule).observe(document.body,
            {childList:true,subtree:true});
        }
      }
      if(document.readyState==='loading'){
        document.addEventListener('DOMContentLoaded',start);
      }else{start();}
    })();
    """#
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

/// One stats card (P1 / waiting / overdue / done / revenue),
/// shared by the side-glance banner and the top highlights
/// strip so the two surfaces can never disagree (v0.100.10).
struct MacBoardStatCard: Identifiable {
    let value: String
    let label: String
    let color: Color
    var id: String { label }
}

enum MacBoardStats {
    static func cards(from rows: [MacBoardRow]) -> [MacBoardStatCard] {
        let open = rows.filter { !$0.isDone }
        let fmt = DateFormatter(); fmt.dateFormat = "yyyy-MM-dd"
        let today = fmt.string(from: Date())
        func money(_ v: Double) -> String {
            v == 0 ? "$0" : "$" + NumberFormatter.localizedString(
                from: NSNumber(value: v), number: .decimal)
        }
        return [
            MacBoardStatCard(
                value: "\(open.filter { ($0.priority ?? 9) <= 1 }.count)",
                label: "P1 OPEN", color: .red),
            MacBoardStatCard(
                value: "\(open.filter { $0.isBlockerish }.count)",
                label: "WAITING / BLOCKED", color: .orange),
            MacBoardStatCard(
                value: "\(open.filter { ($0.due_date ?? "9999") < today }.count)",
                label: "OVERDUE", color: .primary),
            MacBoardStatCard(
                value: "\(rows.filter { $0.isDone }.count)",
                label: "DONE", color: .green),
            MacBoardStatCard(
                value: money(rows.compactMap { $0.revenuePotential }.reduce(0, +)),
                label: "REVENUE POTENTIAL", color: .primary),
            MacBoardStatCard(
                value: money(rows.compactMap { $0.revenueActual }.reduce(0, +)),
                label: "REVENUE ACTUAL", color: .green),
        ]
    }

    static func oneLine(from rows: [MacBoardRow]) -> String {
        cards(from: rows)
            .map { "\($0.value) \($0.label.lowercased())" }
            .joined(separator: " · ")
    }
}

struct MacBoardStatCardsView: View {
    let cards: [MacBoardStatCard]
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(cards) { card in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(card.value).font(.title3).fontWeight(.bold)
                            .foregroundColor(card.color)
                        Text(card.label).font(.caption2)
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

/// Top highlights strip (v0.100.10, Glenn's screenshots): the
/// board's numbers across the top of the Mac window, below
/// the chat header — P1 / waiting / overdue / done / revenue
/// cards, pull down (drag the header, or the chevron) to
/// expand into the full embedded Portal board, minimize to
/// one line, or hide. State persists
/// (`gus.board.highlightsState`: hidden / minimized /
/// expanded / full; default expanded) and so does the
/// always-at-top pin (`gus.board.highlightsAlwaysTop`,
/// default on: every section; off: Chat only). Hidden is
/// never a strand: Settings → General and the board pane
/// both bring it back.
struct BoardHighlightsStrip: View {
    var onOpenBoardMain: () -> Void = {}
    @AppStorage("gus.board.highlightsState") private var state = "expanded"
    @AppStorage("gus.board.highlightsAlwaysTop") private var alwaysTop = true
    @State private var rows: [MacBoardRow] = []
    @State private var allRows: [MacBoardRow] = []
    @State private var loading = false
    @State private var errorText: String?
    @State private var connected = MacBoardSettings.isConnected
    @State private var reloadToken = 0
    @AppStorage("gus.board.wrapNotes") private var wrapNotes = true
    @AppStorage("gus.board.rowHeight") private var rowHeight = "compact"
    @AppStorage("gus.board.alwaysScrollbar") private var alwaysScrollbar = true
    @AppStorage("gus.board.stickyFirstColumn") private var stickyFirstColumn = true

    private var statsSource: [MacBoardRow] { allRows.isEmpty ? rows : allRows }

    var body: some View {
        Group {
            if state != "hidden" {
                VStack(alignment: .leading, spacing: 6) {
                    header
                    content
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(GusTheme.surfaceMuted.opacity(0.45))
                .overlay(alignment: .bottom) { Divider() }
            }
        }
        .task { if connected { await load() } }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text("Endeavor board highlights").font(.caption).fontWeight(.semibold)
            if connected && !statsSource.isEmpty {
                Text("\(statsSource.count) rows").font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button {
                alwaysTop.toggle()
            } label: {
                Image(systemName: alwaysTop ? "pin.fill" : "pin")
            }
            .help(alwaysTop
                ? "Pinned at the top of every section. Click to show highlights in Chat only."
                : "Highlights show in Chat only. Click to pin them at the top of every section.")
            if connected {
                Button { Task { await load() } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .help("Refresh the board numbers")
            }
            if state == "full" {
                Button("Open in main pane") { onOpenBoardMain() }
            }
            if state != "minimized" {
                Button { shrinkStep() } label: {
                    Image(systemName: "chevron.up")
                }
                .help(state == "full"
                    ? "Minimize the full board back to the highlights cards"
                    : "Minimize highlights to one line")
            }
            if state != "full" {
                Button { expandStep() } label: {
                    Image(systemName: "chevron.down")
                }
                .help(state == "minimized"
                    ? "Expand highlights to the stats cards"
                    : "Pull down: expand to the full Endeavor board")
            }
            Button { state = "hidden" } label: {
                Image(systemName: "xmark")
            }
            .help("Hide highlights — Settings → General (or the board pane) brings them back")
        }
        .font(.caption)
        .buttonStyle(.borderless)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 24)
                .onEnded { value in
                    if value.translation.height > 40 {
                        expandStep()
                    } else if value.translation.height < -40 {
                        shrinkStep()
                    }
                }
        )
    }

    @ViewBuilder
    private var content: some View {
        if state == "full" {
            VStack(spacing: 4) {
                BoardPortalWebView(urlString: MacBoardSettings.portalURL,
                                   reloadToken: reloadToken,
                                   wrapNotes: wrapNotes, rowHeight: rowHeight,
                                   alwaysScrollbar: alwaysScrollbar,
                                   stickyFirstColumn: stickyFirstColumn)
                    .frame(height: 440)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                HStack {
                    Text("Full Endeavor board — filters, views, columns and buttons are the Portal's own.")
                        .font(.caption2).foregroundColor(.secondary)
                    Spacer()
                    Button("Reload board") { reloadToken += 1 }
                        .font(.caption2).buttonStyle(.borderless)
                }
            }
        } else if !connected {
            HStack(spacing: 10) {
                Text("Connect your Endeavor board to see P1, waiting, overdue, done and revenue here.")
                    .font(.caption).foregroundColor(.secondary)
                Button("Connect") { onOpenBoardMain() }
                    .font(.caption).buttonStyle(.borderless)
            }
        } else if let errorText {
            Text(errorText).font(.caption).foregroundColor(.red)
        } else if state == "minimized" {
            Text(loading && statsSource.isEmpty
                 ? "Loading board highlights…"
                 : MacBoardStats.oneLine(from: statsSource))
                .font(.caption2).foregroundColor(.secondary)
                .lineLimit(2)
        } else if loading && statsSource.isEmpty {
            Text("Loading board highlights…")
                .font(.caption).foregroundColor(.secondary)
        } else {
            MacBoardStatCardsView(cards: MacBoardStats.cards(from: statsSource))
        }
    }

    /// Pull-down steps: minimized → expanded (cards) → full
    /// (the embedded Portal board). Dragging up walks back;
    /// hiding is always the explicit ✕, never a drag.
    private func expandStep() {
        state = state == "minimized" ? "expanded" : "full"
    }

    private func shrinkStep() {
        state = state == "full" ? "expanded" : "minimized"
    }

    private func load() async {
        loading = true
        defer { loading = false }
        connected = MacBoardSettings.isConnected
        guard connected else { return }
        do {
            rows = try await MacBoardClient().activeRows()
            allRows = (try? await MacBoardClient().allRows()) ?? rows
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}

/// The board destination (v0.100.10): the MAIN pane defaults
/// to the embedded FULL Portal board web view — filters,
/// views, columns, buttons and bottom tabs are the Portal's
/// own, full features, not the native glance list. The
/// glance (blockers / waiting / claim / release, the
/// iOS-like summary) is the SIDE-PANEL mode: pop it beside
/// Chat while you talk, expand back to the full board in
/// the main pane. Intake rides the same main pane. The
/// Portal token still gates the native glance/stats; the
/// web board carries its own sign-in session.
struct BoardTabView: View {
    /// Toggle back-out hook: turning Board off returns to
    /// Chat (the rail entry disappears with the toggle).
    var onDisable: (() -> Void)? = nil
    @AppStorage("gus.board.enabled") private var boardEnabled = true
    /// Stats banner full/mini/hidden in the side glance,
    /// persisted; placement main/side (side = glance panel
    /// beside Chat).
    @AppStorage("gus.board.statsBanner") private var statsBanner = "full"
    @AppStorage("gus.board.placement") private var placement = "main"
    @AppStorage("gus.board.sideVisible") private var sideVisible = true
    @AppStorage("gus.board.highlightsState") private var highlightsState = "expanded"
    /// Main-pane surface: "portal" (the full board, the
    /// default) or "intake". Persisted, so reopening the
    /// board lands where you left it.
    @AppStorage("gus.board.mainSurface") private var mainSurface = "portal"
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
    @State private var showConnect = false
    @AppStorage("gus.board.wrapNotes") private var wrapNotes = true
    @AppStorage("gus.board.rowHeight") private var rowHeight = "compact"
    @AppStorage("gus.board.alwaysScrollbar") private var alwaysScrollbar = true
    @AppStorage("gus.board.stickyFirstColumn") private var stickyFirstColumn = true

    private var blockers: [MacBoardRow] {
        rows.filter { $0.isBlockerish || ($0.priority ?? 9) <= 1 }
            .sorted { ($0.due_date ?? "9999", $0.priority ?? 9) < ($1.due_date ?? "9999", $1.priority ?? 9) }
    }
    private var waiting: [MacBoardRow] {
        rows.filter { $0.todo_owner != nil && $0.isBlockerish }
    }
    private var statsSource: [MacBoardRow] { allRows.isEmpty ? rows : allRows }
    private var mainURL: String {
        mainSurface == "intake"
            ? MacBoardSettings.intakeURL
            : MacBoardSettings.portalURL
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
                    Text(MacBoardStats.oneLine(from: statsSource))
                        .font(.caption2).foregroundColor(.secondary)
                        .lineLimit(2)
                } else {
                    MacBoardStatCardsView(
                        cards: MacBoardStats.cards(from: statsSource))
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerBar
            Divider()
            if compact {
                statsBannerView
                if !connected || showConnect {
                    connectState
                } else {
                    glanceList
                }
            } else if showConnect {
                connectState
            } else {
                mainWebSurface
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

    private var headerBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(compact ? "Endeavor board glance" : "Endeavor board")
                    .font(.headline)
                Spacer()
                if connected {
                    Button { Task { await load() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(.borderless)
                    .help("Refresh the glance and stats")
                }
            }
            HStack(spacing: 10) {
                if compact {
                    Button("Expand to main pane") {
                        placement = "main"; onExpandMain?()
                    }
                    .help("Expand to the full Endeavor board in the main pane")
                    if statsBanner == "hidden" {
                        Button("Show stats") { statsBanner = "full" }
                    }
                } else {
                    Button {
                        mainSurface = "portal"; showConnect = false
                    } label: {
                        Text("Full board")
                            .fontWeight(mainSurface == "portal" && !showConnect
                                        ? .semibold : .regular)
                    }
                    .help("The full Portal board, embedded — filters, views, columns, buttons, bottom tabs")
                    Button {
                        mainSurface = "intake"; showConnect = false
                    } label: {
                        Text("Intake portal")
                            .fontWeight(mainSurface == "intake" && !showConnect
                                        ? .semibold : .regular)
                    }
                    Button("Pop to side panel") {
                        placement = "side"; sideVisible = true; onPopToSide?()
                    }
                    .help("Pop the glance (blockers, waiting, claim/release) to the side panel beside Chat; expand back here any time")
                    Button(connected ? "Token ✓" : "Connect token") {
                        showConnect.toggle()
                    }
                    .help("The Portal token powers the native glance and highlights; the web board above carries its own sign-in")
                    if highlightsState == "hidden" {
                        Button("Show highlights") { highlightsState = "expanded" }
                    }
                    Spacer()
                    Button { reloadToken += 1 } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help("Reload the embedded board")
                    if let url = URL(string: mainURL) {
                        Link("Open in browser", destination: url)
                    }
                }
                if compact { Spacer() }
            }
            .font(.caption).buttonStyle(.borderless)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    /// The main pane: the full Portal board (or Intake),
    /// embedded full-size by default. Without a token the
    /// web board still opens (its own sign-in); a slim bar
    /// names what the token adds and where to paste it.
    private var mainWebSurface: some View {
        VStack(spacing: 0) {
            if !connected {
                HStack(spacing: 10) {
                    Text("Full board below — sign in on the page if it asks. The glance and highlights need your Portal token.")
                        .font(.caption).foregroundColor(.secondary)
                    Button("Connect token") { showConnect = true }
                        .font(.caption).buttonStyle(.borderless)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 6)
                Divider()
            }
            BoardPortalWebView(urlString: mainURL, reloadToken: reloadToken,
                               wrapNotes: wrapNotes, rowHeight: rowHeight,
                               alwaysScrollbar: alwaysScrollbar,
                               stickyFirstColumn: stickyFirstColumn)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var connectState: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Connect your Endeavor board").font(.subheadline).fontWeight(.semibold)
            Text("Paste your personal Portal token. It lives in this Mac's Keychain — never in the app, never shown back. It powers the native glance and the highlights strip; the full web board carries its own sign-in. Google sign-in replaces this once the server wires it. Until you connect, no glance data is shown.")
                .font(.caption)
                .foregroundColor(.secondary)
            SecureField("Portal token", text: $tokenDraft)
            HStack(spacing: 10) {
                Button("Connect") {
                    MacBoardSettings.token = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    tokenDraft = ""
                    connected = MacBoardSettings.isConnected
                    showConnect = false
                    Task { await load() }
                }
                .disabled(tokenDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                if !compact {
                    Button("Back to full board") { showConnect = false }
                        .buttonStyle(.borderless)
                }
                if connected {
                    Button("Disconnect Endeavor board", role: .destructive) {
                        MacBoardSettings.token = ""
                        rows = []
                        allRows = []
                        connected = false
                    }
                    .buttonStyle(.borderless)
                }
            }
            Spacer()
        }
        .padding(12)
    }

    /// The side-panel glance: the iOS-like summary beside
    /// Chat — blockers, waiting, claim/release with receipts.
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
                    Button("Open full Endeavor board (web, full features)") {
                        mainSurface = "portal"
                        placement = "main"
                        onExpandMain?()
                    }
                    Button("Open Intake portal") {
                        mainSurface = "intake"
                        placement = "main"
                        onExpandMain?()
                    }
                    Button("Disconnect Endeavor board", role: .destructive) {
                        MacBoardSettings.token = ""
                        rows = []
                        allRows = []
                        connected = false
                    }
                }
            }
            .padding(20)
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
                            .lineLimit(rowHeight == "compact" ? 2
                                       : rowHeight == "normal" ? 4 : nil)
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
    var wrapNotes: Bool = true
    var rowHeight: String = "compact"
    var alwaysScrollbar: Bool = true
    var stickyFirstColumn: Bool = true

    private var displayKey: String {
        "\(wrapNotes)|\(rowHeight)|\(alwaysScrollbar)|\(stickyFirstColumn)"
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        // Display options ride a host-gated user script:
        // Portal host only, presentation only, sign-in
        // hosts untouched (v0.100.13).
        let host = URL(string: MacBoardSettings.portalURL)?.host ?? ""
        config.userContentController.addUserScript(WKUserScript(
            source: MacBoardDisplay.script(
                host: host, wrap: wrapNotes, rowHeight: rowHeight,
                scrollbar: alwaysScrollbar, sticky: stickyFirstColumn),
            injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.loadedURL = urlString
        context.coordinator.lastDisplayKey = displayKey
        load(webView)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        if displayKey != context.coordinator.lastDisplayKey {
            context.coordinator.lastDisplayKey = displayKey
            webView.evaluateJavaScript(MacBoardDisplay.applyJS(
                wrap: wrapNotes, rowHeight: rowHeight,
                scrollbar: alwaysScrollbar, sticky: stickyFirstColumn))
        }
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
        var lastDisplayKey = ""
    }
}
