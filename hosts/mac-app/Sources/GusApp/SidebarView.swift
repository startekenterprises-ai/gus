import AppKit
import AVFoundation
import SwiftUI

/// The right sidebar (v0.10.1): three tabs, where the pre-tab
/// sidebar stacked identity over approvals over history in one
/// long scroll —
///
///   Activity  — what GUS has been doing: the jobs feed.
///   Approvals — the parked queue as Approve/Deny cards, with
///               the resolution history beneath (the sidebar's
///               original centerpiece; every history entry
///               carries its job id, traceable to the job's
///               settlement receipt in the Jobs view).
///   Identity  — who this GUS is: the customizable avatar and
///               name, live status, the Memory summary, and
///               the voice summary.
///
/// v0.11.0: the avatar + name live in a FIXED HEADER above the
/// tabs (the Muse app's arrangement), so who this GUS is
/// stays visible on every tab; the Identity tab keeps the
/// editors (photo, name) that change them — voice is edited
/// in Settings → Voice (v0.20.0).
///
/// Nothing here is a second source of truth: every tab renders
/// the model's polled state, and the rail's Approvals section
/// still exists for the narrow window, where this sidebar
/// folds away.
struct SidebarView: View {
    @ObservedObject var model: DesktopModel
    @State private var tab: Tab = .activity

    enum Tab {
        case activity, approvals, identity
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            identityHeader
            Divider()
            tabBar
            Divider()
            switch tab {
            case .activity:
                ActivityTabView(model: model)
            case .approvals:
                ApprovalsTabView(model: model)
            case .identity:
                IdentityTabView(model: model)
            }
        }
        .frame(width: 304)
        .background(GusTheme.surfaceMuted.opacity(0.55))
    }

    /// The fixed identity header (v0.11.0): the avatar and the
    /// display name, pinned above the tabs so identity never
    /// vanishes when the operator switches to Activity or
    /// Approvals — the v0.10.1 layout kept both inside the
    /// Identity tab alone, and switching tabs lost them. The
    /// status line rides under the name (it is identity too:
    /// running, mode, spend). Editing stays in the Identity
    /// tab; this header only shows.
    /// v0.14.0: the header goes VERTICAL and the avatar goes
    /// prominent (~76 pt, centered) — who this GUS is leads
    /// the sidebar instead of riding in its corner, and the
    /// avatar's animation state (DesktopModel.avatarState)
    /// says what GUS is doing at a glance.
    private var identityHeader: some View {
        VStack(spacing: 7) {
            // v0.11.1: the model's display avatar — the custom
            // photo when set, else the bundled GUS character
            // (through v0.11.0 the bare app icon stood here).
            // v0.12.0: it breathes — see AnimatedAvatarView.
            AnimatedAvatarView(
                image: model.displayAvatarImage,
                size: 88,
                state: model.avatarState
            )
            .padding(3)
            .overlay(Circle().stroke(GusTheme.gold.opacity(0.55), lineWidth: 2))
            Text(model.displayName)
                .font(.title3)
                .fontWeight(.semibold)
                .lineLimit(1)
            HStack(spacing: 5) {
                Circle()
                    .fill(model.reachable ? Color.green : Color.secondary)
                    .frame(width: 7, height: 7)
                Text(model.statusLine)
                    .font(.caption)
                    .foregroundColor(model.status?.killed == true ? .red : .secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.vertical, 16)
        .help("This GUS — the avatar and name from the Identity tab, pinned here so they stay visible on every tab.")
    }

    private var tabBar: some View {
        HStack(spacing: 4) {
            tabButton(.activity, symbol: "clock.arrow.circlepath", label: "Activity",
                      help: "Activity — what GUS has been doing: every job, its state, its cost, and how it ended.")
            tabButton(.approvals, symbol: "doc.text", label: "Approvals",
                      badge: model.approvals.count,
                      help: "Approvals — consequential actions parked for your yes or no, and the history of how they were resolved. The badge counts what's waiting.")
            tabButton(.identity, symbol: "person.crop.circle", label: "Identity",
                      help: "Identity — this GUS's avatar, name, status, memory, and voice. The avatar and name are yours to change.")
        }
        .padding(4)
        .background(Capsule().fill(GusTheme.surfaceMuted))
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private func tabButton(_ target: Tab, symbol: String, label: String, badge: Int = 0, help: String) -> some View {
        Button {
            tab = target
        } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: 15))
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text("\(badge)")
                                .font(.caption2)
                                .fontWeight(.bold)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange))
                                .foregroundColor(.white)
                                .offset(x: 10, y: -6)
                        }
                    }
                Text(label)
                    .font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                Capsule()
                    .fill(tab == target ? GusTheme.surface : Color.clear)
            )
            .overlay(
                Capsule()
                    .stroke(tab == target ? GusTheme.hairline : Color.clear)
            )
            .shadow(color: Color.black.opacity(tab == target ? 0.06 : 0),
                    radius: 3, y: 1)
            .foregroundColor(tab == target ? GusTheme.navy : .secondary)
        }
        .buttonStyle(.plain)
        .gusHandCursor()
        .help(help)
        .accessibilityLabel(label)
    }
}

