import AppKit
import ApplicationServices
import SwiftUI

/// v0.93.6 (Glenn): Settings in Muse's shape — Browser,
/// Connectors, Computer use, File system access, Wallet,
/// Secure credentials store, and AI Agents Orchestration
/// join the sidebar. Every pane is honest: it wires to a
/// real GUS surface where one exists (Mac bridge grants,
/// work-directory jail, Governor caps, vault status,
/// Telegram/Twilio/provider state) and says "set up" or
/// "coming" where it does not. No fake toggles, no fake
/// OAuth, no fake workflow execution.

private func jumpToSection(_ section: SettingsSection) {
    NotificationCenter.default.post(
        name: .gusOpenSettings, object: nil,
        userInfo: ["section": section.rawValue])
}

/// One catalog row, Muse-connectors style: name, one
/// plain line, state, and whether its traffic passes
/// Agent-Shield by default.
struct ConnectorEntry: Identifiable {
    let id: String
    let name: String
    let blurb: String
    let section: String
    let connected: Bool
    let shieldByDefault: Bool
    /// Real in-app setup route, when one exists.
    let setupSection: SettingsSection?
    let setupLabel: String
}

struct ConnectorRow: View {
    let entry: ConnectorEntry
    /// v0.100.4: Gmail's setup lives in this pane (below the
    /// catalog), so its row button opens that section instead
    /// of jumping to another Settings section.
    var onGmailSetup: (() -> Void)? = nil
    /// v0.100.26: Microsoft's setup also lives in this pane.
    var onMicrosoftSetup: (() -> Void)? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.name).fontWeight(.medium)
                Text(entry.blurb)
                    .font(.callout)
                    .foregroundColor(.secondary)
                if entry.shieldByDefault {
                    Label("Agent-Shield protected by default",
                          systemImage: "shield.fill")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            Spacer()
            if entry.id == "microsoft", let onMicrosoftSetup {
                if entry.connected {
                    Text("Connected")
                        .font(.callout).fontWeight(.medium)
                        .foregroundColor(.green)
                }
                Button(entry.connected ? "Manage" : "Set up") { onMicrosoftSetup() }
            } else if entry.id == "gmail", let onGmailSetup {
                if entry.connected {
                    Text("Connected")
                        .font(.callout).fontWeight(.medium)
                        .foregroundColor(.green)
                }
                Button(entry.connected ? "Manage" : "Set up") { onGmailSetup() }
            } else if entry.connected {
                Text("Connected")
                    .font(.callout).fontWeight(.medium)
                    .foregroundColor(.green)
            } else if let target = entry.setupSection {
                Button(entry.setupLabel) { jumpToSection(target) }
            } else {
                Text(entry.setupLabel)
                    .font(.callout)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 6)
    }
}

/// v0.100.6 (Glenn field): connector permission
/// preflight. Adding Gmail (or any connector) is the
/// moment to surface the Mac grants GUS needs for
/// screen-driving work — Accessibility + Screen
/// Recording — with the system popup and a deep link,
/// instead of a task dying later on mac.observe.
/// Honest scope, stated in the card: Gmail itself
/// needs NO Mac permission (it runs through the Gmail
/// connector, never the screen); these grants are for
/// driving other apps. Status rechecks when the app
/// becomes active again (returning from System
/// Settings) and on demand.
struct MacPermissionPreflight: View {
    @State private var tick = 0
    private var accessibilityGranted: Bool { AXIsProcessTrusted() }
    private var screenGranted: Bool { CGPreflightScreenCaptureAccess() }
    var allGranted: Bool { accessibilityGranted && screenGranted }

