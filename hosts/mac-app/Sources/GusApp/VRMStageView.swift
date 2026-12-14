import SwiftUI
import WebKit

/// The VRM stage on the Mac (v0.79.0): the iPhone call
/// stage's own page, script, and models, bundled into
/// the Mac app by build-dmg.sh and hosted the same way —
/// a private gus-stage:// scheme serving the bundled
/// files, a transparent web view, and a photo fallback
/// if the stage ever fails or goes silent. Glenn's
/// direction: the avatars come to the Mac too, with the
/// same shared pair — Seed-san for the male personas,
/// the pixiv sample for the female — plus the operator's
/// own brought model for Gus himself.
///
/// The drive differs from the iPhone in one honest way:
/// the Mac voice has no phoneme timeline and no playback
/// level feed, so while GUS speaks the stage gets a
/// synthetic "aa" weight — a gentle oscillation, the
/// amplitude flap's cousin — and rests when he is not
/// speaking. The stage still runs its own blink, idle,
/// and arm rest, and a click flips head ⇄ full body,
/// the same tap the iPhone uses. Voice-asked actions
/// (wave/spin/bow/nod) remain an iPhone door in this
/// build: Mac turns carry no action scan.
struct MacVRMStageView: View {
    @ObservedObject var model: DesktopModel
    /// v0.88.0: thumbnail mode — the same stage scaled
    /// into a picker chip at head framing, silent, no
    /// click-to-flip. Nil is the call stage as before.
    var thumbnailSide: CGFloat? = nil
    @StateObject private var bridge = MacVRMStageBridge()
    @AppStorage("gus.avatar.framing") private var avatarFraming = "upper"

    private var speaking: Bool {
        model.voiceInCall && model.voicePhase == "speaking"
    }

    /// The model for the seat on stage: the operator's
    /// own brought model stands in for Gus (the general
    /// seat, or the Gus persona); everyone else takes
    /// the shared pair by their voice's gender.
    private var modelFile: String {
        // v0.88.0: the imported model stands in for
        // every persona, the iPhone rule — stage and
        // thumbnail alike.
        if model.hasCustomModel {
            return "custom.vrm"
        }
        if let persona = model.activePersona {
            return persona.voiceID.hasPrefix("am_")
                || persona.voiceID.hasPrefix("bm_") ? "seed.vrm" : "model.vrm"
        }
        return model.hasCustomModel ? "custom.vrm" : "seed.vrm"
    }

    private var stageHeight: CGFloat {
        if let thumbnailSide { return thumbnailSide }
        switch avatarFraming {
        case "face": return 300
        case "full": return 400
        default: return 190
        }
    }
    private var stageWidth: CGFloat {
        if let thumbnailSide { return thumbnailSide }
        switch avatarFraming {
        case "face": return 300
        case "full": return 216
        default: return 190
        }
    }
    private func cycleFraming() {
        avatarFraming = avatarFraming == "face" ? "upper"
            : avatarFraming == "upper" ? "full" : "face"
    }

    var body: some View {
        Group {
            if bridge.failed {
                fallbackFace
            } else {
                TimelineView(.periodic(from: .now, by: 1.0 / 12.0)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    let weight = speaking
                        ? 0.34 + 0.20 * sin(t * 8.3) + 0.07 * sin(t * 13.9)
                        : 0.0
                    MacVRMStageWebView(bridge: bridge,
                                       viseme: speaking ? "aa" : nil,
                                       weight: weight,
                                       speaking: speaking,
                                       framing: thumbnailSide == nil
                                           ? avatarFraming : "head",
                                       modelFile: modelFile)
                        .frame(width: stageWidth, height: stageHeight)
                }
                .frame(width: stageWidth, height: stageHeight)
                .clipShape(AnyShape(thumbnailSide == nil && avatarFraming != "upper"
                    ? AnyShape(RoundedRectangle(cornerRadius: 24))
                    : AnyShape(Circle())))
                .overlay {
                    if thumbnailSide == nil {
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { cycleFraming() }
                    }
                }
                .animation(.easeInOut(duration: 0.45), value: avatarFraming)
            }
        }
        .help(thumbnailSide == nil
            ? "Click to cycle Face, Upper body, Full body framing."
            : "Your imported avatar")
    }

