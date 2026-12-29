import SwiftUI
import WebKit

/// The VRM stage (v0.76.0 — a spike, Glenn's direction
/// after the patch mouth failed its field checks twice):
/// ONE 3D character stands in for Gus on the call screen,
/// behind the Settings → Voice "3D avatar" switch, so the
/// look can be judged side by side with the photo face in
/// the same build. The stage is a bundled web page
/// (App/VRMStage: three.js + three-vrm + one sample
/// model, all on-device, nothing fetched) hosted in a
/// transparent web view; the model is a FULL-BODY rig
/// framed tight on the head — a headshot — because that
/// is the framing to judge first. Widening the camera to
/// the whole body later is camera work, not new art.
///
/// The drive is the call's own speech data, the same
/// inputs the photo face takes: the sentence's phoneme
/// timeline names the current viseme (VisemeSync — the
/// timing that was never the problem), mapped onto the
/// VRM expression presets (aa/ih/ou/ee/oh) with the
/// shape's openness as the weight; Core speech, which has
/// no timeline, falls back to the voice level as an "aa"
/// weight, the amplitude flap's 3D cousin. Swift sends
/// ~12 updates a second; the stage smooths them at its
/// own frame rate, and runs its blink and idle motion
/// itself. The photo face — patches, ellipse, gate and
/// all — remains the face whenever the switch is off,
/// and the fallback when the stage fails. Since
/// v0.78.0 the stage stands in for EVERY persona under
/// the switch: one shared pair of models, Seed-san
/// for the male personas and the pixiv sample for the
/// female (see CallView.vrmModelFile).
///
/// v0.76.1 — the first field check came back with NO
/// face at all: the stage page loads its model with a
/// web fetch, and a page loaded from file:// is not
/// allowed to fetch its neighbours, so the model never
/// arrived and the transparent web view showed nothing.
/// Two fixes, one of them structural:
///  - the stage is now served through a private URL
///    scheme (gus-stage://) by a scheme handler reading
///    the bundled files — a real origin the page may
///    fetch from, no file:// restrictions, no network;
///  - the stage can no longer fail silently: the page
///    reports its own errors (script errors ride the
///    same handler), and if the stage has not said
///    "ready" within a few seconds the face falls back
///    to the photo face. A guest renderer never leaves
///    a hole in the call screen.
struct VRMFaceView: View {
    let level: Float
    let speaking: Bool
    let listening: Bool
    let visemes: [VisemeSync.Segment]
    let utteranceStart: Date?
    /// "head" (the headshot) or "full" (the whole body) —
    /// v0.77.0: a tap on the face flips it, the stage's
    /// camera glides, and this view grows taller and
    /// trades the circle for a rounded frame.
    let framing: String
    /// The operator's latest action ask (CallSession's
    /// noteAvatarAction) and its sequence number.
    let actionName: String?
    let actionSeq: Int
    /// Which bundled model stands on the stage (v0.78.0):
    /// "seed.vrm" (Seed-san) for the male personas,
    /// "model.vrm" (the pixiv sample) for the female —
    /// one shared pair for the whole shelf, picked by
    /// CallView from the persona's voice. The scheme
    /// handler writes this name into the stage page as
    /// it serves it, and a mid-call persona change
    /// reloads the stage with the other model.
    let modelFile: String
    var side: CGFloat = 232
    /// v0.94.12: avatar-only full-bleed — stage fills screen height (~6in on Pro Max), no 360 cap, no rounded crop.
    var fullBleed: Bool = false
    /// Auto-align eye positions (v0.92.8): the stage
    /// projects its eye bones to stage fractions
    /// (left x/y, right x/y, 0...1) ~5x/s; CallView
    /// seats the pupil/glasses pair on them.
    var onEyePositions: ((Double, Double, Double, Double) -> Void)? = nil

    @StateObject private var bridge = VRMStageBridge()

    private var stageHeight: CGFloat {
        // v0.92.7: Full body capped at 360 so the
        // composer and Vision dock stay on screen
        // (484 pushed them off the bottom);
        // Face/Upper are the square head framings.
        framing == "full" ? min(side * 1.86, fullBleed ? 980 : 360) : side
    }
    private var stageWidth: CGFloat {
        framing == "full" ? stageHeight * 0.54 : (fullBleed ? side * 1.15 : side)
    }