/// Activity (v0.10.1): the jobs feed, sidebar-width — the
/// same records the Jobs section lists full-width (kind,
/// state, cost, outcome), compacted for a glance. Read-only,
/// like the section: jobs are started from chat, Telegram,
/// voice, and schedules, never from a feed.
struct ActivityTabView: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text("Activity")
                    .font(.headline)
                    .padding(.bottom, 2)
                if model.jobs.isEmpty {
                    Text(model.reachable
                        ? "No jobs yet. Jobs you start from chat, Telegram, voice, or a schedule land here."
                        : "The panel isn't reachable yet — activity appears when the control plane responds.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(model.jobs) { job in
                        activityRow(job)
                        Divider()
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func activityRow(_ job: PanelJob) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(job.kind)
                    .font(.callout)
                    .fontWeight(.semibold)
                Text(job.state)
                    .font(.caption2)
                    .fontWeight(.medium)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(stateColor(job.state).opacity(0.20)))
                    .foregroundColor(stateColor(job.state))
                Spacer()
                Text(GusFormat.usd(job.costUsd))
                    .font(.caption)
                    .fontWeight(.medium)
            }
            if let note = job.outcomeNote {
                Text(note)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            Text(GusFormat.time(job.createdAt))
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 2)
    }

    private func stateColor(_ state: String) -> Color {
        switch state {
        case "verified-done": return .green
        case "failed-loudly": return .red
        case "needs-approval": return .orange
        case "running": return .blue
        default: return .secondary
        }
    }
}

/// Approvals (v0.10.1): the sidebar's original centerpiece,
/// now its own tab — the pending queue as native Approve/Deny
/// cards (the shared ApprovalCardView, so a resolution here
/// resolves everywhere), with the resolution history beneath.
struct ApprovalsTabView: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                approvalsSection
                historySection
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var approvalsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Approvals")
                    .font(.headline)
                if !model.approvals.isEmpty {
                    Text("\(model.approvals.count)")
                        .font(.caption)
                        .fontWeight(.bold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.orange.opacity(0.25)))
                }
            }
            if model.approvals.isEmpty {
                Text("Nothing parked. Consequential actions appear here — naming the exact action — before they run.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(model.approvals) { approval in
                    ApprovalCardView(model: model, approval: approval)
                }
            }
        }
    }

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("History")
                .font(.headline)
            if model.approvalsHistory.isEmpty {
                Text("No resolutions yet.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(model.approvalsHistory) { entry in
                    historyRow(entry)
                }
            }
        }
    }

    private func historyRow(_ entry: PanelApprovalHistoryEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(historySymbol(entry.status))
                .font(.callout)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.summary)
                    .font(.callout)
                Text(historyDetail(entry))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func historySymbol(_ status: String) -> String {
        switch status {
        case "approved", "consumed": return "✅"
        case "denied": return "🚫"
        case "expired": return "⌛"
        default: return "•"
        }
    }

    private func historyDetail(_ entry: PanelApprovalHistoryEntry) -> String {
        var parts = [entry.status]
        if let by = entry.resolvedBy { parts.append("by \(by)") }
        if let at = entry.resolvedAt { parts.append(GusFormat.time(at)) }
        parts.append("job \(entry.jobId)")
        return parts.joined(separator: " · ")
    }
}

