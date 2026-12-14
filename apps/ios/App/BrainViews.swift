import SwiftUI

/// The brain library's rows and the first-launch setup sheet
/// (v0.21.0). The words here are the mom-test surface: a brain
/// is a "brain" and a download is a download, and nothing on
/// either screen names a file, a format, or a repository.
/// The one piece of small print is the actual model's name
/// under the plain one (v0.58.0, Glenn's ask) — and even
/// that is the manifest's record rendered by the card, never
/// a name written in these views. The technical record lives
/// in the manifest, not the UI.

/// One brain, as a card (v0.56.0): plain name, ONE line
/// about its character, one small-print line naming the
/// actual model (v0.58.0), its size, its state on this
/// phone, and the controls that state allows — nothing
/// more. This
/// is the only brain row there is: Settings' picker cards,
/// the Manage brains list, the setup sheet's Advanced path,
/// and the search results all render it, so the surfaces
/// can never drift apart or disagree about a brain's state.
/// The state comes from the one library (ModelLibrary) and
/// the one disk record (ModelStore) — a brain that is on
/// the phone offers Use, never Download.
struct BrainRowView: View {
    let entry: ModelDownloadEntry
    @ObservedObject private var library = ModelLibrary.shared

    private var isActive: Bool { library.activeEntryID == entry.id }

    /// Whether this phone can hold the brain at all: the
    /// BrainFit gate (40% of physical memory, judged on the
    /// entry's TOTAL bytes — a pair counts both files).
    /// Since v0.90.8 even the Everyday vision brain is gated: it
    /// is a pair, and a phone whose memory cannot hold the
    /// pair hears why instead of being offered a download
    /// that cannot load — the older text-only Standard
    /// brain under Advanced is that phone's start. (Before
    /// v0.90.8 the required standard brain was exempt; it
    /// was a single file every phone could hold.)
    private var tooBigForThisPhone: Bool {
        !BrainFit.fitsOnThisDevice(fileBytes: entry.totalBytes)
    }

    /// The personas whose brain this is (v0.90.8): their
    /// own assignment or shipped pairing names this
    /// entry, so the card can say "In use by …" instead
    /// of leaving a person to remember who thinks with
    /// what. Read off the same assignedBrainID the call
    /// and chat resolve through — never a second record.
    private var inUseByNames: [String] {
        LocalBrain.personaStarters
            .filter { $0.assignedBrainID == entry.id }
            .map(\.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.plainName)
                    .font(.callout)
                if entry.id.hasPrefix(CustomBrainStore.idPrefix) {
                    // A brain found through search (v0.38.0),
                    // marked everywhere it appears so it is
                    // never mistaken for a curated one.
                    Text("Custom")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                }
                if isActive {
                    Text("In use now")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.accentColor)
                }
            }
            Text(entry.plainDescription)
                .font(.caption)
                .foregroundColor(.secondary)
            if !entry.modelLabel.isEmpty {
                // The small print (v0.58.0): the actual
                // model the plain name stands for, read off
                // the entry itself — this view holds no model
                // names of its own, so the card and the
                // manifest record can never disagree. An
                // entry with no label (a brain found through
                // search, whose name already says what it
                // is) simply shows no line.
                Text(entry.modelLabel)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            if !inUseByNames.isEmpty {
                Text("In use by \(inUseByNames.joined(separator: ", "))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            switch library.state(of: entry) {
            case .notDownloaded:
                if tooBigForThisPhone {
                    Text("Too big for this iPhone — this brain needs more memory than this phone can give it, so it isn't offered here.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text(entry.sha256 == nil
                             ? "Not downloaded · \(entry.sizeText) download, size-checked before use — this repo publishes no checksum."
                             : "Not downloaded · \(entry.sizeText) download, checked before use.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        Spacer()
                        Button("Download") { library.download(entry) }
                    }
                }
            case .downloading(let fraction):
                ProgressView(value: fraction) {
                    Text("Downloading… \(Int(fraction * 100))%")
                        .font(.caption)
                }
                Button("Cancel download") { library.cancelDownload(entry) }
            case .verifying:
                ProgressView() { Text("Checking it over…").font(.caption) }
            case .ready:
                HStack(alignment: .firstTextBaseline) {
                    Text("Downloaded · on this iPhone · \(entry.sizeText) on disk")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    if !isActive {
                        Button("Use this brain") { library.useBrain(entry) }
                    }
                }
                if entry.id == GUSModelManifest.brainVision.id {
                    Text("Downloads once, stays on this iPhone.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                HStack {
                    Button("Verify again") { library.verify(entry) }
                    if entry.id != GUSModelManifest.brainVision.id {
                        Button("Delete", role: .destructive) { library.delete(entry) }
                    }
                }
                .font(.callout)
            case .failed(let message):
                Text(message)
                    .font(.caption)
                    .foregroundColor(.orange)
                Button("Try again") { library.download(entry) }
            }
        }
        .padding(.vertical, 2)
    }
}

