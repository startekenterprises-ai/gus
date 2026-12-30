import AppKit
import SwiftUI

/// Cloud account (Google) on the Mac — v0.100.40 prep.
///
/// The honest shape of this build: the StarTek identity
/// service at id.startekenterprises.com serves a live web
/// Google login, and the iPhone signs in against the same
/// account. This Mac app cannot yet complete that sign-in
/// in-app: the service has no app-redirect callback for the
/// Mac bundle, so an ASWebAuthenticationSession would open a
/// page that never hands a session back, and the iOS OAuth
/// client's reversed-scheme redirect belongs to the iOS
/// bundle, not this one. Faking either would strand the
/// operator on a spinner or, worse, imply a linked session
/// that does not exist.
///
/// So "Continue with Google" here does the one real thing
/// available without a backend change: it opens the live
/// login page in the default browser (NSWorkspace, the same
/// browser-handoff pattern the Gmail connect flow uses).
/// Signing in there signs in the web — it does NOT link a
/// session to this Mac app, does NOT lift the local launch
/// gate, and changes no local provider. Mac session linking
/// is the next step, and the copy below says exactly that.
///
/// Family check-ins (v0.100.41) get the same surface
/// here as on iPhone — Settings → Cloud account →
/// Family check-ins, with Refresh — but the honest Mac
/// state: this Mac holds no cloud session/JWT, so it
/// cannot fetch check-ins yet and says so instead of
/// showing an empty list. The daughter sees Mom's
/// check-ins on iPhone (or web) signed in as the family
/// account (customer_admin) until Mac session linking
/// lands; Refresh re-reads the local link state.
///
/// Status is read-only and paste-free: if a future linking
/// step stores the account's non-secret display fields
/// locally (email / display name / role / tenant), they show
/// here; until then the pane says "not linked" and leaves
/// role and tenant blank rather than inventing them. No
/// credential of any kind is read, stored, or shown by this
/// file, and no synthetic/demo account is ever presented as
/// the operator's own.
enum CloudIdentity {
    /// The live web login. The /login page is the entry the
    /// service itself offers a browser; the app never builds
    /// its own OAuth URL and never embeds an OAuth client id.
    static let loginURLString = "https://id.startekenterprises.com/login"

    /// Open the login page in the default browser. Returns
    /// false when the browser could not be opened, so the
    /// caller can say so instead of implying a sign-in
    /// started.
    @discardableResult
    static func openGoogleLogin() -> Bool {
        guard let url = URL(string: loginURLString) else { return false }
        return NSWorkspace.shared.open(url)
    }
}

/// The locally stored cloud-account display fields, if a
/// linking step has written them. Every field is optional
/// and blank reads as absent — an empty string on file must
/// never render as a linked account.
struct CloudIdentityStatus {
    var email: String?
    var displayName: String?
    var role: String?
    var tenant: String?

    /// Linked means an account identity is actually on file
    /// for this Mac. Role or tenant alone never implies it.
    var isLinked: Bool { email != nil }

    var headline: String {
        guard isLinked else { return "Not linked on this Mac yet" }
        if let displayName, let email {
            return "Linked on this Mac: \(displayName) (\(email))"
        }
        return "Linked on this Mac: \(email ?? "")"
    }
}

enum CloudIdentityStore {
    // Display fields only, under the app's usual gus.* key
    // shape. There is deliberately no credential key here:
    // when Mac session linking lands, any session material
    // belongs in the Keychain/vault, never in UserDefaults.
    static let emailKey = "gus.cloudIdentity.email"
    static let displayNameKey = "gus.cloudIdentity.displayName"
    static let roleKey = "gus.cloudIdentity.role"
    static let tenantKey = "gus.cloudIdentity.tenant"

    static func load(defaults: UserDefaults = .standard) -> CloudIdentityStatus {
        CloudIdentityStatus(
            email: cleaned(defaults.string(forKey: emailKey)),
            displayName: cleaned(defaults.string(forKey: displayNameKey)),
            role: cleaned(defaults.string(forKey: roleKey)),
            tenant: cleaned(defaults.string(forKey: tenantKey))
        )
    }