/// Identity (v0.10.1): who this GUS is — and the operator's
/// to shape. The avatar and display name themselves live in
/// the sidebar's fixed header now (v0.11.0 — visible on every
/// tab); this tab carries the EDITORS: the photo buttons, the
/// name field, live status, the voice summary, and the Memory
/// summary (the v0.10 context pack's status, read from the
/// panel — files present, pending candidates, quarantines).
/// The customizations persist on this Mac (the name in the
/// app's preferences, the photo as a PNG in the app's state
/// dir — see DesktopModel's identity section).
///
/// The voice block: through v0.19.0 this tab carried its own
/// pickers for the spoken voice (the Kokoro list for the
/// endpoint engine, the installed-voices list for built-in) —
/// a second door onto the same settings Settings → Voice
/// edits, and part of the scatter Glenn called messy.
/// v0.20.0: the pickers came home to Settings → Voice, the
/// one front door (as on the iPhone); this tab shows the
/// current spoken voice in one line and links there.
struct IdentityTabView: View {
    @ObservedObject var model: DesktopModel
    @State private var nameDraft = ""
    /// v0.14.0: the "Make me an avatar" sheet's visibility.
    @State private var makeAvatarPresented = false
    /// v0.79.0: the 3D-avatar switch (see ChatView's read
    /// of the same key).
    @AppStorage("gus.avatar.vrm3d") private var vrmAvatar = false
    /// v0.83.0: no-avatar mode (see ChatView's read of
    /// the same key) — the iPhone's Settings carries
    /// the same switch over the same key.
    @AppStorage("gus.avatar.hidden") private var avatarHidden = false
    /// v0.84.0: hide transcript in calls (see ChatView's
    /// read of the same key) — the iPhone's Settings
    /// carries the same switch over the same key.
    @AppStorage("gus.transcript.hidden") private var transcriptHidden = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                avatarEditor
                nameEditor
                statusBlock
                Divider()
                // v0.43.0: the persona block — the picker,
                // the persona's voice card, and its memory
                // door (PersonaViews.swift). Identity is
                // where who-GUS-is lives on the Mac; the
                // persona is part of that answer now.
                PersonaBlockView(model: model)
                Divider()
                voiceBlock
                Divider()
                memoryBlock
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { nameDraft = model.displayName }
    }

    // MARK: Avatar + name

    /// The avatar editor: the picture itself is in the fixed
    /// header above the tabs now; what lives here is changing
    /// it. (Through v0.10.1 this block also carried the big
    /// round display — it moved, it wasn't duplicated.)
    private var avatarEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Avatar")
                .font(.headline)
            Text("Shown in the header above these tabs, on every tab. Until you choose a photo, the built-in GUS avatar stands in; a chosen photo is kept as a copy in the app's state folder.")
                .font(.caption)
                .foregroundColor(.secondary)
            HStack(spacing: 8) {
                Button("Change photo…") { model.chooseAvatarImage() }
                    .help("Change the avatar — pick any image on this Mac. A copy is kept in the app's state folder and shown round-cropped in the header.")
                // v0.14.0: GUS can make one, as an ordinary job.
                Button("Make me an avatar…") { makeAvatarPresented = true }
                    .help("Ask GUS to create an avatar from your description — an ordinary job; the finished image lands in the avatar slot and the header picks it up.")
                if model.hasCustomAvatar {
                    Button("Reset") { model.resetAvatar() }
                        .help("Reset the avatar — remove your photo and go back to the built-in GUS avatar.")
                }
            }
            .controlSize(.small)
            .sheet(isPresented: $makeAvatarPresented) {
                MakeAvatarView(model: model)
            }
            // v0.79.0: the 3D avatars' switch — in a call,
            // the persona stands on the 3D stage in Chat
            // (Seed-san for the men, the sample model for
            // the women, or your own brought model for
            // Gus). Off, calls keep the portraits.
            Toggle("3D avatars in calls", isOn: $vrmAvatar)
                .controlSize(.small)
                .help("Show the persona as a living 3D character during voice calls in Chat — lips, blinking, a full body on a click. Bring your own model or a photo persona from \"Make me an avatar…\".")
            // v0.83.0: no-avatar mode — the stage
            // collapses and the transcript takes the
            // window; with the camera on (v0.90.7)
            // the camera fills the stage instead,
            // the iPhone's shape.
            Toggle("Hide avatar in calls", isOn: $avatarHidden)
                .controlSize(.small)
                .help("Hide the avatar during voice calls in Chat — portrait and 3D alike — so the transcript and controls take the window. Clicking the stage smaller and smaller reaches the same place, and a row on the call screen brings him back. With the camera on, hiding the avatar lets the camera fill the stage, here and on the iPhone alike.")
            // v0.84.0: hide transcript — fold the chat
            // transcript while a call is live so the
            // stage takes the window.
            Toggle("Hide transcript in calls", isOn: $transcriptHidden)
                .controlSize(.small)
                .help("Fold the chat transcript away while a voice call is live, so the stage takes the window. What you discuss still lands in the chat either way — this only folds the copy during the call, and a slim row brings it back. Outside a call the transcript always shows.")
            // v0.87.0: the import door, surfaced here in
            // Identity where the 3D switch lives — it
            // used to hide inside "Make me an avatar…".
            // Same feature the iPhone's Settings → Voice
            // offers: bring a .vrm, it stands on stage;
            // remove it, the stock pair returns.
            HStack(spacing: 8) {
                Button(model.hasCustomModel
                       ? "Replace my avatar (.vrm)…"
                       : "Use my own avatar (.vrm)…") {
                    model.chooseCustomModel()
                }
                .help("Import a .vrm model (Avaturn and VRoid Studio both export them). A copy is kept in the app's state folder and stands on the call stage while 3D avatars are on.")
                if model.hasCustomModel {
                    Button("Remove") { model.removeCustomModel() }
                        .help("Remove your imported avatar — calls go back to the stock 3D pair.")
                }
            }
            .controlSize(.small)
            if model.hasCustomModel {
                Text("Your own 3D model is on file — Gus wears it in calls.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            // v0.20.0: the stock pair's picker — the boy
            // (default) or the girl, the same choice the
            // iPhone's Settings offers over the same key.
            HStack(spacing: 8) {
                Text("Stock avatar")
                    .font(.callout)
                Picker("", selection: stockAvatarSelection) {
                    Text("Boy").tag("boy")
                    Text("Girl").tag("girl")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 220)
                .help("The bundled pair that stands in when no custom photo is set — the same pair, and the same choice, as the iPhone's Settings.")
            }
            Text("The bundled pair that stands in when no custom photo is set — a custom photo overrides the pick until you reset it.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    /// The stock avatar picker's binding (v0.20.0): the
    /// model's app-side choice, written through its setter
    /// (which persists it) the moment it changes.
    private var stockAvatarSelection: Binding<String> {
        Binding(
            get: { model.stockAvatarChoice },
            set: { model.setStockAvatar($0) }
        )
    }

    private var nameEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Name")
                .font(.headline)
            HStack(spacing: 8) {
                TextField("GUS", text: $nameDraft)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { model.setDisplayName(nameDraft) }
                    .help("The name shown under the avatar and wherever the app names your agent. Stored on this Mac only — GUS has no accounts for it to be an account name.")
                Button("Save") { model.setDisplayName(nameDraft) }
                    .disabled(nameDraft.trimmingCharacters(in: .whitespacesAndNewlines) == model.displayName)
                    .help("Save the name — it takes the avatar's caption and the chat speaker label with it.")
            }
        }
    }

    private var statusBlock: some View {
        VStack(spacing: 4) {
            Text(model.statusLine)
                .font(.caption)
                .foregroundColor(model.status?.killed == true ? .red : .secondary)
                .multilineTextAlignment(.center)
            if let version = model.status?.version {
                Text("v\(version)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Voice

    /// v0.20.0: a summary and a door, not a second set of
    /// pickers — the engine and the voice are chosen in
    /// Settings → Voice, the one front door, as on the
    /// iPhone. What the tab shows is the state on file: the
    /// spoken voice in one line.
    private var voiceBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Voice")
                .font(.headline)
            if let v = model.voiceSettings {
                Text(voiceSummary(v))
                    .font(.callout)
                    .foregroundColor(.secondary)
                Button("Open Settings → Voice") {
                    // The section userInfo preselects the
                    // Voice pane (v0.14.0 deep link).
                    NotificationCenter.default.post(
                        name: .gusOpenSettings, object: nil,
                        userInfo: ["section": SettingsSection.voice.rawValue])
                }
                .controlSize(.small)
                .help("Open Settings at the Voice pane — the one place the speech engine and the spoken voice are chosen, the same as the iPhone's Settings.")
                Text("Chosen in Settings → Voice — one front door, as on the iPhone. This tab once carried its own pickers for the same settings; they live there now.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Text("Voice settings appear when the control plane responds.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    /// The spoken voice in one line, from the voice settings
    /// on file: for the Kokoro engines, voice.json's ttsVoice;
    /// for Built-in, the app-side pick (DesktopModel's
    /// localTtsVoiceId — the Mac's default when it's empty,
    /// and the Mac's default again, honestly stated, when the
    /// saved voice is no longer installed).
    private func voiceSummary(_ v: PanelVoiceSettings) -> String {
        switch v.ttsEngine ?? "local" {
        case "endpoint":
            let voice = v.ttsVoice.isEmpty ? "af_heart" : v.ttsVoice
            return "Spoken voice: \(voice) — Kokoro on your speech endpoint."
        case "bundled":
            let voice = v.ttsVoice.isEmpty ? "af_heart" : v.ttsVoice
            return "Spoken voice: \(voice) — built-in Kokoro on this Mac."
        default:
            if model.localTtsVoiceId.isEmpty {
                return "Spoken voice: the Mac's default built-in voice."
            }
            if let voice = AVSpeechSynthesisVoice(identifier: model.localTtsVoiceId) {
                return "Spoken voice: \(DesktopModel.speechVoiceLabel(voice)) — built-in."
            }
            return "Spoken voice: built-in — the saved voice isn't installed, so the Mac's default speaks."
        }
    }

    // MARK: Memory

    private var memoryBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Memory")
                .font(.headline)
            if let mem = model.memoryStatus {
                memoryRow("Context pack", mem.enabled ? "On" : "Off")
                memoryRow("Files present", "\(mem.files.filter { $0.exists }.count) of \(mem.files.count)")
                memoryRow("Pending candidates", "\(mem.pendingCandidates)")
                if !mem.quarantinedSections.isEmpty {
                    Text("Quarantined by the secret-guard: \(mem.quarantinedSections.map(\.section).joined(separator: ", ")) — held out of every pack until the files are cleaned.")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
                ForEach(mem.warnings, id: \.self) { warning in
                    Text(warning)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
                Text("The pack is assembled from ~/.gus/state/context/ for each job and Shield-scanned before any model sees it. This release's memory is read-only: edit those files in a text editor. The write loop — GUS proposing candidates for you to promote — arrives in a later slice.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                Text("Memory status appears when the control plane responds.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func memoryRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
                .font(.callout)
            Spacer()
            Text(value)
                .font(.callout)
                .foregroundColor(.secondary)
        }
    }
}

/// Approvals as a full section (GUI polish, 2026-11-16): the
/// rail's document entry. The same records the right sidebar
/// carries — the pending queue as resolvable cards (the shared
/// ApprovalCardView, so a resolution here resolves everywhere)
/// and the resolution history beneath — widened to the content
/// column for when the operator wants the queue as the main
/// view, or the window is narrow and the sidebar is folded.
/// Nothing here is a second source of truth: it renders the
/// model's approvals and approvalsHistory, exactly like the
/// sidebar does.
struct ApprovalsView: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Approvals")
                            .font(.headline)
                        if !model.approvals.isEmpty {
                            Text("\(model.approvals.count)")
                                .font(.caption)
                                .fontWeight(.bold)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange.opacity(0.25)))
                        }
                    }
                    if model.approvals.isEmpty {
                        Text("Nothing parked. Consequential actions appear here — naming the exact action — before they run.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(model.approvals) { approval in
                            ApprovalCardView(model: model, approval: approval)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("History")
                        .font(.headline)
                    if model.approvalsHistory.isEmpty {
                        Text("No resolutions yet.")
                            .font(.callout)
                            .foregroundColor(.secondary)
                    } else {
                        ForEach(model.approvalsHistory) { entry in
                            historyRow(entry)
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func historyRow(_ entry: PanelApprovalHistoryEntry) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(historySymbol(entry.status))
                .font(.callout)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.summary)
                    .font(.callout)
                Text(historyDetail(entry))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func historySymbol(_ status: String) -> String {
        switch status {
        case "approved", "consumed": return "✅"
        case "denied": return "🚫"
        case "expired": return "⌛"
        default: return "•"
        }
    }

    private func historyDetail(_ entry: PanelApprovalHistoryEntry) -> String {
        var parts = [entry.status]
        if let by = entry.resolvedBy { parts.append("by \(by)") }
        if let at = entry.resolvedAt { parts.append(GusFormat.time(at)) }
        parts.append("job \(entry.jobId)")
        return parts.joined(separator: " · ")
    }
}

/// What the header avatar is doing (v0.14.0) — derived by
/// DesktopModel.avatarState from the polled state (a parked
/// approval, a call's phase, a running job), never set by a
/// view. Each case carries its own breathing tempo, peak
/// scale, and glow in AnimatedAvatarView below.
enum AvatarState {
    case idle, listening, thinking, speaking, working, needsApproval
}

/// The header avatar, alive (v0.12.0): a gentle breathing
/// scale and a soft glow pulse on the operator's avatar —
/// the bundled GUS character or their custom image, animated
/// as-is (the artwork is never redrawn). The motion is pure
/// transform + shadow on an already-rendered image, animated
/// by the render server: no timers, no per-frame CPU at rest
/// beyond the compositor's slow ambient loop. While a voice
/// call is speaking the pulse strengthens and quickens — the
/// header shows the call's life without a word of UI. Reduce
/// Motion (System Settings → Accessibility) stills it
/// completely: same avatar, no animation, no glow swell.
///
/// v0.14.0: the animation is STATE-driven (AvatarState) and
/// the view takes a size — the sidebar header shows it
/// prominent at ~76 pt. needsApproval pulses fast in orange
/// so a parked approval is visible from across the room; the
/// rest are tempos and tints on the same breathing mechanism.
/// A state change re-arms the animation (onChange below), so
/// the new tempo starts now instead of at the old cycle's end.
struct AnimatedAvatarView: View {
    let image: NSImage
    var size: CGFloat = 38
    var state: AvatarState = .idle
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var breathing = false

    /// One state's animation shape: breathing duration, peak
    /// scale, glow color, glow opacity (and, for thinking, a
    /// larger glow radius — a slower, wider thought).
    private var shape: (duration: Double, scale: CGFloat, color: Color, opacity: Double, radius: CGFloat) {
        switch state {
        case .idle: return (2.6, 1.03, .accentColor, 0.35, 6)
        case .listening: return (1.6, 1.04, .green, 0.4, 7)
        case .thinking: return (3.2, 1.03, .accentColor, 0.5, 11)
        case .speaking: return (0.85, 1.06, .accentColor, 0.55, 9)
        case .working: return (1.8, 1.02, .blue, 0.4, 6)
        case .needsApproval: return (0.9, 1.04, .orange, 0.6, 9)
        }
    }

    var body: some View {
        let animated = !reduceMotion
        Image(nsImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.secondary.opacity(0.35), lineWidth: 1))
            .scaleEffect(animated && breathing ? shape.scale : 1.0)
            .shadow(
                color: shape.color.opacity(animated && breathing ? shape.opacity : 0.15),
                radius: animated && breathing ? shape.radius : 3
            )
            .animation(
                animated
                    ? .easeInOut(duration: shape.duration).repeatForever(autoreverses: true)
                    : nil,
                value: breathing
            )
            .onAppear { breathing = animated }
            .onChange(of: reduceMotion) { _, reduced in
                breathing = !reduced
            }
            .onChange(of: state) { _, _ in
                // Re-arm under the new state's tempo: drop to
                // rest, then breathe again — the .animation
                // above is re-read with the new duration.
                breathing = false
                if animated { breathing = true }
            }
    }
}

/// "Make me an avatar" (v0.14.0): the Identity tab's sheet.
/// Honest shape: GUS makes the avatar as an ordinary job —
/// the operator describes it, DesktopModel.requestAvatar
/// posts the request to chat, and the finished image must
/// land in the desktop avatar slot
/// (~/.gus/state/desktop/avatar.png), which the header picks
/// up on its own when the file changes. A photo always works
/// as the fallback, and the sheet says all of that in words
/// rather than promising magic.
struct MakeAvatarView: View {
    @ObservedObject var model: DesktopModel
    @Environment(\.dismiss) private var dismiss
    @State private var description = ""
    @State private var photoPersonaPresented = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Make me an avatar")
                .font(.title3)
                .fontWeight(.semibold)
            Text("Describe the avatar you want, and GUS works on it as an ordinary job — scanned, capped, and receipted like any other. When the finished image lands in the desktop avatar slot (~/.gus/state/desktop/avatar.png), the header picks it up automatically. If GUS can't produce one, a photo always works.")
                .font(.callout)
                .foregroundColor(.secondary)
            TextField("e.g. a calm brass robot owl, face-forward, deep navy background", text: $description)
                .textFieldStyle(.roundedBorder)
                .onSubmit { askGus() }
            Divider()
            MacAvatarCreatorSection(model: model)
            Divider()
            // v0.79.0: bring your own — a 3D model for
            // Gus himself, or a plain photo that becomes
            // a whole new persona, for anyone who has a
            // picture but no model.
            Text("Bring your own")
                .font(.headline)
            Text("Your own 3D model (a .vrm from Avaturn, VRoid Studio, anywhere) becomes Gus's face in calls while 3D avatars are on. No model? A photo becomes a new persona on the shelf, with a voice you pick.")
                .font(.callout)
                .foregroundColor(.secondary)
            HStack {
                Button("Use your own 3D model (.vrm)…") {
                    model.chooseCustomModel()
                    dismiss()
                }
                .help("Pick a .vrm file — a copy is kept in the app's state folder, and Gus wears it in calls.")
                if model.hasCustomModel {
                    Button("Remove custom model") {
                        model.removeCustomModel()
                        dismiss()
                    }
                    .help("Delete the kept copy — Gus goes back to the shared 3D model.")
                }
                Spacer()
                Button("New persona from a photo…") {
                    photoPersonaPresented = true
                }
                .help("Create a persona from any picture — name it, pick its voice, and it joins the persona strip.")
            }
            .sheet(isPresented: $photoPersonaPresented) {
                PhotoPersonaView(model: model)
            }
            HStack {
                Button("Use a photo instead…") {
                    model.chooseAvatarImage()
                    dismiss()
                }
                .help("Skip the job — pick any image on this Mac as the avatar, the way Change photo always has.")
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Ask GUS to create it") { askGus() }
                    .buttonStyle(.borderedProminent)
                    .disabled(description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .help("Send the request as a chat job — GUS creates the image and saves the final PNG into the avatar slot.")
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func askGus() {
        model.requestAvatar(description: description)
        dismiss()
    }
}

/// A new persona from a photo (v0.79.0): the no-model
/// door from the "Make me an avatar" sheet — a name, a
/// voice from the standard set, and a picture. The
/// photo is kept as a copy in the faces folder and the
/// persona joins the shelf through the custom store;
/// its words start as a friendly default in its name
/// and can be edited later like any created persona's.
struct PhotoPersonaView: View {
    @ObservedObject var model: DesktopModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var voiceID = "af_heart"
    @State private var photoURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("New persona from a photo")
                .font(.title3)
                .fontWeight(.semibold)
            Text("Anyone with a picture can have a persona — no 3D model needed. The photo becomes their face everywhere the portraits show; in calls with 3D avatars on, they borrow the shared model for their voice's gender.")
                .font(.callout)
                .foregroundColor(.secondary)
            TextField("Name — e.g. Grandma Rose", text: $name)
                .textFieldStyle(.roundedBorder)
            Picker("Voice for this persona", selection: $voiceID) {
                ForEach(MacKokoroVoices.all, id: \.id) { voice in
                    Text("\(voice.displayName) · \(voice.sourceLabel)").tag(voice.id)
                }
            }
            .pickerStyle(.menu)
            HStack {
                Button("Choose photo…") { choosePhoto() }
                if let photoURL {
                    Text(photoURL.lastPathComponent)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Create persona") { create() }
                    .buttonStyle(.borderedProminent)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || photoURL == nil)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func choosePhoto() {
        let panel = NSOpenPanel()
        panel.title = "Choose the persona's photo"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        photoURL = url
    }

    private func create() {
        guard let photoURL else { return }
        model.createPhotoPersona(name: name, voiceID: voiceID, imageURL: photoURL)
        dismiss()
    }
}


/// Avatar Creator choices on the Mac (v0.94.1): the
/// same presets, controls, and describe-words parser
/// as the iPhone creator — Glenn's Mac could type but
/// had fewer choices. Generating writes the custom
/// 3D model slot directly; no job, no cloud.
struct MacAvatarCreatorSection: View {
    @ObservedObject var model: DesktopModel
    @State private var options =
        AvatarCreatorPalette.presets[0]
    @State private var describeText = ""
    @State private var describeNote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Create a 3D avatar here")
                .font(.headline)
            Text("Presets and choices, made on this Mac from fully original StarTek meshes — no cloud, no license strings, yours to use commercially. It becomes Gus's 3D model in calls.")
                .font(.callout)
                .foregroundColor(.secondary)
            HStack(spacing: 8) {
                ForEach(AvatarCreatorPalette.presets,
                        id: \.presetName) { preset in
                    Button(preset.presetName) {
                        options = preset
                    }
                    .buttonStyle(.bordered)
                    .tint(options.presetName
                          == preset.presetName
                          ? .accentColor : .secondary)
                }
            }
            HStack(spacing: 8) {
                TextField(
                    "Describe: bald man, glasses, navy suit, white sneakers",
                    text: $describeText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { applyDescription() }
                Button("Use words") { applyDescription() }
                    .disabled(describeText
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines)
                        .isEmpty)
            }
            if let describeNote {
                Text(describeNote)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            creatorPickers
            HStack {
                Text("Slim").font(.caption)
                Slider(value: $options.build, in: 0.8...1.25)
                Text("Broad").font(.caption)
                Text("Shorter").font(.caption)
                Slider(value: $options.height, in: 0.92...1.08)
                Text("Taller").font(.caption)
            }
            Button("Create this avatar") {
                model.createAvatar(options: options)
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private var creatorPickers: some View {
        Grid(alignment: .leading, horizontalSpacing: 12,
             verticalSpacing: 8) {
            GridRow {
                Picker("Skin", selection: $options.skinIndex) {
                    ForEach(Array(AvatarCreatorPalette.skins
                        .enumerated()), id: \.offset) {
                        index, swatch in
                        Text(swatch.name).tag(index)
                    }
                }
                Picker("Hair", selection: $options.hairStyle) {
                    ForEach(AvatarHairStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
            }
            GridRow {
                Picker("Facial hair",
                       selection: $options.facialHair) {
                    ForEach(AvatarFacialHair.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                Toggle("Glasses", isOn: $options.glasses)
            }
            GridRow {
                Picker("Outfit", selection: $options.outfit) {
                    ForEach(AvatarOutfit.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                Picker("Outfit color",
                       selection: $options.outfitColorIndex) {
                    ForEach(Array(AvatarCreatorPalette
                        .outfitColors.enumerated()),
                        id: \.offset) { index, swatch in
                        Text(swatch.name).tag(index)
                    }
                }
            }
            GridRow {
                Picker("Hair color",
                       selection: $options.hairColorIndex) {
                    ForEach(Array(AvatarCreatorPalette
                        .hairColors.enumerated()),
                        id: \.offset) { index, swatch in
                        Text(swatch.name).tag(index)
                    }
                }
                Picker("Shoes",
                       selection: $options.shoeColorIndex) {
                    ForEach(Array(AvatarCreatorPalette
                        .shoeColors.enumerated()),
                        id: \.offset) { index, swatch in
                        Text(swatch.name).tag(index)
                    }
                }
            }
        }
    }

    private func applyDescription() {
        let applied = AvatarDescribeParser.apply(
            describeText, to: &options)
        options.presetName = "Custom"
        describeNote = applied.isEmpty
            ? "No words I know in that yet — try bald, glasses, beard, navy suit, white sneakers."
            : "Set from your words: "
                + applied.joined(separator: ", ") + "."
    }
}
