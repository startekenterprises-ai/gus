import SwiftUI

/// Advanced — download other models (v0.91.7; "Manage brains" through
/// v0.90.7) — everything past the three Basics cards, in
/// one place: what's on this iPhone (with the storage
/// it's using and who uses each brain), the older curated
/// brains, and the Hugging Face search that can pull any
/// GGUF at all. One models home: a brain's state reads
/// the same here as on its Basics card, because both
/// render the same card (BrainRowView) off the same
/// library state (ModelLibrary) — downloaded means Use /
/// Verify / Delete, not downloaded means Download, and
/// the brain in use is marked. Nothing here invents a
/// second record of anything, and nothing already
/// downloaded stops working because it left the simple
/// lineup: older brains stay usable, assignable per
/// persona, and deletable exactly as before.
struct BrainManagerView: View {
    @ObservedObject private var library = ModelLibrary.shared
    @ObservedObject private var customBrains = CustomBrainStore.shared

    /// The older curated brains that are not on the phone
    /// yet. (One that IS downloaded already stands in the
    /// on-this-iPhone list above with its size and state;
    /// listing it twice would be the duplication the
    /// single card exists to prevent.)
    private var olderBrains: [ModelDownloadEntry] {
        GUSModelManifest.advancedEntries.filter {
            library.state(of: $0) == .notDownloaded
        }
    }

    var body: some View {
        List {
            Section {
                if library.downloadedEntries.isEmpty {
                    Text("No brains on this iPhone yet — download Everyday vision from Settings, or find one in the search below.")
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
            if !olderBrains.isEmpty {
                Section {
                    ForEach(olderBrains, id: \.id) { entry in
                        BrainRowView(entry: entry)
                    }
                } header: {
                    Text("Other curated brains")
                } footer: {
                    Text("Curated brains outside the four Basics cards. They still work — download one if you want it, or leave them be; Everyday vision replaces them for most people.")
                }
            }
            BrainSearchSections()
        }
        .navigationTitle("Advanced — download other models")
        .navigationBarTitleDisplayMode(.inline)
    }
}
