import AppKit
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
            if entry.connected {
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

/// Connectors (v0.93.6): search + Available/Connected
/// filter + sections (Featured, Productivity, Messaging,
/// AI agents), Muse's arrangement. Connected means a
/// real GUS connection stands today — read from the same
/// status the rest of Settings reads, never guessed.
struct SettingsConnectorsView: View {
    @ObservedObject var model: SettingsModel
    @State private var query = ""
    @State private var filter = "Available"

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
                blurb: "Inbox cleanup and replies, archive never delete. Setup is the one-time Gmail sign-in on this Mac.",
                section: "Productivity", connected: false,
                shieldByDefault: true, setupSection: nil,
                setupLabel: "Set up on this Mac"),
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

    private var visible: [ConnectorEntry] {
        entries.filter { entry in
            (filter == "Connected" ? entry.connected : true)
                && (query.isEmpty
                    || entry.name.lowercased().contains(query.lowercased())
                    || entry.blurb.lowercased().contains(query.lowercased()))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneTitle(text: "Connectors")
            Text("What GUS can reach, in one place. Connected means the connection really stands on this Mac; everything else says how it gets set up. Traffic through a connector passes Agent-Shield by default.")
                .font(.callout).foregroundColor(.secondary)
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
                            ConnectorRow(entry: entry)
                            if entry.id != rows.last?.id { Divider() }
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(GusTheme.surface))
                }
            }
        }
    }
}

/// AI Agents Orchestration (v0.93.6, Glenn): the roster
/// of other AIs GUS can call on, each Shield-protected by
/// default (persisted switch), plus saved workflow
/// definitions. Honest v1: definitions save on this Mac;
/// the runner that executes them hop-by-hop is coming —
/// nothing here pretends to run.
struct OrchestrationAgent: Identifiable {
    let id: String
    let name: String
    let blurb: String
    let status: String
}

struct SettingsOrchestrationView: View {
    @ObservedObject var model: SettingsModel
    @State private var shieldOn: [String: Bool] = [:]
    @State private var workflows: [String] = []
    @State private var newWorkflow = ""

    private let agents: [OrchestrationAgent] = [
        .init(id: "muse", name: "Muse",
              blurb: "Meta's personal agent — collaborate and hand off work.",
              status: "Set up"),
        .init(id: "dots", name: "Dots",
              blurb: "Call on Dots agents inside a workflow.",
              status: "Set up"),
        .init(id: "grokbot", name: "Grokbot",
              blurb: "Grok-powered helper for research and drafts.",
              status: "Set up"),
        .init(id: "hermes", name: "Hermes",
              blurb: "Hermes agent over the MCP front door.",
              status: "Set up"),
        .init(id: "openclaw", name: "OpenClaw",
              blurb: "OpenClaw agents, gated like any delegate.",
              status: "Set up"),
        .init(id: "cowork", name: "Cowork",
              blurb: "Claude Cowork for document and desk work.",
              status: "Set up"),
        .init(id: "delegates", name: "GUS delegates (MCP)",
              blurb: "Agents already named as delegates — the live front door.",
              status: "Live route"),
    ]

    private func shieldBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { shieldOn[id] ?? true },
            set: { value in
                shieldOn[id] = value
                UserDefaults.standard.set(
                    value, forKey: "gus.orchestration.shield.\(id)")
            })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneTitle(text: "AI Agents Orchestration")
            Text("Set GUS up like a workflow board: steps that call on, control, use, and collaborate with other AIs. Every agent is protected by Agent-Shield by default — what GUS sends out and what comes back is scanned and receipted, unless you turn that agent's switch off.")
                .font(.callout).foregroundColor(.secondary)
            ForEach(agents) { agent in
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
                    }
                    Spacer()
                    Toggle("Shield", isOn: shieldBinding(agent.id))
                        .toggleStyle(.switch)
                        .help("Agent-Shield scans everything to and from \(agent.name). On by default.")
                }
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(GusTheme.surface))
            }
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
            }
            workflows = UserDefaults.standard.stringArray(
                forKey: "gus.orchestration.workflows") ?? []
        }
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
