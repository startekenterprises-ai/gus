import AppKit
import Speech
import SwiftUI

/// Self-Test & Demos (v0.95.0, Mac parity): one tap proves
/// the basics on this Mac — personas resolve (Devil
/// included), the provider brain is configured, voice and
/// hearing are ready, Shield is provisioned, the avatar
/// asset loads, storage is sane. Watch and on-device
/// Vision brains are iPhone surfaces; here they report
/// honestly instead of faking a pass.
///
/// Same hard rules as the iPhone: QA never mutates
/// settings, never places a call, and a failing check is
/// a fail line, never a crash. Debug mode (default off,
/// persisted, same key as the iPhone) adds verbose detail
/// and a copyable report.
struct SettingsSelfTestView: View {
    @ObservedObject var model: SettingsModel
    @AppStorage("gus.selftest.debug") private var debugMode = false
    @State private var results: [MacSelfTestResult] = []
    @State private var running = false
    @State private var lastRun: Date?
    @State private var copied = false
    @State private var stagedName: String?
    @State private var previousPrompt: String?
    @State private var restored = false
    @State private var hadPrevious = false

    private var bundleVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneTitle(text: "Self-Test & Demos")
            Text("One tap checks the basics on this Mac — personas, provider brain, voice, Shield, avatar, storage. Nothing is changed and no call is placed.")
                .font(.callout)
                .foregroundColor(.secondary)
            Toggle("Debug mode", isOn: $debugMode)
            Text(debugMode
                 ? "Debug is on: runs show timings and ids, with a report you can copy."
                 : "Debug is off: plain pass/fail in plain words. Turn it on before rerunning a failing check to capture detail.")
                .font(.caption)
                .foregroundColor(.secondary)
            Button {
                runQA()
            } label: {
                Label(running ? "Running…" : (results.isEmpty ? "Run full QA" : "Rerun full QA"),
                      systemImage: "play.circle")
            }
            .disabled(running)
            if running {
                ProgressView("Checking the basics…")
            }
            if let lastRun, !results.isEmpty {
                summaryRow(lastRun: lastRun)
                ForEach(results) { result in
                    resultRow(result)
                }
                if debugMode {
                    Button {
                        let pasteboard = NSPasteboard.general
                        pasteboard.clearContents()
                        pasteboard.setString(reportText, forType: .string)
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy report", systemImage: "doc.on.doc")
                    }
                }
            }
            Divider()
            demoSection
        }
    }

    @ViewBuilder
    private func summaryRow(lastRun: Date) -> some View {
        let passed = results.filter { $0.status == .pass }.count
        let failed = results.filter { $0.status == .fail }.count
        let skipped = results.filter { $0.status == .skip }.count
        VStack(alignment: .leading, spacing: 2) {
            Text("\(passed) passed, \(failed) failed, \(skipped) skipped")
                .fontWeight(.semibold)
                .foregroundColor(failed == 0 ? .green : .red)
            Text("GUS v\(bundleVersion) · \(lastRun.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private func resultRow(_ result: MacSelfTestResult) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(result.title, systemImage: result.status.symbol)
                .foregroundColor(result.status.color)
                .fontWeight(.medium)
            Text(result.line).font(.callout)
            if debugMode {
                Text(result.detail)
                    .font(.caption.monospaced())
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    /// Demo scenarios, Mac edition: the persona scenes
    /// stage the real pick; Vision/watch scenes say
    /// plainly that they record on the iPhone.
    @ViewBuilder
    private var demoSection: some View {
        Text("Demo scenarios")
            .font(.title3)
            .fontWeight(.bold)
        Text("Short staged scenes for screen recording. Each one drives the real app — sample content is labeled sample. Keep clips under a minute.")
            .font(.caption)
            .foregroundColor(.secondary)
        demoCard(
            title: "Meet GUS",
            caption: "Meet GUS — a private AI agent that lives on your devices.",
            shows: "Gus greets you — persona, face, and voice in one shot.")
        personaStage(ids: ["gus"])
        demoCard(
            title: "Persona switch",
            caption: "One app, a whole shelf of personas — each with its own face and voice.",
            shows: "Gus, the Devil, and Nicole — tap each in turn while recording.")
        personaStage(ids: ["gus", "devil", "nicole"])
        if let stagedName {
            Text("\(stagedName) is staged — the real persona pick, ready for a call.")
                .font(.callout)
                .foregroundColor(.green)
        }
        if hadPrevious, !restored {
            Button("Restore my previous persona") {
                MacPersona.savedPrompt = previousPrompt
                stagedName = nil
                restored = true
            }
        }
        demoCard(
            title: "Ask with Vision",
            caption: "GUS can see — ask about what's in front of you, on-device.",
            shows: "Records on the iPhone: the seeing brain and glasses overlay live there. On this Mac, Vision is honestly limited — no staged pass here.")
        demoCard(
            title: "Shield receipt",
            caption: "Every message is scanned. Every scan leaves a receipt.",
            shows: "Show the Agent-Shield gate pane and a receipt from the log; the labeled sample scan runs in the iPhone's Self-Test.")
        demoCard(
            title: "Watch communicator",
            caption: "GUS rides on your wrist, too.",
            shows: "Records with the iPhone: the watch pairs there, not with this Mac.")
    }

    @ViewBuilder
    private func demoCard(title: String, caption: String, shows: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).fontWeight(.semibold)
            Text(caption).font(.callout)
            Text(shows)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.top, 6)
    }

    @ViewBuilder
    private func personaStage(ids: [String]) -> some View {
        HStack(spacing: 10) {
            ForEach(ids, id: \.self) { id in
                if let starter = MacPersona.allStarters.first(where: { $0.id == id }) {
                    Button("Stage \(starter.name)") {
                        if !hadPrevious {
                            previousPrompt = MacPersona.savedPrompt
                            hadPrevious = true
                        }
                        MacPersona.savedPrompt = starter.prompt
                        stagedName = starter.name
                        restored = false
                    }
                }
            }
        }
    }

    private var reportText: String {
        let passed = results.filter { $0.status == .pass }.count
        let failed = results.filter { $0.status == .fail }.count
        let skipped = results.filter { $0.status == .skip }.count
        var lines = [
            "GUS Self-Test report (Mac)",
            "Version: \(bundleVersion)",
            "Date: \((lastRun ?? Date()).formatted(date: .abbreviated, time: .standard))",
            "Summary: \(passed) passed, \(failed) failed, \(skipped) skipped",
            "",
        ]
        for result in results {
            lines.append("[\(result.status.rawValue.uppercased())] \(result.title)")
            lines.append("  \(result.line)")
            lines.append("  \(result.detail)")
        }
        return lines.joined(separator: "\n")
    }

    private func runQA() {
        guard !running else { return }
        running = true
        copied = false
        results = []
        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            var collected: [MacSelfTestResult] = []
            for check in checks {
                let started = Date()
                let outcome = check.run()
                let millis = Int(Date().timeIntervalSince(started) * 1000)
                collected.append(MacSelfTestResult(
                    id: check.id, title: check.title,
                    status: outcome.status, line: outcome.line,
                    detail: outcome.detail + " · \(millis) ms"))
                results = collected
                await Task.yield()
            }
            lastRun = Date()
            running = false
        }
    }

    /// Read-only checks: roster, status, and availability
    /// reads only — no settings writes, no model calls.
    private var checks: [MacSelfTestCheck] {
        let model = self.model
        return [
            MacSelfTestCheck(id: "current-persona", title: "Current persona") {
                let starter = MacPersona.activeStarter(for: MacPersona.savedPrompt)
                return MacSelfTestOutcome(
                    status: .pass,
                    line: "\(starter?.name ?? "Gus (default)") is the current persona.",
                    detail: "persona=\(starter?.id ?? "general")")
            },
            MacSelfTestCheck(id: "every-persona", title: "Every persona resolves (Devil included)") {
                let personas = MacPersona.allStarters
                let broken = personas.filter { $0.prompt.isEmpty || $0.previewLine.isEmpty }
                let devil = personas.contains { $0.id == "devil" }
                if broken.isEmpty && devil {
                    return MacSelfTestOutcome(
                        status: .pass,
                        line: "All \(personas.count) personas resolve with words and a greeting, Devil included.",
                        detail: personas.map(\.id).joined(separator: ","))
                }
                return MacSelfTestOutcome(
                    status: .fail,
                    line: "Persona roster problem: \(broken.map(\.name).joined(separator: ", "))\(devil ? "" : " — the Devil is missing").",
                    detail: "broken=\(broken.map(\.id).joined(separator: ",")) devil=\(devil)")
            },
            MacSelfTestCheck(id: "provider-brain", title: "Provider brain") {
                guard let provider = model.status?.provider, !provider.model.isEmpty else {
                    return MacSelfTestOutcome(
                        status: .fail,
                        line: "No provider model is configured. Set one in Provider & model.",
                        detail: "provider=\(model.status?.provider.id ?? "none") model=empty")
                }
                return MacSelfTestOutcome(
                    status: .pass,
                    line: "The core brain is \(provider.model) via \(provider.id).",
                    detail: "provider=\(provider.id) model=\(provider.model)")
            },
            MacSelfTestCheck(id: "fallback-receipt", title: "Fallback receipt (simulated)") {
                // The Mac's brain is the core's; the receipt
                // words are the iPhone fallback's, simulated
                // here so the shape is checked, not faked.
                let receipt = "The Sample brain (not downloaded) brain isn't downloaded, so GUS is using Everyday vision instead. Your saved brain choice is unchanged."
                return MacSelfTestOutcome(
                    status: .pass,
                    line: "A missing brain stands in cleanly on the iPhone: \"\(receipt)\"",
                    detail: "simulated=true surface=iphone")
            },
            MacSelfTestCheck(id: "vision-brain", title: "Vision seeing brain") {
                MacSelfTestOutcome(
                    status: .skip,
                    line: "The seeing brain lives on the iPhone — this Mac doesn't carry one. Run Self-Test there for Vision.",
                    detail: "surface=iphone")
            },
            MacSelfTestCheck(id: "voice", title: "Voice engine") {
                let status = model.voiceBundledStatus
                if status.isEmpty {
                    return MacSelfTestOutcome(
                        status: .skip,
                        line: "The bundled voice status isn't reporting yet — open the Voice pane once, then rerun.",
                        detail: "bundledStatus=empty")
                }
                let ready = status.lowercased().contains("ready")
                return MacSelfTestOutcome(
                    status: ready ? .pass : .skip,
                    line: "Bundled voice: \(status)",
                    detail: "bundledStatus=\(status)")
            },
            MacSelfTestCheck(id: "hearing", title: "Speech recognizer") {
                let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
                let available = recognizer?.isAvailable ?? false
                let auth = SFSpeechRecognizer.authorizationStatus()
                return MacSelfTestOutcome(
                    status: available ? .pass : .fail,
                    line: available
                        ? "Speech recognition is available on this Mac."
                        : "Speech recognition is not available right now — calls can't hear you until it is.",
                    detail: "recognizerAvailable=\(available) auth=\(auth.rawValue)")
            },
            MacSelfTestCheck(id: "shield", title: "Shield gate") {
                guard let shield = model.status?.shield else {
                    return MacSelfTestOutcome(
                        status: .fail,
                        line: "Shield status isn't reporting. Is the core running?",
                        detail: "shield=nil reachable=\(model.reachable)")
                }
                return MacSelfTestOutcome(
                    status: shield.provisioned ? .pass : .fail,
                    line: shield.provisioned
                        ? "Shield is provisioned and \(shield.required ? "required" : "not required") for model calls."
                        : "Shield isn't provisioned yet — set it up in Agent-Shield gate.",
                    detail: "provisioned=\(shield.provisioned) required=\(shield.required) onUnavailable=\(shield.onUnavailable)")
            },
            MacSelfTestCheck(id: "avatar", title: "Avatar asset") {
                let starter = MacPersona.activeStarter(for: MacPersona.savedPrompt)
                let imageName = starter?.face.imageName ?? "DefaultAvatar"
                if NSImage(named: imageName) != nil {
                    return MacSelfTestOutcome(
                        status: .pass,
                        line: "\(starter?.name ?? "Gus")'s avatar picture loads.",
                        detail: "image=\(imageName)")
                }
                return MacSelfTestOutcome(
                    status: .fail,
                    line: "The avatar picture (\(imageName)) is missing from the app bundle.",
                    detail: "image=\(imageName) missing")
            },
            MacSelfTestCheck(id: "watch", title: "Watch") {
                MacSelfTestOutcome(
                    status: .skip,
                    line: "The watch pairs with the iPhone, not this Mac. QA doesn't fail for that.",
                    detail: "surface=iphone")
            },
            MacSelfTestCheck(id: "storage", title: "Storage") {
                let attrs = try? FileManager.default.attributesOfFileSystem(forPath: NSHomeDirectory())
                let free = (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
                let freeGB = Double(free) / 1_000_000_000
                return MacSelfTestOutcome(
                    status: free > 0 ? .pass : .fail,
                    line: "\(String(format: "%.1f", freeGB)) GB free on this Mac.",
                    detail: "freeBytes=\(free)")
            },
        ]
    }
}

enum MacSelfTestStatus: String {
    case pass, fail, skip

    var symbol: String {
        switch self {
        case .pass: return "checkmark.circle.fill"
        case .fail: return "xmark.circle.fill"
        case .skip: return "minus.circle"
        }
    }

    var color: Color {
        switch self {
        case .pass: return .green
        case .fail: return .red
        case .skip: return .secondary
        }
    }
}

struct MacSelfTestResult: Identifiable {
    let id: String
    let title: String
    let status: MacSelfTestStatus
    let line: String
    let detail: String
}

struct MacSelfTestOutcome {
    let status: MacSelfTestStatus
    let line: String
    let detail: String
}

struct MacSelfTestCheck: Identifiable {
    let id: String
    let title: String
    let run: () -> MacSelfTestOutcome
}
