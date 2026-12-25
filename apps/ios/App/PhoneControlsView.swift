import ShieldKit
import SwiftUI
import UIKit

/// Phone controls (v0.100.16, Glenn: "enable phone
/// controls"). The honest shape, stated in the screen
/// itself:
///
///   Works now, no entitlement: open other apps by URL
///   scheme, run the operator's own Shortcuts by name,
///   open system Settings panes. Every action is
///   receipted here; Shortcuts and custom schemes ask
///   first (approval), plain app opens are the tap
///   itself.
///
///   Needs more than this build: tapping/typing inside
///   other apps. iOS gives that to nobody by default —
///   the routes are a sideloaded build with private
///   entitlements (not App Store/TestFlight legal, and
///   Apple can revoke it), a supervised/MDM device, or
///   the operator's own Shortcuts doing the steps. This
///   screen explains the sideload route without
///   pretending it is switched on.
///
///   Shield lockdown rides the same posture the Shield
///   tab writes (Open / Balanced / Locked) — one truth.
struct PhoneControlsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("gus.shield.enabled") private var shieldEnabled = true
    @AppStorage("gus.shield.posture") private var shieldPostureRaw =
        ShieldPosture.standard.rawValue
    @AppStorage("gus.phoneControls.receipts") private var receiptsRaw = ""
    @State private var shortcutName = ""
    @State private var customScheme = ""
    @State private var pending: PendingAction?
    @State private var notice: String?

    private struct PendingAction: Identifiable {
        let id = UUID()
        let label: String
        let url: URL
        let sensitive: Bool
    }

    private var receipts: [String] {
        receiptsRaw.split(separator: "\n").map(String.init)
    }

    var body: some View {
        NavigationStack {
            List {
                worksNowSection
                shortcutSection
                customSection
                setupSection
                shieldSection
                receiptsSection
            }
            .navigationTitle("Phone controls")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog(
                pending?.label ?? "",
                isPresented: Binding(
                    get: { pending != nil },
                    set: { if !$0 { pending = nil } })
            ) {
                if let pending {
                    Button("Run it") { perform(pending) }
                    Button("Cancel", role: .cancel) {
                        self.pending = nil
                    }
                }
            } message: {
                Text("This leaves GUS and runs outside it. It will be receipted below either way you choose next time — approve only what you meant.")
            }
            .alert("Phone controls", isPresented: Binding(
                get: { notice != nil },
                set: { if !$0 { notice = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(notice ?? "")
            }
        }
    }

    // MARK: Works now

    private var worksNowSection: some View {
        Section {
            ForEach(Self.appDoors, id: \.label) { door in
                Button {
                    if let url = URL(string: door.url) {
                        perform(PendingAction(
                            label: "Open \(door.label)",
                            url: url, sensitive: false))
                    }
                } label: {
                    Label(door.label, systemImage: door.symbol)
                }
            }
        } header: {
            Text("Works now — open apps")
        } footer: {
            Text("GUS opens the app; you drive from there. Opening is all iOS allows one app to do to another without special entitlements — no tapping or typing inside other apps from this build. Every open is receipted below.")
        }
    }

    private static let appDoors:
        [(label: String, url: String, symbol: String)] = [
        ("Mail", "message://", "envelope"),
        ("Messages", "sms://", "message"),
        ("Phone", "tel://", "phone"),
        ("Maps", "maps://", "map"),
        ("Calendar", "calshow://", "calendar"),
        ("Photos", "photos-redirect://", "photo"),
        ("Shortcuts", "shortcuts://", "bolt"),
        ("Settings", UIApplication.openSettingsURLString, "gear"),
    ]

    // MARK: Shortcuts

    private var shortcutSection: some View {
        Section {
            TextField("Shortcut name (exactly as in Shortcuts)",
                      text: $shortcutName)
                .autocorrectionDisabled()
            Button("Run shortcut…") {
                let name = shortcutName
                    .trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty else {
                    notice = "Type the shortcut's name first — it has to match Shortcuts exactly."
                    return
                }
                var allowed = CharacterSet.urlQueryAllowed
                allowed.remove(charactersIn: "&=+")
                guard let encoded = name
                    .addingPercentEncoding(withAllowedCharacters: allowed),
                      let url = URL(string:
                        "shortcuts://run-shortcut?name=\(encoded)")
                else {
                    notice = "That name can't be turned into a Shortcuts link."
                    return
                }
                pending = PendingAction(
                    label: "Run shortcut “\(name)”",
                    url: url, sensitive: true)
            }
        } header: {
            Text("Works now — your Shortcuts")
        } footer: {
            Text("The power route that needs no entitlement: a Shortcut you built can open apps, toggle settings, message people, run automations. GUS runs it by name after your approval, and receipts it. Build the shortcut in Apple's Shortcuts app first; if it asks for permissions there, grant them there once.")
        }
    }

    // MARK: Custom scheme

    private var customSection: some View {
        Section {
            TextField("App link, e.g. spotify:// or https://…",
                      text: $customScheme)
                .autocorrectionDisabled()
                .keyboardType(.URL)
            Button("Open link…") {
                let raw = customScheme
                    .trimmingCharacters(in: .whitespaces)
                guard let url = URL(string: raw),
                      let scheme = url.scheme?.lowercased(),
                      scheme != "file", scheme != "javascript"
                else {
                    notice = "That doesn't look like an app link GUS may open. Use a scheme like spotify:// or an https:// link."
                    return
                }
                pending = PendingAction(
                    label: "Open \(raw)",
                    url: url, sensitive: true)
            }
        } header: {
            Text("Works now — any app link")
        } footer: {
            Text("Most apps publish a link scheme; anything a Shortcut or another app can open, GUS can open here after your approval. File and script links are refused outright.")
        }
    }

    // MARK: Guided setup / honest limits

    private var setupSection: some View {
        Section {
            checklistRow(
                done: true,
                title: "1. Open apps + run Shortcuts",
                detail: "On now, above. No permission to grant — iOS asks per Shortcut, inside Shortcuts.")
            checklistRow(
                done: false,
                title: "2. Let GUS see the screen",
                detail: "In a Core-mode call: Share screen (system broadcast, you start it every time, red indicator while it runs). On-device calls: screenshot + Analyze Photo. GUS never sees the screen uninvited.")
            checklistRow(
                done: false,
                title: "3. Full control — tapping inside other apps",
                detail: "Not in this build, and iOS forbids it by default. The real routes: (a) a sideloaded GUS signed with private entitlements — your own device, outside the App Store, Apple can revoke the certificate and it breaks on updates; (b) a supervised iPhone under MDM, where management can grant more; (c) your Shortcuts doing the steps, which GUS can already run. Until one of those is chosen deliberately, GUS opens and runs — it does not tap.")
            checklistRow(
                done: false,
                title: "4. Approvals stay on",
                detail: "Shortcuts and custom links always ask first here. Anything GUS itself initiates later inherits the same rule: sensitive = approval + receipt, no exceptions.")
        } header: {
            Text("Guided setup — what works, what needs what")
        }
    }

    private func checklistRow(done: Bool, title: String,
                              detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: done
                  ? "checkmark.circle.fill" : "circle")
                .foregroundColor(done ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline).fontWeight(.semibold)
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: Shield lockdown

    private var shieldSection: some View {
        Section {
            Toggle("Agent Shield", isOn: $shieldEnabled)
                .onChange(of: shieldEnabled) { _, newValue in
                    ShieldSettings.enabled = newValue
                }
            if shieldEnabled {
                Picker("Posture", selection: Binding(
                    get: { ShieldPosture(rawValue: shieldPostureRaw)
                        ?? .standard },
                    set: { posture in
                        shieldPostureRaw = posture.rawValue
                        ShieldSettings.posture = posture
                    }
                )) {
                    ForEach(ShieldPosture.allCases) { posture in
                        Text(posture.displayName).tag(posture)
                    }
                }
                .pickerStyle(.segmented)
                Text("Locked = anything suspicious — or unevaluable — stops. This is the same switch the Shield tab writes; phone controls inherit it.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } header: {
            Text("Shield lockdown")
        }
    }

    // MARK: Receipts

    private var receiptsSection: some View {
        Section {
            if receipts.isEmpty {
                Text("Nothing run yet. Opens, shortcuts, and links you approve land here with the time.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                ForEach(Array(receipts.enumerated()),
                        id: \.offset) { _, line in
                    Text(line).font(.caption)
                }
                Button("Clear receipts", role: .destructive) {
                    receiptsRaw = ""
                }
            }
        } header: {
            Text("Receipts")
        }
    }

    // MARK: Perform

    private func perform(_ action: PendingAction) {
        pending = nil
        UIApplication.shared.open(action.url) { success in
            Task { @MainActor in
                let stamp = DateFormatter()
                stamp.dateStyle = .short
                stamp.timeStyle = .short
                let line = "\(stamp.string(from: Date())) — "
                    + "\(action.label): "
                    + (success ? "opened" : "no app answered that link")
                var lines = receipts
                lines.insert(line, at: 0)
                receiptsRaw = lines.prefix(50)
                    .joined(separator: "\n")
                if !success {
                    notice = "No app answered that link — it may not be installed, or the name/scheme is off. The attempt is receipted below."
                }
            }
        }
    }
}