    var body: some View {
        Group {
            if bridge.failed {
                AvatarFaceView(level: level, speaking: speaking,
                               listening: listening, visemes: visemes,
                               utteranceStart: utteranceStart, side: side)
            } else {
                TimelineView(.periodic(from: .now, by: 1.0 / 12.0)) { context in
                    let drive = Self.drive(
                        at: context.date, speaking: speaking, level: level,
                        visemes: visemes, utteranceStart: utteranceStart)
                    VRMStageWebView(bridge: bridge, viseme: drive.viseme,
                                    weight: drive.weight, speaking: speaking,
                                    framing: framing, actionName: actionName,
                                    actionSeq: actionSeq, modelFile: modelFile)
                        .frame(width: stageWidth, height: stageHeight)
                        // Display surface only (v0.77.2): the
                        // stage takes no touches at the SwiftUI
                        // level either — the face's gestures
                        // live on an overlay in CallView, and
                        // two field builds (0.77.0, 0.77.1)
                        // proved gestures around this web view
                        // cannot be trusted to fire.
                        .allowsHitTesting(false)
                }
                .frame(width: stageWidth, height: stageHeight)
                // v0.92.8: rounded frame in EVERY framing —
                // the Upper circle mask cropped the head's
                // top corners and hid the eyes (Glenn's
                // Secret Agent shot).
                .clipShape(RoundedRectangle(cornerRadius: fullBleed ? 0 : 28))
                .animation(.easeInOut(duration: 0.45), value: framing)
            }
        }
        .accessibilityHidden(true)
        .onAppear { bridge.onEyePositions = onEyePositions }
    }

    /// The stage's word for one tick: the VRM expression
    /// name to hold (nil = relax to rest) and its weight.
    /// Pure view math, the patchFrame discipline — a
    /// timeline lookup when a sentence is known (a named
    /// sentence at ~no volume reads as rest: the lips are
    /// not actually sounding), the level bucket when it
    /// is not, and rest whenever GUS is not speaking.
    static func drive(
        at date: Date, speaking: Bool, level: Float,
        visemes: [VisemeSync.Segment], utteranceStart: Date?
    ) -> (viseme: String?, weight: Double) {
        guard speaking else { return (nil, 0) }
        if let utteranceStart, !visemes.isEmpty {
            let elapsed = date.timeIntervalSince(utteranceStart)
            let viseme = VisemeSync.viseme(at: elapsed, in: visemes)
            guard level > 0.01 else { return (nil, 0) }
            let weight = min(1, max(0, viseme.shape.openFactor))
            switch viseme {
            case .open: return ("aa", weight)
            case .wide: return ("ee", weight)
            case .round: return ("ou", weight)
            case .teeth: return ("ih", weight)
            case .small: return ("oh", weight)
            case .closed, .rest: return (nil, 0)
            }
        }
        return ("aa", Double(min(1, max(0, level))))
    }
}

/// The stage's shared state: whether it failed (the face
/// view falls back to the photo), and the scheme handler
/// that serves it (kept alive here — the web view's
/// configuration does not retain its handlers).
final class VRMStageBridge: ObservableObject {
    @Published var failed = false
    var onEyePositions: ((Double, Double, Double, Double) -> Void)? = nil
    let schemeHandler = VRMStageSchemeHandler()
}

/// Serves the bundled stage files under gus-stage:// —
/// the page, its script, and the model, looked up in the
/// VRMStage folder first and the bundle root second (the
/// same two places the loader has always checked). Only
/// the stage's own three files ride this scheme; any
/// other name is refused.
final class VRMStageSchemeHandler: NSObject, WKURLSchemeHandler {
    private let allowed: [String: String] = [
        "index.html": "text/html",
        "vrm-stage.js": "text/javascript",
        "model.vrm": "application/octet-stream",
        "seed.vrm": "application/octet-stream",
        // v0.87.0: the operator's imported model, served
        // from the app container (CustomAvatarStore),
        // never the bundle — GUS ships no imported model.
        "custom.vrm": "application/octet-stream",
    ]

