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
    /// Delete asks first (v0.92.11): the confirmation
    /// names the space it frees, so a multi-GB brain is
    /// never deleted by a stray tap. Everyday vision
    /// never reaches it — it has no Delete button at all.
    @State private var confirmingDelete = false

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
                Text(GUSModelManifest.displayNameOnThisDevice(for: entry))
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
                    Text("Default")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.accentColor)
                }
            }
            Text(GUSModelManifest.displayDescription(
                for: entry,
                physicalMemory: BrainFit.thisDeviceMemory))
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
                        Button("Make default") { library.useBrain(entry) }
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
                        Button("Delete", role: .destructive) { confirmingDelete = true }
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
        .confirmationDialog(
            "Delete \(entry.plainName)?",
            isPresented: $confirmingDelete,
            titleVisibility: .visible
        ) {
            Button("Delete — frees \(entry.sizeText)", role: .destructive) {
                library.delete(entry)
            }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text("This frees \(entry.sizeText) on this iPhone. You can download it again later; anyone using this brain falls back to another downloaded brain.")
        }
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
        // v0.94.4: the tier's Everyday (4B on Pro
        // Max-class memory) is the one download.
        let everyday =
            GUSModelManifest.everydayEntryOnThisDevice
        return BrainFit.fitsOnThisDevice(
            fileBytes: everyday.totalBytes)
            ? everyday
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
            Text(standard.id != GUSModelManifest.brain.id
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


/// Brain pull-down (v0.92.16, Glenn): switch the active
/// persona's brain from the call bar or the chat header
/// without digging through Settings. Downloaded brains
/// switch at once (the next turn loads them — the same
/// per-persona assignment the persona card writes);
/// brains not on the phone say so and point at the
/// download instead of pretending to switch.
struct BrainPullDown: View {
    /// Bumped on every pick so the label re-reads the
    /// assignment it just wrote.
    @State private var pickCount = 0

    private var current: ModelDownloadEntry? {
        _ = pickCount
        return ActiveBrain.resolved(
            forPersonaID: LocalBrain.activeStarter?.id)
    }

    var body: some View {
        Menu {
            Section("Next turn — for \(LocalBrain.activeStarter?.name ?? "GUS")") {
                Text(ActiveBrain.runningNowLine).font(.caption)
                ForEach(GUSModelManifest.basicsEntriesOnThisDevice, id: \.id) { entry in
                    brainItem(entry)
                }
            }
            // v0.93.0: downloaded Advanced brains switch
            // here too, not only when already current.
            let basicsIDs = Set(GUSModelManifest.basicsEntriesOnThisDevice.map(\.id))
            let downloadedAdvanced = GUSModelManifest.advancedEntries.filter {
                (ModelStore.isPresent($0) || $0.id == current?.id)
                    && !basicsIDs.contains($0.id)
            }
            if !downloadedAdvanced.isEmpty {
                Section("Advanced, downloaded") {
                    ForEach(downloadedAdvanced, id: \.id) { entry in
                        brainItem(entry)
                    }
                }
            }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    Circle()
                        .fill(Color.secondary.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: "brain.head.profile")
                        .font(.body)
                        .foregroundColor(.secondary)
                }
                Text("Brain").font(.caption2).lineLimit(1).minimumScaleFactor(0.55)
                    .font(.caption2)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .fixedSize()
            }
        }
        .accessibilityLabel(
            "\(ActiveBrain.runningNowLine). Tap to switch brain; it loads on the next turn.")
    }

    @ViewBuilder
    private func brainItem(_ entry: ModelDownloadEntry) -> some View {
        let downloaded = ModelStore.isPresent(entry)
        Button {
            guard downloaded else { return }
            if let personaID = LocalBrain.activeStarter?.id {
                PersonaBrainAssignment.setBrainID(
                    entry.id, forPersona: personaID)
            } else {
                ActiveBrain.select(entry)
            }
            pickCount += 1
        } label: {
            if current?.id == entry.id {
                Label(GUSModelManifest.displayNameOnThisDevice(for: entry),
                      systemImage: "checkmark")
            } else if downloaded {
                Text(GUSModelManifest.displayNameOnThisDevice(for: entry))
            } else {
                Label("\(GUSModelManifest.displayNameOnThisDevice(for: entry)) — in Settings",
                      systemImage: "arrow.down.circle")
            }
        }
        .disabled(!downloaded)
    }
}