/// The Smarter Basics card (v0.90.8): the bigger vision
/// model, in the same card shape as every other brain —
/// plain name, one line, small print, size, state — but
/// with no Download button, because the iPhone does not
/// offer it yet (GUSModelManifest.SmarterVision says
/// why: unpinned, and too big for phone memory). The
/// card says so in plain words and points at where it
/// does run (the Mac, through Ollama) and at the older
/// Smarter brain under Advanced. A Basics slot that
/// silently vanished would be the old kluge in a new
/// shape; a card that fakes a download would be worse.
struct SmarterVisionCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(GUSModelManifest.SmarterVision.plainName)
                .font(.callout)
            Text(GUSModelManifest.SmarterVision.plainDescription)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(GUSModelManifest.SmarterVision.modelLabel)
                .font(.caption2)
                .foregroundColor(.secondary)
            Text("Not downloaded · \(GUSModelManifest.SmarterVision.sizeText) — Mac only for now; too big for iPhone memory.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }
}

/// The first-launch brain setup (v0.21.0). Shown by RootView
/// when the signed-in shell opens and NO brain is on the
/// phone — a fresh install, or an install whose brains were
/// all deleted. It is a sheet, not a wall: it can be swiped
/// away (Core mode works without any brain), and it comes
/// back on a later launch only while the phone still has no
/// brain. The moment any brain is ready — downloaded here or
/// in the Advanced list — it dismisses itself.
///
/// The simple path is one button: the standard brain, its
/// size, and the fact that this happens once. Advanced is
/// the library itself, for anyone who wants a different
/// first brain.
struct BrainSetupSheet: View {
    @ObservedObject private var library = ModelLibrary.shared
    @Environment(\.dismiss) private var dismiss
    @State private var showAdvanced = false

    /// The one-button brain (v0.90.8): Everyday — it
    /// chats and sees, so a fresh install needs exactly
    /// one download. On a phone whose memory cannot hold
    /// the pair, the older text-only Standard brain is
    /// the start instead, and the sheet says which.
    private var standard: ModelDownloadEntry {
        BrainFit.fitsOnThisDevice(fileBytes: GUSModelManifest.brainVision.totalBytes)
            ? GUSModelManifest.brainVision
            : GUSModelManifest.brain
    }

    var body: some View {
        Group {
            if showAdvanced {
                advanced
            } else {
                simple
            }
        }
        .onChange(of: library.anyBrainReady) { ready in
            if ready { dismiss() }
        }
    }

    private var simple: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("GUS needs his brain")
                .font(.title2)
                .fontWeight(.semibold)
            Text(standard.id == GUSModelManifest.brainVision.id
                 ? "One download — about \(standard.sizeText) — and GUS can think, talk, and see photos right here on your iPhone. Nothing you say leaves the phone. It only happens once, and Wi-Fi is best for a download this size."
                 : "One download — about \(standard.sizeText) — and GUS can think and talk right here on your iPhone. Nothing you say leaves the phone. It only happens once, and Wi-Fi is best for a download this size.")
                .font(.body)
                .foregroundColor(.secondary)
            switch library.state(of: standard) {
            case .notDownloaded:
                Button {
                    library.download(standard)
                } label: {
                    Text("Download my brain")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            case .downloading(let fraction):
                ProgressView(value: fraction) {
                    Text("Downloading… \(Int(fraction * 100))%")
                }
                Button("Cancel download") { library.cancelDownload(standard) }
            case .verifying:
                ProgressView() { Text("Checking it over…") }
            case .ready:
                Text("Ready — GUS is all set.")
            case .failed(let message):
                Text(message)
                    .font(.callout)
                    .foregroundColor(.orange)
                Button {
                    library.download(standard)
                } label: {
                    Text("Try again")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
            Button("Advanced — choose a different brain") {
                showAdvanced = true
            }
            .font(.callout)
            Spacer()
        }
        .padding(24)
    }

    private var advanced: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(GUSModelManifest.downloads, id: \.id) { entry in
                        BrainRowView(entry: entry)
                    }
                } footer: {
                    Text("Basics first, then the older brains. Download any brain — or more than one. Brains you keep can be switched between later in Settings, and switching never deletes anything.")
                }
            }
            .navigationTitle("Choose a brain")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Back") { showAdvanced = false }
                }
            }
        }
    }
}