    /// The model the stage page loads (v0.78.0): the page
    /// asks for "model.vrm" by name, and the handler
    /// rewrites that one word in the served page to the
    /// model the current persona calls for. Set before
    /// each page load; the web view reloads the page when
    /// it changes.
    var modelFile = "model.vrm"

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let mime = mimeType(for: url.lastPathComponent),
              let file = Self.fileURL(for: url.lastPathComponent),
              var data = try? Data(contentsOf: file) else {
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
                // Never cache the stage page (v0.86.0):
                // the handler rewrites the model name
                // into it per persona, and a cached page
                // kept the previous persona's model on
                // stage — Santa wearing the female model.
                "Cache-Control": "no-store",
            ])!
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    /// Library avatars (v0.94.2) ride avatar-<id>.vrm
    /// names, served from the app container like the
    /// imported custom model; everything else must be
    /// on the allow list.
    private func mimeType(for name: String) -> String? {
        if name.hasPrefix("avatar-"), name.hasSuffix(".vrm") {
            return "application/octet-stream"
        }
        return allowed[name]
    }

    private static func fileURL(for name: String) -> URL? {
        if name == CustomAvatarStore.stageFileName {
            return CustomAvatarStore.fileURL
        }
        if name.hasPrefix("avatar-"), name.hasSuffix(".vrm") {
            let id = String(name.dropFirst("avatar-".count)
                .dropLast(".vrm".count))
            // Ids are UUIDs we minted; refuse anything
            // path-shaped outright.
            guard id.allSatisfy({
                $0.isHexDigit || $0 == "-"
            }) else { return nil }
            return AvatarLibraryStore.fileURL(for: id)
        }
        return bundledFile(name)
    }

    static func bundledFile(_ name: String) -> URL? {
        let ns = name as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension
        return Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "VRMStage")
            ?? Bundle.main.url(forResource: base, withExtension: ext)
    }
}

/// The web view that hosts the stage page, and the
/// bridge that feeds it: each SwiftUI update hands the
/// coordinator the tick's viseme/weight/speaking, and
/// the coordinator forwards only CHANGES to the page
/// (the stage interpolates between updates itself, so
/// re-sending the same word 12 times a second is waste).
/// The page answers through the gusVrmReady handler:
/// "ready" when the model has loaded, "error: …" when
/// anything in the page failed — either way the face
/// view hears about it, and silence past the deadline
/// counts as failure too.
private struct VRMStageWebView: UIViewRepresentable {
    let bridge: VRMStageBridge
    let viseme: String?
    let weight: Double
    let speaking: Bool
    let framing: String
    let actionName: String?
    let actionSeq: Int
    /// The stage's model for this face (v0.78.0) — see
    /// VRMFaceView.modelFile.
    let modelFile: String

    func makeCoordinator() -> Coordinator { Coordinator(bridge: bridge) }

