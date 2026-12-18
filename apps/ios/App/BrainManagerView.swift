import SwiftUI

/// Advanced — download other models (v0.91.7; "Manage brains" through
/// v0.90.7) — everything past the four Basics cards, in
/// one place. Since v0.92.11 it leads with the storage
/// manager Glenn asked for: "Downloaded brains" — every
/// brain on this iPhone with the space it uses, the
/// total, a Size/Name sort (largest first), and Delete
/// on each brain except Everyday vision, which always
/// stays (its card has no Delete button, and the library
/// refuses the delete too). Delete asks first and names
/// the space it frees (BrainRowView's confirmation).
/// Below that, the curated brains not downloaded yet,
/// listed separately, then the Hugging Face search that
/// can pull any GGUF at all. One models home: a brain's
/// state reads the same here as on its Basics card,
/// because both render the same card (BrainRowView) off
/// the same library state (ModelLibrary) — downloaded
/// means Use / Verify / Delete, not downloaded means
/// Download, and the brain in use is marked. Nothing
/// here invents a second record of anything, and
/// nothing already downloaded stops working because it
/// left the simple lineup: older brains stay usable,
/// assignable per persona, and deletable exactly as
/// before.
struct BrainManagerView: View {
    @ObservedObject private var library = ModelLibrary.shared
    @ObservedObject private var customBrains = CustomBrainStore.shared

    /// How the Downloaded brains list is ordered
    /// (v0.92.11): by size, largest first — the storage
    /// question ("what is eating my phone?") — or by
    /// name. Size is the opening order.
    enum DownloadedSort: String, CaseIterable, Identifiable {
        case size = "Size"
        case name = "Name"
        var id: String { rawValue }
    }

    @State private var downloadedSort: DownloadedSort = .size

    /// v0.93.6 (Glenn, Muse's Connectors pattern):
    /// Available / Downloaded toggle over the two
    /// lists, storage bar on top.
    enum BrainShelf: String, CaseIterable, Identifiable {
        case available = "Available"
        case downloaded = "Downloaded"
        var id: String { rawValue }
    }

    @State private var shelf: BrainShelf = .downloaded

    /// Free space on this iPhone, for the storage bar
    /// and the tight-space suggestion.
    private var freeBytes: Int64 {
        let attrs = try? FileManager.default.attributesOfFileSystem(
            forPath: NSHomeDirectory())
        return (attrs?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
    }

    private var usedFraction: Double {
        let used = Double(library.downloadedBytes)
        let total = used + Double(freeBytes)
        return total > 0 ? min(1, used / total) : 0
    }

    /// Every brain on this iPhone, in the picked order.
    /// Sizes are the pinned totals (presence IS the size
    /// check), the same numbers the cards show.
    private var downloadedBrains: [ModelDownloadEntry] {
        switch downloadedSort {
        case .size:
            return library.downloadedEntries.sorted {
                $0.totalBytes > $1.totalBytes
            }
        case .name:
            return library.downloadedEntries.sorted {
                $0.plainName.localizedCaseInsensitiveCompare($1.plainName)
                    == .orderedAscending
            }
        }
    }

    /// The curated brains not on the phone yet — Basics
    /// and Advanced alike — listed separately below the
    /// downloaded ones, so "what do I have" and "what
    /// could I get" never mix. (One that IS downloaded
    /// already stands in the list above with its size
    /// and state; listing it twice would be the
    /// duplication the single card exists to prevent.)
    private var notDownloadedBrains: [ModelDownloadEntry] {
        // v0.94.4: tier Basics + Advanced + the smaller
        // Everyday (kept downloadable on big phones),
        // deduped by id.
        var seen = Set<String>()
        return (GUSModelManifest.basicsEntriesOnThisDevice
            + GUSModelManifest.advancedEntries
            + [GUSModelManifest.brainVision])
            .filter {
                seen.insert($0.id).inserted
                    && library.state(of: $0) != .ready
            }
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Brains on this iPhone: \(library.downloadedSizeText)")
                        .font(.callout).fontWeight(.semibold)
                    ProgressView(value: usedFraction)
                    Text("\(ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file)) free on this iPhone")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    if freeBytes > 0 && freeBytes < 10_000_000_000,
                       let biggest = downloadedBrains.first {
                        Text("Space is tight. If you need room, \(biggest.plainName) is the biggest downloaded brain — deleting it frees \(biggest.sizeText), and you can download it again later. Nothing is deleted for you.")
                            .font(.caption)
                            .foregroundColor(.orange)
                    }
                }
                Picker("Brains", selection: $shelf) {
                    ForEach(BrainShelf.allCases) { shelf in
                        Text(shelf.rawValue).tag(shelf)
                    }
                }
                .pickerStyle(.segmented)
            }
            if shelf == .downloaded {
            Section {
                if downloadedBrains.isEmpty {
                    Text("No brains on this iPhone yet — download Everyday vision from Settings, or find one in the search below.")
                        .font(.callout)
                        .foregroundColor(.secondary)
                } else {
                    Picker("Sort downloaded brains", selection: $downloadedSort) {
                        ForEach(DownloadedSort.allCases) { sort in
                            Text(sort.rawValue).tag(sort)
                        }
                    }
                    .pickerStyle(.segmented)
                    ForEach(downloadedBrains, id: \.id) { entry in
                        BrainRowView(entry: entry)
                    }
                }
            } header: {
                Text("Downloaded brains")
            } footer: {
                if !downloadedBrains.isEmpty {
                    Text("Brains are using \(library.downloadedSizeText) on this iPhone. Downloaded brains stay on the phone — switching between them never downloads again. Everyday vision always stays; delete any other brain to free its space, and download it again later if you want it back.")
                }
            }
            }
            if shelf == .available && !notDownloadedBrains.isEmpty {
                Section {
                    ForEach(notDownloadedBrains, id: \.id) { entry in
                        BrainRowView(entry: entry)
                    }
                } header: {
                    Text("Not downloaded")
                } footer: {
                    Text("Brains you could download — the Basics brains and the other curated brains. They use no space until you download one.")
                }
            }
            if shelf == .available {
                BrainSearchSections()
            }
        }
        .navigationTitle("Advanced — download other models")
        .navigationBarTitleDisplayMode(.inline)
    }
}
