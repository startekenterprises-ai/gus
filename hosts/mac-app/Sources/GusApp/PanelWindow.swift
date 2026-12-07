import SwiftUI
import WebKit

/// The operator panel, inside Settings (v0.75.0).
///
/// The panel's road into the app: a browser tab through
/// v0.51.0 (where the app's own doors to it were broken —
/// the menu opened the bare loopback address with no
/// token, landing on the panel's raw {"ok":false}
/// refusal), an in-app window in v0.52.0, and a sheet of
/// the main window in v0.72.0. The sheet is where it
/// stuck: it had no way out — no close button the
/// operator could find, no Esc, no click-away — so
/// v0.75.0 (the operator's direction) moves the panel's
/// contents into Settings as its own section, Advanced,
/// hosted right in the settings pane. Leaving is just
/// selecting anything else — another section, the rail's
/// Chat — which is exactly the exit the operator asked
/// for. The panel page itself is unchanged (the phone
/// talks to the same server, and the browser address
/// stays as an emergency fallback, typed by hand).
///
/// The webview rides the default persistent data store,
/// so the auth cookie the first load plants survives
/// across visits. The first load carries the panel token
/// in its ?t= query — the same read PanelClient makes
/// for its API calls, from ~/.gus/state/panel-token; the
/// token goes nowhere else (never printed, never
/// logged). Later path changes navigate by plain path,
/// once the cookie is planted. If the token file is
/// unreadable, the bare URL loads and the page shows its
/// own error.
struct SettingsAdvancedView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        PanelWebView(path: model.panelPath)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The panel page as a SwiftUI citizen: one WKWebView,
/// created with the token-carrying URL for its first
/// path and navigated by plain path when the requested
/// path changes (the Help pane's "Open the full help
/// page" door rides this — it sets the path and selects
/// this section; see SettingsModel.openPanelPage).
struct PanelWebView: NSViewRepresentable {
    let path: String

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        context.coordinator.loadedPath = path
        webView.load(URLRequest(url: PanelClient().panelWindowURL(path)))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        guard context.coordinator.loadedPath != path else { return }
        context.coordinator.loadedPath = path
        webView.load(URLRequest(url: PanelClient().panelPlainURL(path)))
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var loadedPath: String?
    }
}
