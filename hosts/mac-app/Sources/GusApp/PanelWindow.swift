import AppKit
import WebKit

/// The operator panel, inside the app (v0.52.0; a sheet
/// of the main window since v0.72.0).
///
/// Through v0.51.0 the panel — jobs, approvals, the Shield
/// log and receipts, settings, the Front Door — lived only
/// in a browser tab, and the app's own doors to it were
/// broken: the menu's Open Setup Panel opened the bare
/// loopback address with no token on it, so the operator
/// landed on the panel's raw {"ok":false} refusal instead
/// of the page. v0.52.0 moved the meeting place into the
/// app: a window of this app, holding a WKWebView on the
/// default persistent data store, so the auth cookie the
/// first load plants survives across opens. The panel
/// itself is unchanged (the phone talks to the same
/// server, and the browser address stays as an emergency
/// fallback).
///
/// v0.72.0 (the operator's direction): the panel window no
/// longer floats free — it presents as a SHEET of the main
/// GUS window, inside that window's bounds, the way a
/// settings pop-up belongs to its app. The sheet is sized
/// to fit inside the main window whatever size it currently
/// is, and its close button ends the sheet instead of
/// closing the window, so the webview — and its planted
/// cookie — survive for the next open. With no main window
/// to hold it (or one already carrying a sheet), the panel
/// stands alone as a window, as it did before.
///
/// The first load carries the panel token in its ?t= query
/// — the same read PanelClient makes for its API calls,
/// from ~/.gus/state/panel-token. The token goes nowhere
/// else: never printed, never logged, and later opens
/// navigate by plain path once the cookie is planted. If
/// the token file is unreadable, the bare URL loads and
/// the page shows its own error.
final class PanelWindowPresenter: NSObject, NSWindowDelegate {
    static let shared = PanelWindowPresenter()

    private let client = PanelClient()
    private var window: NSWindow?
    private var webView: WKWebView?
    /// The main window the panel is sheeted to, while it
    /// is a sheet; nil while the panel stands alone.
    private var sheetParent: NSWindow?

    private override init() { super.init() }

    /// Present the one panel window at a panel path ("/"
    /// for the panel home, "/help" for the help page).
    /// Reused across opens: an existing window comes
    /// forward (or is sheeted again) and navigates; the
    /// window is never released on close, so the webview
    /// — and its planted cookie — survive.
    func present(path: String) {
        if let window, let webView {
            webView.load(URLRequest(url: client.panelPlainURL(path)))
            if sheetParent != nil {
                // Already up as the main window's sheet:
                // navigating is all this open asks for.
                return
            }
            if window.isVisible {
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            } else {
                attach(window)
            }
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
        window.title = "GUS Control Panel"
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.webView = webView
        self.window = window
        // The first load is the token-carrying one: it
        // plants the auth cookie in the webview's store.
        // Later opens take the reuse branch above and
        // navigate by plain path — the token does not
        // ride again.
        webView.load(URLRequest(url: client.panelWindowURL(path)))
        attach(window)
    }

    /// Sheet the panel to the main window when there is
    /// one to hold it; otherwise show it standing alone,
    /// centered, as before v0.72.0.
    private func attach(_ window: NSWindow) {
        guard let parent = sheetParentCandidate(),
              parent.attachedSheet == nil
        else {
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        // A sheet cannot be larger than the window holding
        // it: fit inside the parent's current frame with a
        // margin, up to the panel's natural 1100×800.
        let size = NSSize(
            width: min(1100, parent.frame.width - 40),
            height: min(800, parent.frame.height - 40))
        window.setContentSize(size)
        sheetParent = parent
        parent.beginSheet(window) { _ in }
        NSApp.activate(ignoringOtherApps: true)
    }

    /// The main GUS window, by preference: the key window,
    /// then the main window, then the window titled "GUS"
    /// — never the panel window itself.
    private func sheetParentCandidate() -> NSWindow? {
        if let key = NSApp.keyWindow, key !== window, key.isVisible {
            return key
        }
        if let main = NSApp.mainWindow, main !== window, main.isVisible {
            return main
        }
        return NSApp.windows.first {
            $0 !== window && $0.title == "GUS" && $0.isVisible
        }
    }

    /// The sheet's close button ends the sheet instead of
    /// closing the window — the window (and its webview)
    /// must survive for the next open. A standalone panel
    /// window closes as windows do, which with
    /// isReleasedWhenClosed = false only hides it.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let parent = sheetParent, sender === window {
            parent.endSheet(sender)
            sheetParent = nil
            return false
        }
        return true
    }
}
