import AppKit
import WebKit

/// The operator panel, inside the app (v0.52.0).
///
/// Through v0.51.0 the panel — jobs, approvals, the Shield
/// log and receipts, settings, the Front Door — lived only
/// in a browser tab, and the app's own doors to it were
/// broken: the menu's Open Setup Panel opened the bare
/// loopback address with no token on it, so the operator
/// landed on the panel's raw {"ok":false} refusal instead
/// of the page. The panel itself is unchanged (the phone
/// talks to the same server, and the browser address stays
/// as an emergency fallback); what changed is where the
/// operator meets it: a window of this app, holding a
/// WKWebView on the default persistent data store, so the
/// auth cookie the first load plants survives across opens.
///
/// The first load carries the panel token in its ?t= query
/// — the same read PanelClient makes for its API calls,
/// from ~/.gus/state/panel-token. The token goes nowhere
/// else: never printed, never logged, and later opens
/// navigate by plain path once the cookie is planted. If
/// the token file is unreadable, the bare URL loads and
/// the page shows its own error.
final class PanelWindowPresenter {
    static let shared = PanelWindowPresenter()

    private let client = PanelClient()
    private var window: NSWindow?
    private var webView: WKWebView?

    private init() {}

    /// Present the one panel window at a panel path ("/" for
    /// the panel home, "/help" for the help page). Reused
    /// across opens: an existing window comes forward and
    /// navigates; the window is never released on close, so
    /// the webview — and its planted cookie — survive.
    func present(path: String) {
        if let window, let webView {
            webView.load(URLRequest(url: client.panelPlainURL(path)))
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(
            frame: NSRect(x: 0, y: 0, width: 1100, height: 800),
            configuration: config
        )
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1100, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "GUS Panel"
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.center()
        self.webView = webView
        self.window = window
        // The first load is the token-carrying one: it plants
        // the auth cookie in the webview's store. Later opens
        // take the reuse branch above and navigate by plain
        // path — the token does not ride again.
        webView.load(URLRequest(url: client.panelWindowURL(path)))
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