    var body: some View {
        let _ = tick // recheck dependency
        return VStack(alignment: .leading, spacing: 8) {
            Text(allGranted
                 ? "Mac permissions: Accessibility and Screen Recording granted ✓"
                 : "Mac permissions GUS still needs")
                .font(.headline)
            Text("Gmail and the other connectors work without these — mail runs through the connector, never the screen. Accessibility and Screen Recording are for GUS driving other apps on this Mac. Granting now means a task never dies on a missing permission later.")
                .font(.callout).foregroundColor(.secondary)
            grantRow("Accessibility", granted: accessibilityGranted,
                     detail: "See and drive other apps (press, type, scroll).") {
                Self.promptAccessibility()
            }
            grantRow("Screen Recording", granted: screenGranted,
                     detail: "Screenshots in observations. Optional, but asked for up front.") {
                Self.promptScreenRecording()
            }
            if !accessibilityGranted {
                // v0.100.6 (Glenn field): GUS already showed
                // ON in Accessibility yet AXIsProcessTrusted
                // was false — a stale TCC grant from a
                // previous (ad-hoc-signed) build. Toggling
                // does not fix that; remove/re-add does.
                Text("Already ON in System Settings but still not granted here? That is a stale grant from a previous GUS build — untoggling/retoggling will not fix it. In Privacy & Security → Accessibility: select GUS, click the minus button to remove it, then click plus and re-add GUS.app. Then Re-check.")
                    .font(.callout).foregroundColor(.orange)
            }
            Text("Identity asking: \(Bundle.main.bundleIdentifier ?? "unknown bundle id") · \(Bundle.main.bundleURL.path) · helper Contents/Helpers/GusMacHost (com.startekenterprises.gus.machost). The grant must name this GUS.app.")
                .font(.caption).foregroundColor(.secondary)
            HStack {
                Spacer()
                Button("Re-check") { tick += 1 }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(GusTheme.surface))
        .onReceive(NotificationCenter.default.publisher(
            for: NSApplication.didBecomeActiveNotification)) { _ in
            tick += 1
        }
    }

    private func grantRow(_ title: String, granted: Bool,
                          detail: String,
                          grant: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).fontWeight(.medium)
                    Text(granted ? "✓ Granted" : "✗ Not granted")
                        .foregroundColor(granted ? .green : .orange)
                }
                Text(detail).font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if !granted {
                Button("Grant…") { grant() }
            }
        }
    }

    /// Fire the system Accessibility popup (once per
    /// app identity) and deep-link the exact pane.
    static func promptAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt
            .takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openPane("com.apple.preference.security?Privacy_Accessibility")
    }

    static func promptScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        openPane("com.apple.preference.security?Privacy_ScreenCapture")
    }

    private static func openPane(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Called when a connector setup opens (Gmail Set
    /// up / Add an account): if a grant is missing, pop
    /// the system prompt for it right then — Glenn's
    /// "get this to pop-up when adding gmail/other
    /// connectors" — instead of failing a task later.
    static func promptIfMissing() {
        if !AXIsProcessTrusted() {
            promptAccessibility()
        } else if !CGPreflightScreenCaptureAccess() {
            promptScreenRecording()
        }
    }
}

/// Connectors (v0.93.6): search + Available/Connected
/// filter + sections (Featured, Productivity, Messaging,
/// AI agents), Muse's arrangement. Connected means a
/// real GUS connection stands today — read from the same
/// status the rest of Settings reads, never guessed.
struct SettingsConnectorsView: View {
    @ObservedObject var model: SettingsModel
    @State private var query = ""
    @State private var filter = "Available"
    /// v0.100.4 (Glenn field): Set up/Manage opened the
    /// Gmail section below the catalog, off-screen — the
    /// click looked dead. Scroll to it and flash a
    /// highlight so the eye lands where the action went.
    // Audit: other rows jump to their own Settings
    // section or are plain "Coming" text — Gmail was
    // the only row opening content below the fold.
    @State private var gmailHighlighted = false
    static let gmailSectionID = "connectors-gmail-section"
    static let microsoftSectionID = "connectors-microsoft-section"
    static let gmailSetupID = "connectors-gmail-setup"

    private var entries: [ConnectorEntry] {
        let s = model.status
        let telegram = s?.settings.telegramConfigured ?? false
        let provider = s?.provider
        let delegates = (model.detail?.delegates.isEmpty == false)
        return [
            ConnectorEntry(id: "telegram", name: "Telegram",
                blurb: "Message GUS and approve work from Telegram.",
                section: "Featured", connected: telegram,
                shieldByDefault: true, setupSection: .telegram,
                setupLabel: "Set up"),
            ConnectorEntry(id: "twilio", name: "Phone line (Twilio)",
                blurb: "GUS answers calls as your receptionist.",
                section: "Featured", connected: model.phoneEnabled,
                shieldByDefault: true, setupSection: .phone,
                setupLabel: "Set up"),
            ConnectorEntry(id: "provider", name: "Model provider",
                blurb: provider.map { "Thinking with \($0.id) · \($0.model), under your own key." }
                    ?? "The brain GUS thinks with, under your own key.",
                section: "Featured", connected: provider != nil,
                shieldByDefault: true, setupSection: .provider,
                setupLabel: "Set up"),
            ConnectorEntry(id: "gmail", name: "Gmail",
                blurb: gmailBlurb,
                section: "Productivity",
                connected: (model.gmail?.accounts.contains { $0.connected } ?? false)
                    || (model.gmail?.legacyConnected ?? false),
                shieldByDefault: true, setupSection: nil,
                setupLabel: "Set up"),
            ConnectorEntry(id: "microsoft", name: "Microsoft (OneDrive · SharePoint · Outlook)",
                blurb: microsoftBlurb,
                section: "Productivity",
                connected: model.microsoft?.connected ?? false,
                shieldByDefault: true, setupSection: nil,
                setupLabel: "Set up"),
            ConnectorEntry(id: "calendar", name: "Google Calendar",
                blurb: "Scheduling and bookings. Not wired yet — GUS will say so rather than pretend.",
                section: "Productivity", connected: false,
                shieldByDefault: true, setupSection: nil,
                setupLabel: "Coming"),
            ConnectorEntry(id: "drive", name: "Google Drive",
                blurb: "Files and documents. Not wired yet.",
                section: "Productivity", connected: false,
                shieldByDefault: true, setupSection: nil,
                setupLabel: "Coming"),
            ConnectorEntry(id: "delegates", name: "Delegates (MCP front door)",
                blurb: "Other agents hand GUS work in gated, Shield-scanned conversations.",
                section: "AI agents", connected: delegates,
                shieldByDefault: true, setupSection: .delegates,
                setupLabel: "Set up"),
            ConnectorEntry(id: "orchestration", name: "AI Agents Orchestration",
                blurb: "Workflows that call on Muse, Dots, Grokbot, Hermes, OpenClaw, Cowork — Shield first, every hop.",
                section: "AI agents", connected: false,
                shieldByDefault: true, setupSection: .orchestration,
                setupLabel: "Open"),
        ]
    }

    private var gmailBlurb: String {
        let names = (model.gmail?.accounts ?? [])
            .filter { $0.connected }.map { $0.label }
        if !names.isEmpty {
            return "Connected: \(names.joined(separator: ", ")). Inbox cleanup and replies, archive never delete."
        }
        if model.gmail?.legacyConnected == true {
            return "Connected (single account on file). Add named accounts below for multi-account."
        }
        return "Inbox cleanup and replies, archive never delete. One-time setup on this Mac, below."
    }

    private var microsoftBlurb: String {
        if model.microsoft?.connected == true {
            let who = model.microsoft?.account ?? "your account"
            return "Connected: \(who). GUS works alongside Copilot in your OneDrive, SharePoint, and Outlook — receipted, never replacing them."
        }
        if model.microsoft?.configured == true {
            return "Client ID saved — one tap to connect your Hotmail or work account below."
        }
        return "OneDrive, SharePoint, and Outlook alongside Copilot. One-time Entra app setup below, then browser sign-in."
    }

    private func scrollToMicrosoft(_ proxy: ScrollViewProxy) {
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.35)) {
                proxy.scrollTo(Self.microsoftSectionID, anchor: .top)
            }
        }
    }

    private var visible: [ConnectorEntry] {
        entries.filter { entry in
            (filter == "Connected" ? entry.connected : true)
                && (query.isEmpty
                    || entry.name.lowercased().contains(query.lowercased())
                    || entry.blurb.lowercased().contains(query.lowercased()))
        }
    }

    var body: some View {
        ScrollViewReader { proxy in
            connectorsContent(proxy: proxy)
        }
    }

    private func scrollToGmail(_ proxy: ScrollViewProxy,
                               setup: Bool = false) {
        gmailHighlighted = true
        // Let the setup form lay out first, then scroll —
        // scrolling in the same tick targets the old height.
        DispatchQueue.main.async {
            withAnimation(.easeInOut(duration: 0.35)) {
                proxy.scrollTo(setup ? Self.gmailSetupID
                                     : Self.gmailSectionID,
                               anchor: .top)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            withAnimation(.easeOut(duration: 0.4)) {
                gmailHighlighted = false
            }
        }
    }

    @ViewBuilder
    private func connectorsContent(proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneTitle(text: "Connectors")
            Text("What GUS can reach, in one place. Connected means the connection really stands on this Mac; everything else says how it gets set up. Traffic through a connector passes Agent-Shield by default.")
                .font(.callout).foregroundColor(.secondary)
            MacPermissionPreflight()
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.secondary)
                TextField("Search connectors", text: $query)
                    .textFieldStyle(.plain)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(GusTheme.surfaceMuted))
            Picker("", selection: $filter) {
                Text("Available").tag("Available")
                Text("Connected").tag("Connected")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if visible.isEmpty {
                Text(filter == "Connected"
                     ? "Nothing connected yet — switch to Available to set something up."
                     : "No connectors match “\(query)”.")
                    .font(.callout).foregroundColor(.secondary)
            }
            ForEach(["Featured", "Productivity", "Messaging", "AI agents"], id: \.self) { section in
                let rows = visible.filter { $0.section == section }
                if !rows.isEmpty {
                    Text(section).font(.headline)
                        .padding(.top, 6)
                    VStack(spacing: 0) {
                        ForEach(rows) { entry in
                            ConnectorRow(entry: entry, onGmailSetup: {
                                MacPermissionPreflight.promptIfMissing()
                                model.gmailShowSetup = true
                                scrollToGmail(proxy)
                            }, onMicrosoftSetup: {
                                model.microsoftShowSetup = true
                                scrollToMicrosoft(proxy)
                            })
                            if entry.id != rows.last?.id { Divider() }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(GusTheme.surface))
                }
            }
            // v0.100.1 (Glenn): app permissions beside
            // Telegram/Gmail — Messages is a channel you
            // hunt for under Communications, not under
            // File system access. Same bindings, same
            // persistence; UI moved only.
            Divider()
            GmailSection(model: model,
                         highlighted: gmailHighlighted,
                         onSetupOpened: {
                             scrollToGmail(proxy, setup: true)
                         })
                .id(Self.gmailSectionID)
            Divider()
            MicrosoftSection(model: model)
                .id(Self.microsoftSectionID)
            Divider()
            AppPermissionsSection(model: model)
        }
    }
}