    /// The photo face the stage falls back to — the
    /// persona's portrait, or GUS's own avatar on the
    /// general seat. A guest renderer never leaves a
    /// hole in the call surface.
    @ViewBuilder
    private var fallbackFace: some View {
        if let side = thumbnailSide {
            // Thumbnail fallback is just the portrait at
            // chip size — the failure note belongs to
            // the call stage, not a 44pt circle.
            Group {
                if let persona = model.activePersona {
                    PersonaAvatarView(starter: persona, side: side)
                } else {
                    Image(nsImage: model.displayAvatarImage)
                        .resizable()
                        .frame(width: side, height: side)
                        .clipShape(Circle())
                }
            }
        } else {
        VStack(spacing: 6) {
            Group {
                if let persona = model.activePersona {
                    PersonaAvatarView(starter: persona, side: 150)
                } else {
                    Image(nsImage: model.displayAvatarImage)
                        .resizable()
                        .frame(width: 150, height: 150)
                        .clipShape(Circle())
                }
            }
            if let note = bridge.failureNote {
                Text(note)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }
        }
        .frame(minWidth: 190, minHeight: 190)
        }
    }
}

/// The stage's shared state: whether it failed (the
/// view falls back to the photo), and the scheme
/// handler that serves it (kept alive here — the web
/// view's configuration does not retain its handlers).
final class MacVRMStageBridge: ObservableObject {
    @Published var failed = false
    /// Why the stage fell back, in the stage's own
    /// words when it reported an error, or the silence
    /// note when the deadline passed — shown under the
    /// fallback portrait so a field check can read it
    /// instead of the failure staying invisible (the
    /// v0.79.0 Mac check showed a portrait and no clue).
    @Published var failureNote: String?
    /// The last checkpoint the stage reported — "boot"
    /// (the page's JS bridge is alive), "page" (the
    /// page's own scripts ran), "loading" (the load
    /// began), "renderer" (the 3D renderer exists) —
    /// so a silent stage's note can say how far it got
    /// (v0.79.3: the 0.79.2 check went silent somewhere,
    /// and this is how the next one names the spot).
    @Published var lastCheckpoint = "nothing yet"
    let schemeHandler = MacVRMStageSchemeHandler()
}

/// Serves the bundled stage files under gus-stage:// —
/// the page, its script, and the models, from the
/// VRMStage folder build-dmg.sh assembles in Resources.
/// One extra name rides the scheme: "custom.vrm", the
/// operator's own brought model, read live from the
/// desktop state folder (~/.gus/state/desktop/model.vrm)
/// rather than the bundle. Any other name is refused.
final class MacVRMStageSchemeHandler: NSObject, WKURLSchemeHandler {
    private let allowed: [String: String] = [
        "index.html": "text/html",
        "vrm-stage.js": "text/javascript",
        "model.vrm": "application/octet-stream",
        "seed.vrm": "application/octet-stream",
        "custom.vrm": "application/octet-stream",
    ]

    /// The model the stage page loads: the page asks
    /// for "model.vrm" by name, and the handler rewrites
    /// that one word in the served page to the model
    /// the current seat calls for. Set before each page
    /// load; the web view reloads the page when it
    /// changes.
    var modelFile = "seed.vrm"

    static var customModelPath: String {
        NSHomeDirectory() + "/.gus/state/desktop/model.vrm"
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let mime = allowed[url.lastPathComponent],
              var data = Self.serve(url.lastPathComponent) else {
            urlSchemeTask.didFailWithError(
                NSError(domain: "gus-stage", code: 404, userInfo: nil))
            return
        }
        if url.lastPathComponent == "index.html", modelFile != "model.vrm",
           let html = String(data: data, encoding: .utf8) {
            data = Data(html.replacingOccurrences(
                of: "gusVrmLoad(\"model.vrm\")",
                with: "gusVrmLoad(\"\(modelFile)\")").utf8)
        }
        let response = HTTPURLResponse(
            url: url, statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": mime,
                "Content-Length": "\(data.count)",
                "Access-Control-Allow-Origin": "*",
            ])!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private static func serve(_ name: String) -> Data? {
        if name == "custom.vrm" {
            return try? Data(contentsOf: URL(fileURLWithPath: customModelPath))
        }
        let ns = name as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension
        let url = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "VRMStage")
            ?? Bundle.main.url(forResource: base, withExtension: ext)
        return url.flatMap { try? Data(contentsOf: $0) }
    }
}

/// The web view that hosts the stage page, and the
/// bridge that feeds it: each SwiftUI update hands the
/// coordinator the tick's viseme/weight/speaking, and
/// the coordinator forwards only CHANGES to the page.
/// The page answers through the gusVrmReady handler —
/// "ready" when the model has loaded, "error: …" when
/// anything failed — and silence past the deadline
/// counts as failure too.
private struct MacVRMStageWebView: NSViewRepresentable {
    let bridge: MacVRMStageBridge
    let viseme: String?
    let weight: Double
    let speaking: Bool
    let framing: String
    let modelFile: String

