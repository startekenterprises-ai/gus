import SwiftUI

/// Manage brains (v0.56.0) — the model manager behind
/// Settings' picker cards, a bit like a model manager
/// should be: what's on this iPhone (with the storage it's
/// using), the rest of the curated library, and the Hugging
/// Face search — one screen, every brain accounted for
/// exactly once.
///
/// Everything here renders the same card (BrainRowView) off
/// the same library state (ModelLibrary) as the Settings
/// picker, so a brain's state reads identically wherever
/// it appears: on the phone means Use / Verify / Delete,
/// not on the phone means Download, and the active brain
/// is marked Active. Nothing on this screen invents a
/// second record of anything.
struct BrainManagerView: View {
    @ObservedObject private var library = ModelLibrary.shared
    @ObservedObject private var customBrains = CustomBrainStore.shared

    /// The curated brains that are neither picker cards nor
    /// on the phone yet — today, the Open brain. (A picker
    /// brain that isn't downloaded is already a card in
    /// Settings with its own Download button; listing it
    /// here too would be the duplication v0.56.0 removed.)
    private var moreBrains: [ModelDownloadEntry] {
        let pickerIDs = Set(GUSModelManifest.pickerEntries.map(\.id))
        return GUSModelManifest.downloads.filter {
            !pickerIDs.contains($0.id) && library.state(of: $0) == .notDownloaded
        }
    }

    var body: some View {
        List {
            Section {
                if library.downloadedEntries.isEmpty {
                    Text("No brains on this iPhone yet — download one from Settings, or find one in the search below.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(library.downloadedEntries, id: \.id) { entry in
                        BrainRowView(entry: entry)
                    }
                }
            } header: {
                Text("On this iPhone")
            } footer: {
                if !library.downloadedEntries.isEmpty {
                    Text("Brains are using \(library.downloadedSizeText) on this iPhone. Downloaded brains stay on the phone — switching between them never downloads again.")
                }
            }
            if !moreBrains.isEmpty {
                Section {
                    ForEach(moreBrains, id: \.id) { entry in
                        BrainRowView(entry: entry)
                    }
                } header: {
                    Text("More brains from GUS")
                }
            }
            BrainSearchSections()
        }
        .navigationTitle("Manage brains")
        .navigationBarTitleDisplayMode(.inline)
    }
}