/// AI Agents Orchestration — the governance view
/// (v0.94.19, Glenn): Shield as the SMB control tower.
/// "Every AI in your company, one screen, receipts for
/// everything." Each agent row names its owner (editable,
/// persisted on this Mac), its permissions in plain words
/// (the Governor caps are the core's real caps, read from
/// status — company-wide, never dressed up as per-agent),
/// its Shield switch, and receipts / last activity ONLY
/// where real local data exists: GUS's core scan receipts
/// come from the real timeline; the other AIs have run
/// nothing through Shield here yet and say "No receipts
/// yet" rather than inventing activity. Workflow
/// definitions still only save — the runner is coming,
/// and nothing pretends to execute.
struct OrchestrationAgent: Identifiable {
    let id: String
    let name: String
    let blurb: String
    let status: String
    /// Plain-words permissions/access summary — what
    /// this agent can actually reach today, honestly.
    let access: String
}

struct SettingsOrchestrationView: View {
    @ObservedObject var model: SettingsModel
    @State private var shieldOn: [String: Bool] = [:]
    @State private var owners: [String: String] = [:]
    @State private var workflows: [String] = []
    @State private var newWorkflow = ""
    @State private var receipts: [PanelTimelineEntry] = []
    @State private var receiptsLoaded = false
    @State private var receiptsFailed = false

    private let agents: [OrchestrationAgent] = [
        .init(id: "gus", name: "GUS (this Mac)",
              blurb: "Your agent on this Mac — jobs, chat, tools, delegates.",
              status: "Live",
              access: "Tools and files inside the grants you set here — work folders, Mac bridge, approvals."),
        .init(id: "muse", name: "Muse",
              blurb: "Meta's personal agent — collaborate and hand off work.",
              status: "Set up",
              access: "No tools or files granted yet — not connected."),
        .init(id: "dots", name: "Dots",
              blurb: "Call on Dots agents inside a workflow.",
              status: "Set up",
              access: "No tools or files granted yet — not connected."),
        .init(id: "grokbot", name: "Grokbot",
              blurb: "Grok-powered helper for research and drafts.",
              status: "Set up",
              access: "No tools or files granted yet — not connected."),
        .init(id: "hermes", name: "Hermes",
              blurb: "Hermes agent over the MCP front door.",
              status: "Set up",
              access: "Reaches GUS only through the gated MCP front door, once named a delegate."),
        .init(id: "openclaw", name: "OpenClaw",
              blurb: "OpenClaw agents, gated like any delegate.",
              status: "Set up",
              access: "Reaches GUS only through the gated MCP front door, once named a delegate."),
        .init(id: "cowork", name: "Cowork",
              blurb: "Claude Cowork for document and desk work.",
              status: "Set up",
              access: "No tools or files granted yet — not connected."),
        .init(id: "delegates", name: "GUS delegates (MCP)",
              blurb: "Agents already named as delegates — the live front door.",
              status: "Live route",
              access: "The live MCP front door: gated conversations under the Governor caps and approval policy."),
    ]

    /// The Governor caps, real from core status —
    /// company-wide for GUS work, labeled as such.
    private var governorLine: String {
        guard let caps = model.status?.settings.caps else {
            return "Governor caps: the core hasn't answered yet — caps live in Spend caps."
        }
        return "Governor cap (company-wide, set in Spend caps): "
            + "\(GusFormat.usdCap(caps.maxUsdPerTask)) / task · "
            + "\(GusFormat.usdCap(caps.maxUsdPerDay)) / day · "
            + "\(GusFormat.usdCap(caps.maxUsdPerMonth)) / month"
    }

    /// Delegates row extras, real counts from core detail.
    private var delegatesLine: String {
        let named = model.detail?.delegates
            .reduce(0) { $0 + $1.delegates.count }
        let folders = model.status?.settings.macWorkDirs
        var parts: [String] = []
        if let named {
            parts.append("\(named) delegate\(named == 1 ? "" : "s") named")
        }
        if let folders {
            parts.append("\(folders) work folder\(folders == 1 ? "" : "s") granted")
        }
        return parts.isEmpty
            ? "Delegate and work-folder counts load from the core."
            : parts.joined(separator: " · ")
    }

    /// Receipts / last activity, real data only: GUS's
    /// core scan receipts are real (the timeline); no
    /// other agent's work is attributed in that log yet,
    /// so no count is invented for them.
    private func activityLine(_ agent: OrchestrationAgent) -> String {
        guard agent.id == "gus" else {
            return "No receipts yet — nothing has run through Shield for this agent on this Mac."
        }
        if receiptsFailed {
            return "Receipts live in the core log — the core didn't answer just now."
        }
        guard receiptsLoaded else {
            return "Loading receipts from the core…"
        }
        guard let last = receipts.first else {
            return "No receipts yet — receipts appear here when Shield scans work on this Mac."
        }
        let when = Date(timeIntervalSince1970: last.ts / 1000)
            .formatted(date: .abbreviated, time: .shortened)
        return "\(receipts.count) Shield receipt\(receipts.count == 1 ? "" : "s") in the core log · last activity \(when)"
    }