    /// The stage page request, cache-busted by model
    /// name (v0.86.0): a persona swap changes the URL,
    /// so no cache can serve the previous persona's
    /// page — and its model — again.
    static func stageRequest(modelFile: String,
                             framing: String = "upper")
        -> URLRequest {
        var request = URLRequest(url: URL(
            string: "gus-stage://stage/index.html?model=\(modelFile)&framing=\(framing)")!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        return request
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(bridge.schemeHandler, forURLScheme: "gus-stage")
        let content = WKUserContentController()
        content.add(context.coordinator, name: "gusVrmReady")
        config.userContentController = content
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        // The stage is a display surface — every input it
        // takes arrives from Swift over the bridge, so the
        // web view itself takes NO touches. Left
        // interactive (the default), it swallows the
        // face's tap and long press whole: v0.77.0's field
        // check tapped for the full body and got nothing,
        // because the tap never reached the gestures.
        webView.isUserInteractionEnabled = false
        context.coordinator.webView = webView
        bridge.schemeHandler.modelFile = modelFile
        context.coordinator.loadedModelFile = modelFile
        context.coordinator.loadedFraming = framing
        webView.load(Self.stageRequest(modelFile: modelFile,
                                       framing: framing))
        context.coordinator.armReadyDeadline()
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        // A persona change mid-call can swap the model
        // (v0.78.0): point the handler at the new file and
        // reload the page — the fresh stage starts from
        // rest and says ready again, and a stage that had
        // fallen back gets its second chance.
        context.coordinator.loadedFraming = framing
        if context.coordinator.loadedModelFile != modelFile {
            context.coordinator.loadedModelFile = modelFile
            bridge.schemeHandler.modelFile = modelFile
            if bridge.failed { bridge.failed = false }
            context.coordinator.reloadStage(webView)
        }
        context.coordinator.send(viseme: viseme, weight: weight, speaking: speaking,
                                 framing: framing, actionName: actionName,
                                 actionSeq: actionSeq)
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        private let bridge: VRMStageBridge
        weak var webView: WKWebView?
        private var ready = false
        private var lastViseme: String?
        private var lastWeight = -1.0
        private var lastSpeaking: Bool?
        private var lastFraming: String?
        private var lastActionSeq = 0
        /// The model the loaded page is running (v0.78.0);
        /// a change reloads the stage.
        var loadedModelFile = "model.vrm"
        /// Framing the page opened with (v0.94.1) — a
        /// model-swap reload reopens at the current one.
        var loadedFraming = "upper"

        init(bridge: VRMStageBridge) { self.bridge = bridge }

        /// Reload the stage page for a model swap: the
        /// ready flag drops, the deadline re-arms, and the
        /// fresh page's "ready" resets the sent state.
        func reloadStage(_ webView: WKWebView) {
            ready = false
            webView.load(VRMStageWebView.stageRequest(
                modelFile: loadedModelFile,
                framing: loadedFraming))
            armReadyDeadline()
        }

        /// The stage gets a few seconds to load its model
        /// and say so; silence past the deadline falls
        /// back to the photo face rather than leaving the
        /// call screen faceless.
        func armReadyDeadline() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
                guard let self, !self.ready else { return }
                self.bridge.failed = true
            }
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "gusVrmReady" else { return }
            let body = message.body as? String ?? ""
            if body == "ready" {
                ready = true
                captureWatchPortraitIfCustom()
                // A fresh page starts from rest: forget the
                // last-sent state so the next update re-sends.
                lastViseme = nil
                lastWeight = -1
                lastSpeaking = nil
                lastFraming = nil
                lastActionSeq = 0
            } else if body.hasPrefix("eyes:") {
                let parts = body.dropFirst(5).split(separator: ",")
                    .compactMap { Double($0) }
                if parts.count == 4 {
                    bridge.onEyePositions?(parts[0], parts[1], parts[2], parts[3])
                }
            } else if body.hasPrefix("error") {
                bridge.failed = true
            }
        }

        /// Imported-avatar wrist portrait (v0.92.3):
        /// when the operator's own model is on stage at
        /// head framing, capture a still for the Watch
        /// communicator — runtime capture of their own
        /// file, personal-use license, never bundled.
        /// Once per stage load, after the first frames
        /// settle.
        private func captureWatchPortraitIfCustom() {
            guard loadedModelFile.hasPrefix("custom.vrm")
                    || loadedModelFile.hasPrefix("avatar-"),
                  let webView else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                let config = WKSnapshotConfiguration()
                // Full-res capture (v0.100.35), not the
                // view-size thumbnail — sharp on wrist.
                config.snapshotWidth = 1024
                webView.takeSnapshot(with: config) { image, _ in
                    if let image {
                        CustomAvatarStore.shared.saveWatchPortrait(image)
                    }
                }
            }
        }

        func send(viseme: String?, weight: Double, speaking: Bool,
                  framing: String, actionName: String?, actionSeq: Int) {
            guard ready, let webView else { return }
            if framing != lastFraming {
                lastFraming = framing
                webView.evaluateJavaScript(
                    "window.gusVrm && window.gusVrm.setFraming('\(framing)')")
            }
            if actionSeq != lastActionSeq {
                lastActionSeq = actionSeq
                if let actionName {
                    webView.evaluateJavaScript(
                        "window.gusVrm && window.gusVrm.playAction('\(actionName)')")
                }
            }
            if speaking != lastSpeaking {
                lastSpeaking = speaking
                webView.evaluateJavaScript(
                    "window.gusVrm && window.gusVrm.setSpeaking(\(speaking))")
            }
            if viseme != lastViseme || abs(weight - lastWeight) > 0.02 {
                lastViseme = viseme
                lastWeight = weight
                if let viseme {
                    webView.evaluateJavaScript(
                        "window.gusVrm && window.gusVrm.setViseme('\(viseme)', \(weight))")
                } else {
                    webView.evaluateJavaScript(
                        "window.gusVrm && window.gusVrm.setViseme(null, 0)")
                }
            }
        }
    }
}
