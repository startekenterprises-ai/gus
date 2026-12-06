import SwiftUI

/// Activity — "see what he did", scaffold stage: the core's
/// recent jobs, straight from /api/jobs.
///
/// The M3 receipts view this grows into MUST ride the panel's
/// incremental log cache — the same discipline the Mac panel
/// learned the hard way (v0.14.0: polls re-parsing whole logs
/// were the slowness). Watching never re-parses, and watching
/// never slows the voice path: this tab and the call share
/// nothing but the client.
///
/// v0.50.0: Activity is a SECTION of the Shield hub now, not
/// a tab (Glenn: three tabs, Shield in the center, Activity
/// inside it). The feed itself is ActivityFeedView — the
/// list, the load, and the plain-words unreachable note,
/// with no navigation furniture of its own — and
/// ActivityView remains as the standalone wrapper for any
/// future host.
///
/// v0.64.0: a failed load is a quiet inline note in the
/// feed, never a modal. Through v0.63.x an unreachable core
/// (the Mac asleep, Tailscale down, the hostname not
/// resolving) raised a "Couldn't load activity" alert the
/// moment the Shield tab opened — a blocking pop-up for a
/// background fact the operator can do nothing about in
/// that moment. The feed now says it in place, in plain
/// words, and keeps whatever jobs it already has on screen.
struct ActivityView: View {
    var body: some View {
        NavigationStack {
            ActivityFeedView()
                .navigationTitle("Activity")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// The activity feed, embeddable (v0.50.0): the Shield hub
/// hosts this under its protection controls, beside the
/// Shield log. Everything the tab did — the jobs list, the
/// core-version note, pull-to-refresh, the plain-words
/// unreachable note — lives here, unchanged.
struct ActivityFeedView: View {
    @State private var jobs: [PanelJob] = []
    /// The quiet inline note (v0.64.0): set when a load
    /// fails, cleared when one lands. Plain words, no
    /// system error text — the operator needs the fact
    /// (the core isn't answering) and the reassurance
    /// (this iPhone's own protection is unaffected), not
    /// a DNS error.
    @State private var loadNote: String?
    @State private var coreVersion: String?
    /// Whether a load has completed at least once — the
    /// "still loading" placeholder is only honest until
    /// then; after a failed first load the note speaks
    /// instead of the placeholder spinning forever.
    @State private var loadedOnce = false

    var body: some View {
        Group {
            if jobs.isEmpty && !loadedOnce {
                Text("No jobs yet — or still loading.")
                    .foregroundColor(.secondary)
            } else {
                List {
                    if let loadNote {
                        Section {
                            Text(loadNote)
                                .font(.callout)
                                .foregroundColor(.secondary)
                        }
                    }
                    if let coreVersion {
                        Section {
                            Text("Core version \(coreVersion) — receipts and the full log view land with M3, riding the panel's incremental log cache.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    ForEach(jobs) { job in
                        HStack {
                            Text(job.kind).font(.callout)
                            Spacer()
                            Text(job.state)
                                .font(.callout)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .listStyle(.plain)
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do {
            jobs = try await GUSClient.shared.jobs()
            coreVersion = try? await GUSClient.shared.status().version
            loadNote = nil
        } catch {
            // The jobs already on screen stay (the failed
            // fetch never clears them) and the note takes
            // the failure's place — no alert, nothing
            // blocking, the feed readable underneath.
            loadNote = "Activity can't be reached right now — the core isn't answering. Protection on this iPhone is unaffected."
        }
        loadedOnce = true
    }
}