    private func shieldBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { shieldOn[id] ?? true },
            set: { value in
                shieldOn[id] = value
                UserDefaults.standard.set(
                    value, forKey: "gus.orchestration.shield.\(id)")
            })
    }

    private func ownerBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { owners[id] ?? "Owner" },
            set: { value in
                owners[id] = value
                UserDefaults.standard.set(
                    value, forKey: "gus.orchestration.owner.\(id)")
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneTitle(text: "AI Agents Orchestration")
            Text("Every AI in your company, one screen, receipts for everything.")
                .font(.headline)
            Text("The governance view: who owns each agent, what it can reach, whether Agent-Shield scans it both ways, and the receipts to prove it. Switches and owners save on this Mac; an agent with no receipts says so plainly.")
                .font(.callout).foregroundColor(.secondary)
            Text(governorLine)
                .font(.callout).foregroundColor(.secondary)
            ForEach(agents) { agent in
                GovernanceAgentCard(
                    agent: agent,
                    access: agent.id == "delegates"
                        ? agent.access + " " + delegatesLine + "."
                        : agent.access,
                    activity: activityLine(agent),
                    shieldOn: shieldBinding(agent.id),
                    owner: ownerBinding(agent.id),
                    shieldNote: agent.id == "gus" ? gusShieldNote : nil,
                    showShieldToggle: agent.id != "gus")
            }
            Divider()
            Text("Receipts — newest first").font(.headline)
            receiptsFeed
            Divider()
            Text("Workflows").font(.headline)
            Text("Saved workflow definitions live on this Mac. The runner that executes them step by step is coming — saving a definition today does not run anything, and GUS won't pretend otherwise.")
                .font(.callout).foregroundColor(.secondary)
            if workflows.isEmpty {
                Text("No workflows saved yet. Name one below — e.g. “Inbox triage: GUS → Muse → Shield receipt”.")
                    .font(.callout).foregroundColor(.secondary)
            } else {
                ForEach(workflows, id: \.self) { name in
                    HStack {
                        Label(name, systemImage: "point.3.connected.trianglepath.dotted")
                        Spacer()
                        Button("Delete") {
                            workflows.removeAll { $0 == name }
                            UserDefaults.standard.set(
                                workflows, forKey: "gus.orchestration.workflows")
                        }
                    }
                }
            }
            HStack {
                TextField("Workflow name and steps", text: $newWorkflow)
                    .textFieldStyle(.roundedBorder)
                Button("Save workflow") {
                    let name = newWorkflow.trimmingCharacters(
                        in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    workflows.append(name)
                    UserDefaults.standard.set(
                        workflows, forKey: "gus.orchestration.workflows")
                    newWorkflow = ""
                }
            }
            Button("Open Delegates (the live MCP front door)") {
                jumpToSection(.delegates)
            }
        }
        .onAppear {
            for agent in agents {
                let key = "gus.orchestration.shield.\(agent.id)"
                shieldOn[agent.id] = UserDefaults.standard.object(
                    forKey: key) as? Bool ?? true
                owners[agent.id] = UserDefaults.standard.string(
                    forKey: "gus.orchestration.owner.\(agent.id)")
                    ?? "Owner"
            }
            workflows = UserDefaults.standard.stringArray(
                forKey: "gus.orchestration.workflows") ?? []
            loadReceipts()
        }
    }

    /// GUS's own Shield state is the core's, read-only
    /// here — Protection owns that switch; this row
    /// reports it, never copies it.
    private var gusShieldNote: String {
        guard let shield = model.status?.shield else {
            return "Core Shield state loads from the core — Protection owns that switch."
        }
        if !shield.provisioned {
            return "Shield is not provisioned on the core yet — set it up in Protection."
        }
        return shield.required
            ? "Shield is required by the core (Protection owns that switch)."
            : "Shield is provisioned but not required by the core (Protection owns that switch)."
    }

    @ViewBuilder
    private var receiptsFeed: some View {
        if receiptsFailed {
            Text("The core didn't answer, so no receipts can be shown — they live in the core log, and this view won't invent them. Open the Shield log once the core is back.")
                .font(.callout).foregroundColor(.secondary)
        } else if !receiptsLoaded {
            Text("Loading receipts from the core…")
                .font(.callout).foregroundColor(.secondary)
        } else if receipts.isEmpty {
            Text("No receipts yet. When Shield scans work on this Mac — messages in, replies and tool calls out — each scan writes a receipt, and the newest land here.")
                .font(.callout).foregroundColor(.secondary)
        } else {
            ForEach(Array(receipts.prefix(20))) { entry in
                GovernanceReceiptLine(entry: entry)
            }
            if receipts.count > 20 {
                Text("Showing the newest 20 of \(receipts.count) receipts — the full log lives in the Shield log.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    /// Real core receipts: the Watch timeline's scan
    /// entries (the same feed the secure log renders),
    /// newest first as the panel sends them.
    private func loadReceipts() {
        model.client.get("/api/watch/timeline",
                         as: [PanelTimelineEntry].self) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let entries):
                    receipts = entries.filter {
                        $0.categoryKey == "scan" || $0.receiptId != nil
                    }
                    receiptsLoaded = true
                    receiptsFailed = false
                case .failure:
                    receiptsFailed = true
                    receiptsLoaded = true
                }
            }
        }
    }
}

/// One governance card (v0.94.19): name + status +
/// Shield switch, owner (editable), permissions,
/// receipts/activity. Split out so the pane's body
/// stays small for the type checker.
struct GovernanceAgentCard: View {
    let agent: OrchestrationAgent
    let access: String
    let activity: String
    @Binding var shieldOn: Bool
    @Binding var owner: String
    let shieldNote: String?
    /// GUS itself shows no switch here: the core owns
    /// that state and Protection flips it — a copied
    /// toggle would pretend. Other agents keep theirs.
    let showShieldToggle: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(agent.name).fontWeight(.medium)
                    Text(agent.status)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Text(agent.blurb)
                    .font(.callout).foregroundColor(.secondary)
                HStack(spacing: 6) {
                    Text("Owner")
                        .font(.caption).foregroundColor(.secondary)
                    TextField("Owner", text: $owner)
                        .font(.caption)
                        .textFieldStyle(.plain)
                        .frame(maxWidth: 180)
                }
                Text("Permissions: \(access)")
                    .font(.caption).foregroundColor(.secondary)
                if let shieldNote {
                    Text(shieldNote)
                        .font(.caption).foregroundColor(.secondary)
                }
                Text(activity)
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            if showShieldToggle {
                Toggle("Shield", isOn: $shieldOn)
                    .toggleStyle(.switch)
                    .help("Agent-Shield scans everything to and from \(agent.name). On by default.")
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(GusTheme.surface))
    }
}

/// One receipt in the governance feed (v0.94.19) — the
/// timeline's own plain-language line, newest first.
struct GovernanceReceiptLine: View {
    let entry: PanelTimelineEntry

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.line)
                    .font(.callout)
                    .foregroundColor(entry.isFlagged ? .orange : .primary)
                Text(Date(timeIntervalSince1970: entry.ts / 1000),
                     style: .time)
                    .font(.caption).foregroundColor(.secondary)
            }
            Spacer()
            Label("Shield", systemImage: "shield.fill")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(GusTheme.surface))
    }
}

/// Browser (v0.93.6): the honest surface — GUS browses
/// through the Mac bridge's screen, Shield-scanned;
/// there is no separate browser engine to configure yet.
struct SettingsBrowserView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsPaneTitle(text: "Browser")
            Text("GUS uses this Mac's real browser through Computer use — it sees the page on screen, and what it reads and sends passes Agent-Shield. There is no separate built-in browser to configure yet; when one lands, its settings will live here.")
                .font(.callout).foregroundColor(.secondary)
            Button("Open Computer use") { jumpToSection(.computerUse) }
            Button("Open Protection") { jumpToSection(.protection) }
        }
    }
}

/// Computer use (v0.93.6): screen observation and
/// driving — the Mac bridge grants, named plainly.
struct SettingsComputerUseView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsPaneTitle(text: "Computer use")
            Text("Lets GUS see this Mac's screen and drive other apps — press, type, scroll — inside the grants you give it. Screen observation is the Accessibility and Screen Recording permissions; both live in Mac bridge, with their real granted/not-granted state.")
                .font(.callout).foregroundColor(.secondary)
            Button("Open Mac bridge (grants)") { jumpToSection(.macBridge) }
            Button("Open File system access") { jumpToSection(.fileSystem) }
        }
    }
}