    func makeCoordinator() -> Coordinator { Coordinator(bridge: bridge) }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(bridge.schemeHandler, forURLScheme: "gus-stage")
        let content = WKUserContentController()
        content.add(context.coordinator, name: "gusVrmReady")
        // The boot ping: a document-start script whose
        // only job is to say the page loaded and the
        // message bridge works, before any page script
        // runs — the first checkpoint (v0.79.3).
        content.addUserScript(WKUserScript(
            source: "try { window.webkit.messageHandlers.gusVrmReady.postMessage('boot'); } catch (e) {}",
            injectionTime: .atDocumentStart,
            forMainFrameOnly: true))
        config.userContentController = content
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        bridge.schemeHandler.modelFile = modelFile
        context.coordinator.loadedModelFile = modelFile
        webView.load(URLRequest(url: URL(string: "gus-stage://stage/index.html")!))
        context.coordinator.armReadyDeadline()
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        // A seat change can swap the model: point the
        // handler at the new file and reload the page —
        // the fresh stage starts from rest and says
        // ready again, and a stage that had fallen back
        // gets its second chance.
        if context.coordinator.loadedModelFile != modelFile {
            context.coordinator.loadedModelFile = modelFile
            bridge.schemeHandler.modelFile = modelFile
            if bridge.failed { bridge.failed = false; bridge.failureNote = nil }
            context.coordinator.reloadStage(webView)
        }
        context.coordinator.send(viseme: viseme, weight: weight,
                                 speaking: speaking, framing: framing)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        private let bridge: MacVRMStageBridge
        weak var webView: WKWebView?
        private var ready = false
        private var lastViseme: String?
        private var lastWeight = -1.0
        private var lastSpeaking: Bool?
        private var lastFraming: String?
        var loadedModelFile = "seed.vrm"

        init(bridge: MacVRMStageBridge) { self.bridge = bridge }

        /// The stage gets time to load its model and
        /// say so; silence past the deadline falls back
        /// to the photo face rather than leaving the
        /// call surfaceless. The Mac's deadline is
        /// generous — 25 seconds, not the phone's 8:
        /// the resident iMac is legacy Intel hardware,
        /// and the v0.79.0 field check fell back with
        /// the bundle verified whole, pointing at a
        /// slow first load rather than a missing file.
        func armReadyDeadline() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
                guard let self, !self.ready else { return }
                self.bridge.failureNote = "The 3D stage went silent after \(self.bridge.lastCheckpoint) — the portrait stands in."
                self.bridge.failed = true
            }
        }

        /// A page that never loads is silent in a way
        /// no checkpoint can describe — the navigation
        /// failures speak for it here (v0.79.3).
        func webView(_ webView: WKWebView,
                     didFailProvisionalNavigation navigation: WKNavigation!,
                     withError error: Error) {
            bridge.failureNote = "The 3D stage page failed to load: \(error.localizedDescription)"
            bridge.failed = true
        }

        func webView(_ webView: WKWebView,
                     didFail navigation: WKNavigation!,
                     withError error: Error) {
            guard !ready else { return }
            bridge.failureNote = "The 3D stage page failed to load: \(error.localizedDescription)"
            bridge.failed = true
        }

        func reloadStage(_ webView: WKWebView) {
            ready = false
            webView.load(URLRequest(url: URL(string: "gus-stage://stage/index.html")!))
            armReadyDeadline()
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "gusVrmReady" else { return }
            let body = message.body as? String ?? ""
            if body == "boot" || body == "page" || body == "loading" || body == "renderer" {
                bridge.lastCheckpoint = body
            } else if body == "ready" {
                ready = true
                lastViseme = nil
                lastWeight = -1
                lastSpeaking = nil
                lastFraming = nil
            } else if body.hasPrefix("error") {
                bridge.failureNote = "The 3D stage reported (after \(bridge.lastCheckpoint)): \(body)"
                bridge.failed = true
            }
        }

        func send(viseme: String?, weight: Double, speaking: Bool, framing: String) {
            guard ready, let webView else { return }
            if framing != lastFraming {
                lastFraming = framing
                webView.evaluateJavaScript(
                    "window.gusVrm && window.gusVrm.setFraming('\(framing)')")
            }
            if speaking != lastSpeaking {
                lastSpeaking = speaking
                webView.evaluateJavaScript(
                    "window.gusVrm && window.gusVrm.setSpeaking(\(speaking))")
            }
            let clamped = min(1, max(0, weight))
            if viseme != lastViseme || abs(clamped - lastWeight) > 0.02 {
                lastViseme = viseme
                lastWeight = clamped
                if let viseme {
                    webView.evaluateJavaScript(
                        "window.gusVrm && window.gusVrm.setViseme('\(viseme)', \(clamped))")
                } else {
                    webView.evaluateJavaScript(
                        "window.gusVrm && window.gusVrm.setViseme('aa', 0)")
                }
            }
        }
    }
}