    private static func cleaned(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// The shared cloud-account block: the login screen shows it
/// compact, Settings → Devices & identity shows it in full,
/// and both use these exact words so the two surfaces can
/// never disagree about what Google sign-in does on a Mac
/// today. "Check again" is the paste-free status check — it
/// re-reads the locally stored display fields and nothing
/// else; it cannot see the browser's web session and does
/// not pretend to.
struct CloudIdentityStatusView: View {
    let compact: Bool
    @State private var status = CloudIdentityStore.load()
    @State private var note: String?

    var body: some View {
        VStack(alignment: compact ? .center : .leading, spacing: 6) {
            if !compact {
                Text("Cloud account (Google)")
                    .fontWeight(.semibold)
            }
            Text(status.headline)
                .font(.callout)
                .foregroundColor(status.isLinked ? .primary : .secondary)
                .multilineTextAlignment(compact ? .center : .leading)
            if compact {
                Text("Role: \(status.role ?? "— not known on this Mac yet") · Tenant: \(status.tenant ?? "— not known on this Mac yet")")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                SettingsRow(title: "Email",
                            value: status.email ?? "— not known on this Mac yet")
                SettingsRow(title: "Role",
                            value: status.role ?? "— not known on this Mac yet")
                SettingsRow(title: "Tenant",
                            value: status.tenant ?? "— not known on this Mac yet")
            }
            Text("Continue with Google opens id.startekenterprises.com/login in your browser — sign in on web/iPhone with the same Google account. That web sign-in does not yet link a session to this Mac app; Mac session linking is next, so role and tenant stay blank here until this Mac itself is linked. Nothing to paste, and no synthetic/demo account is shown as yours.")
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(compact ? .center : .leading)
                .frame(maxWidth: compact ? 430 : .infinity,
                       alignment: compact ? .center : .leading)
            HStack(spacing: 10) {
                Button {
                    if CloudIdentity.openGoogleLogin() {
                        note = "Opened id.startekenterprises.com/login in your browser. After signing in there, come back here — this Mac still opens with Continue on this Mac or your local password until Mac session linking lands."
                    } else {
                        note = "Could not open your browser to id.startekenterprises.com/login. Nothing was changed — Continue on this Mac still works."
                    }
                } label: {
                    Text("Continue with Google")
                        .frame(maxWidth: compact ? 280 : 220)
                }
                .buttonStyle(.bordered)
                .help("Opens the live Google login at id.startekenterprises.com in your browser. It signs in the web; linking that session to this Mac app is the next step.")
                Button("Check again") {
                    status = CloudIdentityStore.load()
                    note = status.isLinked
                        ? "A cloud account is on file for this Mac (shown above)."
                        : "Still not linked on this Mac — the browser's web sign-in is separate, and Mac session linking is next. Nothing to paste."
                }
                .buttonStyle(.plain)
                .foregroundColor(.accentColor)
                .font(.callout)
                .help("Re-reads the cloud account stored on this Mac. Paste-free: it asks for no code and cannot see your browser's session.")
            }
            if !compact {
                Divider()
                HStack(spacing: 10) {
                    Text("Family check-ins")
                        .fontWeight(.semibold)
                    Spacer()
                    Button("Refresh") {
                        status = CloudIdentityStore.load()
                        note = status.isLinked
                            ? "A cloud account is on file for this Mac, but no cloud session is linked yet, so family check-ins still can't load here. On iPhone, Settings, Cloud account, Family check-ins shows them for the family account (customer_admin)."
                            : "Still not linked on this Mac, so family check-ins can't load here yet. On iPhone, Settings, Cloud account, Family check-ins shows them for the family account (customer_admin). Nothing to paste."
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.accentColor)
                    .font(.callout)
                    .help("Re-checks whether this Mac is linked to the cloud account. Family check-ins load here once Mac session linking lands.")
                }
                Text("Mom's Caretaker check-ins post to the family cloud from her iPad when it is signed in with Google, and the family account (customer_admin) sees them under Family check-ins. This Mac is not linked to that account yet — no cloud session on this Mac — so the list can't load here; use iPhone or the web signed in as the family account. Synthetic/demo check-ins only — no real health data.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(compact ? .center : .leading)
                    .frame(maxWidth: compact ? 430 : .infinity,
                           alignment: compact ? .center : .leading)
            }
        }
        .onAppear { status = CloudIdentityStore.load() }
    }
}