/// File system access (v0.93.6): the work-directory
/// jail, read from the same detail Mac bridge reads.
struct SettingsFileSystemView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsPaneTitle(text: "File system access")
            Text("The folders GUS may touch. Outside them, every file path and shell working directory parks for your approval — the jail is the point.")
                .font(.callout).foregroundColor(.secondary)
            if let d = model.detail {
                if d.macWorkDirs.isEmpty {
                    Text("No work directories on file — everything parks for approval until you name at least one in policy.json.")
                        .foregroundColor(.secondary)
                } else {
                    ForEach(d.macWorkDirs, id: \.self) { dir in
                        Label(dir, systemImage: "folder")
                            .font(.system(.callout, design: .monospaced))
                    }
                }
                Text("Shell allowlist: \(d.macShellAllowlist.isEmpty ? "none" : d.macShellAllowlist.joined(separator: ", "))")
                    .font(.callout).foregroundColor(.secondary)
            } else {
                Text("Loading…").foregroundColor(.secondary)
            }
            Text("Read-only here: the list lives in ~/.gus/state/policy.json (mac.workDirs) and is re-read on every action, so an edit lands live.")
                .font(.caption).foregroundColor(.secondary)
            Button("Reveal policy.json in Finder") {
                model.reveal(NSHomeDirectory() + "/.gus/state/policy.json")
            }
            // v0.100.1 (Glenn): Mail/Messages/Notes app
            // permissions moved to Connectors — they are
            // communications channels, not folders. This
            // pane is folders only.
            Text("Mail, Messages, and Notes permissions live in Connectors now.")
                .font(.caption).foregroundColor(.secondary)
            Button("Open Connectors") { jumpToSection(.connectors) }
        }
    }
}

/// App permissions (v0.96.0; moved to Connectors
/// v0.100.1, Glenn): Mail/Messages/Notes each Off,
/// Read only, or Read and interact. Default Off. Enforced in
/// the policy classifier; data paths not connected yet say so.
struct AppPermissionsSection: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("App permissions").font(.headline)
            Text("When you turn an app Off here, GUS is blocked from touching it — the policy gate denies those actions outright. Read only lets GUS look but never send or change. Read and interact still parks sends for your approval.")
                .font(.callout).foregroundColor(.secondary)
            appRow("Mail.app", icon: "envelope", selection: $model.appPermMail,
                   detail: "Read only: GUS can read your mail. Read and interact: GUS can also draft and, with your approval, send. (Apple Mail data path not connected yet — the gate is live, the reader lands separately. Gmail has its own connector permissions.)")
            appRow("Messages.app", icon: "message", selection: $model.appPermMessages,
                   detail: "Connected on this Mac: Read only lets GUS read recent messages with a person (Full Disk Access may be asked). Read and interact lets GUS send on your behalf — every send parks for your approval of the exact recipient and text, is Shield-scanned, and leaves a receipt below.")
            messagesConnectedSection
            Toggle("Share new messages with GUS", isOn: $model.shareNewMessages)
                .disabled(model.appPermMessages == "off")
                .onChange(of: model.shareNewMessages) { _, _ in model.saveAppPermissions() }
            Text("Off: GUS reads Messages only when you ask. On: each new message you send or receive is shared with GUS. Needs Messages permission above.")
                .font(.caption).foregroundColor(.secondary)
            appRow("Notes.app", icon: "note.text", selection: $model.appPermNotes,
                   detail: "Read only: GUS can read your notes. Read and interact: GUS can also create and edit notes. (Notes data path not connected yet — the gate is live, the reader lands separately.)")
        }
    }

    @ViewBuilder
    private var messagesConnectedSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let im = model.detail?.imessage {
                Label(im.detail, systemImage: im.sendReady ? "checkmark.circle" : "exclamationmark.circle")
                    .font(.caption).foregroundColor(.secondary)
            }
            Text("Test send to yourself").fontWeight(.medium)
            HStack {
                TextField("Your own number, e.g. +1…", text: $model.imessageTestHandle)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                Button("Send test…") { model.imessageConfirming = true }
                    .disabled(model.appPermMessages != "interact" || model.imessageTestHandle.isEmpty)
            }
            if model.appPermMessages != "interact" {
                Text("Set Messages to Read and interact above to enable the test send.")
                    .font(.caption).foregroundColor(.secondary)
            }
            Text("Most AI agents can't show you this receipt. GUS can.")
                .font(.callout).fontWeight(.semibold)
            if let receipts = model.detail?.imessage?.receipts, !receipts.isEmpty {
                ForEach(receipts) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(r.action) → \(r.handleMasked) · \(r.outcome)")
                            .font(.caption).fontWeight(.medium)
                        Text("Shield: \(r.shieldVerdict)\(r.approvalId.map { " · approval \($0)" } ?? "") · \(r.detail)")
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                Button("Copy latest receipt") {
                    if let r = receipts.first {
                        let line = "GUS receipt \(r.id): \(r.action) to \(r.handleMasked), outcome \(r.outcome), Shield: \(r.shieldVerdict). Most AI agents can't show you this receipt. GUS can."
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(line, forType: .string)
                    }
                }
            } else {
                Text("No Messages receipts yet — the test send creates the first one.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .confirmationDialog("Send a GUS test iMessage to \(model.imessageTestHandle)?",
                            isPresented: $model.imessageConfirming) {
            Button("Approve and send") { model.imessageTestSend() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("GUS sends from this Mac via Messages.app, Shield-scanned, and the receipt appears below.")
        }
    }

    private func appRow(_ title: String, icon: String, selection: Binding<String>, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(title, systemImage: icon).fontWeight(.medium)
                Spacer()
                Picker("", selection: selection) {
                    Text("Off").tag("off")
                    Text("Read only").tag("read")
                    Text("Read and interact").tag("interact")
                }
                .labelsHidden()
                .frame(width: 190)
                .onChange(of: selection.wrappedValue) { _, _ in model.saveAppPermissions() }
            }
            Text(detail).font(.caption).foregroundColor(.secondary)
        }
    }
}

/// Wallet (v0.93.6): GUS holds no card — the wallet is
/// the Governor's spend caps and today's spend, named
/// honestly instead of a fake payment surface.
struct SettingsWalletView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsPaneTitle(text: "Wallet")
            Text("GUS holds no card and no balance. What it spends is model calls under your own provider key, capped by the Governor — this is that wallet, honestly.")
                .font(.callout).foregroundColor(.secondary)
            if let s = model.status {
                SettingsRow(title: "Spent today",
                            value: String(format: "$%.2f", s.spendTodayUsd))
                SettingsRow(title: "Spent this month",
                            value: String(format: "$%.2f", s.spendMonthUsd))
                SettingsRow(title: "Budget profile",
                            value: (s.budgetProfile ?? "standard").capitalized)
            } else {
                Text("Loading…").foregroundColor(.secondary)
            }
            Button("Open Spend caps") { jumpToSection(.caps) }
            Button("Open Protection") { jumpToSection(.protection) }
        }
    }
}

