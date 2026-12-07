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
/// all — remains the face for every other persona and
/// for Gus with the switch off.
struct VRMFaceView: View {
    let level: Float
    let speaking: Bool
    let visemes: [VisemeSync.Segment]
    let utteranceStart: Date?
    var side: CGFloat = 232

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 12.0)) { context in
            let drive = Self.drive(
                at: context.date, speaking: speaking, level: level,
                visemes: visemes, utteranceStart: utteranceStart)
            VRMStageWebView(viseme: drive.viseme, weight: drive.weight,
                            speaking: speaking)
                .frame(width: side, height: side)
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
        .accessibilityHidden(true)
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

/// The web view that hosts the stage page, and the
/// bridge that feeds it: each SwiftUI update hands the
/// coordinator the tick's viseme/weight/speaking, and
/// the coordinator forwards only CHANGES to the page
/// (the stage interpolates between updates itself, so
/// re-sending the same word 12 times a second is waste).
/// The page answers once, through the gusVrmReady
/// handler, when the model has loaded (or failed to).
private struct VRMStageWebView: UIViewRepresentable {
    let viseme: String?
    let weight: Double
    let speaking: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        let content = WKUserContentController()
        content.add(context.coordinator, name: "gusVrmReady")
        config.userContentController = content
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        context.coordinator.webView = webView
        if let html = Self.stagePageURL() {
            webView.loadFileURL(
                html, allowingReadAccessTo: html.deletingLastPathComponent())
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.send(viseme: viseme, weight: weight, speaking: speaking)
    }

    /// The bundled stage page: beside its script and its
    /// model in the VRMStage folder when the bundle kept
    /// the folder, at the bundle root when it flattened.
    static func stagePageURL() -> URL? {
        Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "VRMStage")
            ?? Bundle.main.url(forResource: "index", withExtension: "html")
    }

    final class Coordinator: NSObject, WKScriptMessageHandler {
        weak var webView: WKWebView?
        private var ready = false
        private var lastViseme: String?
        private var lastWeight = -1.0
        private var lastSpeaking: Bool?

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "gusVrmReady" else { return }
            ready = true
            // A fresh page starts from rest: forget the
            // last-sent state so the next update re-sends.
            lastViseme = nil
            lastWeight = -1
            lastSpeaking = nil
        }

        func send(viseme: String?, weight: Double, speaking: Bool) {
            guard ready, let webView else { return }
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