/// Secure credentials store (v0.93.6): vault status —
/// keys live in the vault/Keychain, never shown here.
struct SettingsSecureStoreView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsPaneTitle(text: "Secure credentials store")
            Text("API keys and tokens live in GUS's vault on this Mac — encrypted at rest, never shown back, never in chat or logs. This pane reports what's stored, not the secrets themselves.")
                .font(.callout).foregroundColor(.secondary)
            if let s = model.status {
                SettingsRow(title: "Provider key",
                            value: s.settings.providerKey == "stored"
                                ? "Stored in vault"
                                : s.settings.providerKey == "not-required"
                                    ? "Not required (local model)"
                                    : "Missing — add it in Provider & model")
                SettingsRow(title: "Telegram token",
                            value: s.settings.telegramConfigured
                                ? "Stored in vault" : "Not set up")
            } else {
                Text("Loading…").foregroundColor(.secondary)
            }
            Button("Open Provider & model") { jumpToSection(.provider) }
            Button("Open Data controls") { jumpToSection(.dataControls) }
        }
    }
}

/// Utilities (v0.96.3) — Easter eggs with receipts: keep-awake /
/// mouse jiggler and type-into-console (paste where paste fails).
struct SettingsUtilitiesView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsPaneTitle(text: "Utilities")
            Text("Small Mac-core helpers, AutoHotkey-style — named, timed, and receipted, never hidden.")
                .font(.callout).foregroundColor(.secondary)
            keepAwakeSection
            Divider()
            typeTextSection
            Divider()
            receiptsSection
        }
    }

    @ViewBuilder
    private var keepAwakeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Keep awake / mouse jiggler").font(.headline)
            Text("While on, this Mac will not display-sleep or lock. It auto-stops at the duration you pick.")
                .font(.callout).foregroundColor(.secondary)
            if let u = model.detail?.utilities {
                Label(u.detail, systemImage: u.active ? "cup.and.saucer.fill" : "cup.and.saucer")
                    .font(.caption).foregroundColor(.secondary)
            }
            HStack {
                TextField("Minutes", text: $model.keepAwakeMinutes)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 80)
                Text("minutes").foregroundColor(.secondary)
                Toggle("1px mouse jiggle", isOn: $model.keepAwakeJiggle)
                Button("Start") { model.utilitiesKeepAwake("start") }
                Button("Stop") { model.utilitiesKeepAwake("stop") }
            }
        }
    }

    @ViewBuilder
    private var typeTextSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Type into console").font(.headline)
            Text("Paste where paste fails (VMware/KVM consoles): GUS counts down 3 seconds so you can click into the console, then types as real keystrokes. Needs Accessibility permission for GUS. Vault secrets are refused; credential-looking text needs the extra confirm below.")
                .font(.callout).foregroundColor(.secondary)
            TextEditor(text: $model.typeTextDraft)
                .frame(minHeight: 70)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            Toggle("This may be credential-like — type it anyway (extra confirm)",
                   isOn: $model.typeCredentialConfirmed)
                .font(.caption)
            HStack {
                Button("Type this text…") { model.typeTextConfirming = true }
                    .disabled(model.typeTextDraft.isEmpty)
                Button("Type my clipboard…") { model.utilitiesTypeText(source: "clipboard") }
            }
            Text("\(model.typeTextDraft.count) chars — the receipt stores a hash and length, never the text.")
                .font(.caption).foregroundColor(.secondary)
        }
        .confirmationDialog("Type \(model.typeTextDraft.count) chars into the focused app?",
                            isPresented: $model.typeTextConfirming) {
            Button("Type after 3s countdown") { model.utilitiesTypeText(source: "") }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Click into your console during the countdown. Secret-guarded and receipted by hash.")
        }
    }

    @ViewBuilder
    private var receiptsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Utility receipts").font(.headline)
            if let receipts = model.detail?.utilities?.receipts, !receipts.isEmpty {
                ForEach(receipts) { r in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(r.action) · \(r.outcome)\(r.targetApp.map { " → \($0)" } ?? "")")
                            .font(.caption).fontWeight(.medium)
                        Text(r.detail).font(.caption).foregroundColor(.secondary)
                    }
                }
            } else {
                Text("No utility receipts yet — start keep-awake or type something and the first one lands here.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }
}

/// Gmail (v0.100.4, Glenn): the real setup pane behind the
/// Productivity row — guided Google steps in plain words,
/// fields that go straight to the vault (never shown back),
/// multi-account with default send-from, per-account
/// Once/Always/Never permissions, background sync, and
/// disconnect per account plus Disconnect all. Hard lines
/// are stated, not toggled: deletes, bulk, and first-time
/// recipients always prompt; Shield + receipts on sends.
struct GmailSection: View {
    @ObservedObject var model: SettingsModel
    var highlighted: Bool = false
    var onSetupOpened: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Gmail").font(.headline)
                Spacer()
                Button(model.gmailShowSetup ? "Hide setup" : "Add an account") {
                    if !model.gmailShowSetup {
                        MacPermissionPreflight.promptIfMissing()
                    }
                    model.gmailShowSetup.toggle()
                    if model.gmailShowSetup { onSetupOpened?() }
                }
            }
            accountsList
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Sent-by-GUS signature with signup link", isOn: $model.gmailSignatureEnabled)
                TextField("Signature text", text: $model.gmailSignatureText)
                TextField("Signup link", text: $model.gmailSignatureUrl)
                Button("Save signature") { model.gmailSaveSignature() }
                Text("Added by default on directed sends and replies, plain and HTML. Never on bulk mail over 20 recipients.")
                    .font(.caption).foregroundColor(.secondary)
            }
            if model.gmailShowSetup {
                MacPermissionPreflight()
                GmailSetupForm(model: model)
                    .id(SettingsConnectorsView.gmailSetupID)
            }
            hardLines
            if let gmail = model.gmail,
               !gmail.accounts.isEmpty || gmail.legacyConnected {
                Button("Disconnect all Gmail accounts", role: .destructive) {
                    model.gmailDisconnectAllConfirming = true
                }
                .confirmationDialog(
                    "Disconnect all Gmail accounts?",
                    isPresented: $model.gmailDisconnectAllConfirming) {
                    Button("Disconnect all", role: .destructive) {
                        model.gmailDisconnectAll()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This removes the vault credential for: \(disconnectAllNames). GUS will no longer read or send mail for any of them. Receipted.")
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(highlighted ? GusTheme.surfaceMuted : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(highlighted ? Color.accentColor : Color.clear,
                    lineWidth: 2))
    }

    private var disconnectAllNames: String {
        var names = (model.gmail?.accounts ?? []).map { $0.label }
        if model.gmail?.legacyConnected == true {
            names.append("legacy single account")
        }
        return names.isEmpty ? "no accounts" : names.joined(separator: ", ")
    }

    @ViewBuilder
    private var accountsList: some View {
        if let gmail = model.gmail {
            if gmail.accounts.isEmpty && !gmail.legacyConnected {
                Text("Not connected. No credential on file means GUS makes zero Gmail requests. Add an account to set one up.")
                    .font(.callout).foregroundColor(.secondary)
            }
            if gmail.legacyConnected && gmail.accounts.isEmpty {
                Text("Connected: single account on file (legacy credential). It keeps working; add a named account below to get multi-account, permissions, and disconnect controls.")
                    .font(.callout).foregroundColor(.secondary)
            }
            ForEach(gmail.accounts) { account in
                GmailAccountCard(model: model, account: account)
            }
        } else {
            Text("Loading Gmail accounts from the core…")
                .font(.callout).foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private var hardLines: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Hard lines — no toggle switches these off:")
                .font(.caption).fontWeight(.semibold)
            ForEach(model.gmail?.hardLines ?? [], id: \.self) { line in
                Label(line, systemImage: "lock.fill")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }
}

/// One connected Gmail account: status, default send-from,
/// test, permissions, background sync, disconnect.
struct GmailAccountCard: View {
    @ObservedObject var model: SettingsModel
    let account: PanelGmailAccounts.Account
    @State private var permissions: [String: String]
    @State private var backgroundSync: Bool
    @State private var showPermissions = false

    init(model: SettingsModel, account: PanelGmailAccounts.Account) {
        self.model = model
        self.account = account
        _permissions = State(initialValue: account.permissions)
        _backgroundSync = State(initialValue: account.backgroundSync)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(account.label).fontWeight(.medium)
                if let email = account.email {
                    Text(email).font(.caption).foregroundColor(.secondary)
                }
                if account.isDefault {
                    Text("Default send-from")
                        .font(.caption).fontWeight(.semibold)
                        .foregroundColor(.green)
                }
                Spacer()
                Text(account.connected ? "Connected" : "Credential missing")
                    .font(.callout)
                    .foregroundColor(account.connected ? .green : .orange)
            }
            HStack(spacing: 10) {
                Button("Test connection") { model.gmailTest(account.id) }
                if !account.isDefault {
                    Button("Make default") { model.gmailSetDefault(account.id) }
                }
                Button(showPermissions ? "Hide permissions" : "Permissions") {
                    showPermissions.toggle()
                }
                Spacer()
                Button("Disconnect", role: .destructive) {
                    model.gmailDisconnectConfirmingId = account.id
                }
            }
            if showPermissions {
                GmailPermissionsEditor(
                    permissions: $permissions,
                    backgroundSync: $backgroundSync)
                Button("Save permissions") {
                    model.gmailSavePermissions(
                        account, permissions: permissions,
                        backgroundSync: backgroundSync)
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(GusTheme.surface))
        .confirmationDialog(
            "Disconnect \(account.label)?",
            isPresented: Binding(
                get: { model.gmailDisconnectConfirmingId == account.id },
                set: { if !$0 { model.gmailDisconnectConfirmingId = nil } })) {
            Button("Disconnect \(account.label)", role: .destructive) {
                model.gmailDisconnect(account.id)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes only this account's credential from the vault. Other accounts keep working. Receipted.")
        }
    }
}

/// Muse-shaped permission rows: Read, Write/delete,
/// Background sync. Each is Once / Always / Never.
struct GmailPermissionsEditor: View {
    @Binding var permissions: [String: String]
    @Binding var backgroundSync: Bool

    private let readRows: [(String, String)] = [
        ("readDrafts", "Drafts"), ("readLabels", "Labels"),
        ("readFilters", "Filters"), ("accessEmails", "Access emails"),
        ("searchEmails", "Search emails"),
    ]
    private let writeRows: [(String, String)] = [
        ("draftEmails", "Draft emails"), ("sendEmails", "Send emails"),
        ("unsubscribeEmails", "Unsubscribe"), ("manageLabels", "Manage labels"),
        ("markRead", "Mark as read"), ("importEmails", "Import emails"),
        ("moveTrash", "Move to/from trash"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Read").font(.caption).fontWeight(.semibold)
            ForEach(readRows, id: \.0) { row in permissionRow(row) }
            Text("Write / delete").font(.caption).fontWeight(.semibold)
            ForEach(writeRows, id: \.0) { row in permissionRow(row) }
            Toggle("Background sync (scheduled cleanup checks this account)",
                   isOn: $backgroundSync)
                .font(.callout)
            Text("Once = ask every time. Always = proceed without asking (still Shield-scanned and receipted). Never = refuse outright. Deletes, bulk actions, and first-time recipients always prompt regardless.")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    private func permissionRow(_ row: (String, String)) -> some View {
        HStack {
            Text(row.1).font(.callout)
            Spacer()
            Picker("", selection: Binding(
                get: { permissions[row.0] ?? "once" },
                set: { permissions[row.0] = $0 })) {
                Text("Once").tag("once")
                Text("Always").tag("always")
                Text("Never").tag("never")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 210)
        }
    }
}

/// The guided setup form. Steps in plain words; the three
/// secret fields go straight to the vault on Connect and
/// are cleared from the form immediately.
struct GmailSetupForm: View {
    @ObservedObject var model: SettingsModel
    @State private var showAdvanced = false
    @State private var showManual = false

    private var clientConfigured: Bool {
        model.gmail?.oauthClientConfigured == true
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add a Gmail account").fontWeight(.semibold)
            if clientConfigured {
                Text("Tap below and your browser pops open to Google's account chooser. Pick the account, approve, done — nothing to fill in here. GUS never sees your Google password; the credential Google hands back goes straight into the vault on this Mac and is never shown back.")
                    .font(.callout).foregroundColor(.secondary)
                Button(model.gmailConnecting
                       ? "Waiting for the browser…"
                       : "Add an account — choose in browser") {
                    model.gmailConnectInBrowser()
                }
                .disabled(model.gmailConnecting)
                .buttonStyle(.borderedProminent)
            } else {
                Text("One-time Google setup first (about ten minutes, once ever — not per account): GUS needs its own Google OAuth client so the browser account chooser can hand it a credential. Create it once, paste its ID and secret under Advanced, and from then on Add an account is just: browser pops, pick the account, done.")
                    .font(.callout).foregroundColor(.secondary)
                steps
                Button("I created the OAuth client — paste it in Advanced") {
                    showAdvanced = true
                }
                .buttonStyle(.borderedProminent)
            }
            if let gmailError = model.gmailConnectError {
                Text(gmailError)
                    .font(.callout)
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(Color.orange.opacity(0.12)))
            }
            DisclosureGroup("Advanced — one-time OAuth client", isExpanded: $showAdvanced) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(clientConfigured
                         ? "A StarTek OAuth client is on file in the vault. Pasting a new one replaces it (accounts already connected keep working until their next refresh). Use the copy icon beside the secret in Google's console — never select the masked asterisks; that copies the asterisks, not the secret."
                         : "Paste the Desktop-app OAuth client's ID and secret once. They go straight to the vault, are cleared from this form, and are never shown back. Important: use the copy icon beside the secret in Google's console — never select the masked asterisks; that copies the asterisks, not the secret, and the connect will fail.")
                        .font(.caption).foregroundColor(.secondary)
                    SecureField("OAuth client ID", text: $model.gmailOAuthClientId)
                        .textFieldStyle(.roundedBorder)
                    SecureField("OAuth client secret", text: $model.gmailOAuthClientSecret)
                        .textFieldStyle(.roundedBorder)
                    if model.gmailOAuthClientSecret.contains("*")
                        || model.gmailOAuthClientSecret.contains("•") {
                        Text("That looks like the masked asterisks from Google's console, not the secret. Click the copy icon beside the secret there and paste again.")
                            .font(.caption).foregroundColor(.orange)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Save one-time setup") { model.gmailSaveOAuthClient() }
                        .disabled(model.gmailOAuthClientId.isEmpty
                            || model.gmailOAuthClientSecret.isEmpty
                            || model.gmailOAuthClientSecret.contains("*")
                            || model.gmailOAuthClientSecret.contains("•")
                            || model.gmailOAuthClientSecret.count < 16)
                }
                .padding(.top, 6)
            }
            DisclosureGroup("Advanced — manual paste fallback", isExpanded: $showManual) {
                manualForm.padding(.top, 6)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(GusTheme.surface))
    }

    @ViewBuilder
    private var manualForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("No browser flow? Paste a refresh token you minted yourself (OAuth Playground, scope https://www.googleapis.com/auth/gmail.modify, signed in as the mailbox). Values go straight to the vault and are cleared immediately.")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 10) {
                TextField("Account label (e.g. StarTek)", text: $model.gmailLabel)
                    .textFieldStyle(.roundedBorder)
                TextField("Mailbox address", text: $model.gmailEmail)
                    .textFieldStyle(.roundedBorder)
            }
            SecureField("Client ID", text: $model.gmailClientId)
                .textFieldStyle(.roundedBorder)
            SecureField("Client secret", text: $model.gmailClientSecret)
                .textFieldStyle(.roundedBorder)
            SecureField("Refresh token", text: $model.gmailRefreshToken)
                .textFieldStyle(.roundedBorder)
            Toggle("Make this the default send-from account",
                   isOn: $model.gmailMakeDefault)
                .font(.callout)
            Button("Connect account") { model.gmailAddAccount() }
                .disabled(model.gmailClientId.isEmpty
                    || model.gmailClientSecret.isEmpty
                    || model.gmailRefreshToken.isEmpty
                    || (model.gmailLabel.isEmpty && model.gmailEmail.isEmpty))
        }
    }

    @ViewBuilder
    private var steps: some View {
        VStack(alignment: .leading, spacing: 4) {
            step(1, "console.cloud.google.com → create a project (any name, e.g. GUS Mail).")
            step(2, "APIs & Services → Library → enable the Gmail API.")
            step(3, "OAuth consent screen → External → fill the basics → Publish app (status: In production). If it stays in Testing, Google expires credentials after 7 days.")
            step(4, "Credentials → Create credentials → OAuth client ID → Desktop app. Copy the client ID, and the client secret with the copy icon beside it — do not select the masked asterisks.")
            step(5, "Paste them under Advanced below and save. That is the whole one-time setup — every account after that is the browser chooser.")
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(n).").font(.callout).fontWeight(.semibold)
            Text(text).font(.callout).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}


/// Microsoft (v0.100.26, Glenn): OneDrive, SharePoint, and
/// Outlook alongside Copilot. Few choices up front: status in
/// plain words, Connect/Disconnect, and — only until it is
/// done — the one-time Entra client-ID setup with exact steps.
/// The refresh token goes straight to the vault and is never
/// shown back; the client ID is not a secret.
struct MicrosoftSection: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Microsoft").font(.headline)
                Spacer()
                if model.microsoft?.connected == true {
                    Button("Test connection") { model.microsoftTest() }
                    Button("Disconnect", role: .destructive) {
                        model.microsoftDisconnectConfirming = true
                    }
                } else if model.microsoft?.configured == true {
                    Button(model.microsoftConnecting
                           ? "Waiting for the browser…"
                           : "Connect — choose in browser") {
                        model.microsoftConnectInBrowser()
                    }
                    .disabled(model.microsoftConnecting)
                    .buttonStyle(.borderedProminent)
                }
            }
            statusLine
            scopeWords
            if model.microsoft?.connected != true {
                setupBlock
            }
            if let err = model.microsoftConnectError {
                Text(err)
                    .font(.callout)
                    .foregroundColor(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10)
                        .fill(Color.orange.opacity(0.12)))
            }
            hardLines
        }
        .padding(12)
        .confirmationDialog(
            "Disconnect Microsoft?",
            isPresented: $model.microsoftDisconnectConfirming) {
            Button("Disconnect", role: .destructive) {
                model.microsoftDisconnect()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the Microsoft credential from the vault. GUS will no longer read OneDrive/SharePoint or send Outlook mail. The client ID stays saved for a one-tap reconnect. Receipted.")
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        if let ms = model.microsoft {
            if ms.connected {
                Text("Connected: \(ms.account ?? "your Microsoft account"). GUS can list/read OneDrive and SharePoint files and search/send Outlook mail — directed, Shield-scanned, receipted.")
                    .font(.callout).foregroundColor(.secondary)
            } else if ms.configured {
                Text("Client ID saved, no account connected yet. Tap Connect — your browser pops open to Microsoft's account chooser; pick your Hotmail or work account and approve. GUS never sees your Microsoft password.")
                    .font(.callout).foregroundColor(.secondary)
            } else {
                Text("Not configured yet — paste the Entra app client ID below first (one-time, about ten minutes). Until then GUS makes zero Microsoft requests and says so plainly.")
                    .font(.callout).foregroundColor(.secondary)
            }
        } else {
            Text("Loading Microsoft status from the core…")
                .font(.callout).foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private var scopeWords: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("What connecting allows, in plain words:")
                .font(.caption).fontWeight(.semibold)
            ForEach(model.microsoft?.scopeWords ?? [], id: \.self) { line in
                Label(line, systemImage: "checkmark.circle")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    @ViewBuilder
    private var setupBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.microsoft?.configured != true {
                steps
            }
            HStack(spacing: 10) {
                TextField("Application (client) ID", text: $model.microsoftClientId)
                    .textFieldStyle(.roundedBorder)
                Button(model.microsoft?.configured == true
                       ? "Replace client ID" : "Save client ID") {
                    model.microsoftSaveClientId()
                }
                .disabled(model.microsoftClientId
                    .trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text("The client ID is not a secret — there is no client secret to paste. GUS proves itself with PKCE, and the refresh token Microsoft hands back goes straight into the vault.")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
            .fill(GusTheme.surface))
    }

    @ViewBuilder
    private var steps: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("One-time Entra app setup")
                .fontWeight(.semibold)
            step(1, "portal.azure.com → Microsoft Entra ID → App registrations → New registration. Name: GUS.")
            step(2, "Supported account types: Accounts in any organizational directory and personal Microsoft accounts.")
            step(3, "Redirect URI: platform Mobile and desktop applications, URI http://localhost:53682/callback — exactly that.")
            step(4, "Register, then copy the Application (client) ID from the Overview page and paste it below.")
            step(5, "API permissions → Add a permission → Microsoft Graph → Delegated: User.Read, Files.ReadWrite.All, Sites.ReadWrite.All, Mail.ReadWrite, Mail.Send. (openid/profile/offline_access come with sign-in.)")
            step(6, "Authentication → Advanced settings → Allow public client flows: Yes. Save. Then tap Connect above.")
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text("\(n).").font(.callout).fontWeight(.semibold)
            Text(text).font(.callout).foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var hardLines: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Hard lines — no toggle switches these off:")
                .font(.caption).fontWeight(.semibold)
            ForEach(model.microsoft?.hardLines ?? [], id: \.self) { line in
                Label(line, systemImage: "lock.fill")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }
}
