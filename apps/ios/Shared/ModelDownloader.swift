import CryptoKit
import Foundation

// The model library (v0.15.0 chunk 2; generalized in v0.21.0;
// background downloads in v0.28.0).
//
// One observable library owns the state Settings shows and
// the call gates on: for EVERY manifest download, notDownloaded
// → downloading(fraction) → verifying → ready | failed(reason).
// Brains coexist on disk — downloading one never touches
// another — and ActiveBrain (ModelManifest.swift) says which
// one loads. One download runs at a time (these are 2.5 GB
// files; parallel downloads would fight over the same pipe),
// tracked by the entry's id in the task's taskDescription.
//
// A download lands in a .partial file first; only a file whose
// sha256 matches the manifest AND whose size matches is moved
// into place — a corrupt or truncated download is deleted and
// reported, never used. Interrupted downloads keep their
// URLSession resume data where the server offered it; where it
// didn't, the retry is clean (from byte zero), never a splice.
//
// v0.28.0 — downloads run on a BACKGROUND URLSession, so a
// 2.5 GB brain keeps downloading while the person uses other
// apps, and even across the app being terminated by the
// system: iOS relaunches the app to deliver the completion,
// and on any later cold start the library reattaches to the
// session's outstanding tasks and reconciles what it finds
// (see reconcileAfterLaunch). The task → model mapping is
// carried three ways, each covering a different gap: the
// task's taskDescription (survives relaunch inside the task
// itself), the in-memory activeTasks map (rebuilt on launch),
// and a persisted record in UserDefaults (task identifier,
// expected size, sha256) so a cold start can tell an orphaned
// record apart from a live download and recover a staged or
// partial file through the same verify-before-use path.
//
// v0.48.0 — a PAIR entry (the vision brain: model + vision
// projector) downloads as two LEGS through this same
// machinery: the model file under the entry's own id, the
// projector under id + "#mmproj" (the leg entry
// GUSModelManifest.entry(id:) resolves). One leg runs at a
// time like everything else; when the model leg lands and
// verifies, the projector leg starts on its own (legLanded).
// The state Settings shows for a pair is DERIVED from its
// two leg states plus what's actually on disk (state(of:)),
// and presence itself is pair-aware (ModelStore), so no
// surface can call the brain ready with half a pair.
//
// v0.56.1 — two hardening fixes on this path, after the
// 4.69 GB Smarter brain's download crashed in the field
// while the 2.5 GB brains landed fine. (1) A download now
// checks the phone has room for it BEFORE it starts, and
// says so in plain words when it doesn't — previously
// nothing checked capacity at all, so a phone that
// couldn't hold the file found out mid-transfer or at
// the landing move, opaquely. (2) The progress delegate
// republishes in half-percent steps instead of on every
// buffer flush — over a multi-GB transfer the old
// per-callback @Published churn was tens of thousands of
// main-actor state writes re-rendering every screen that
// watches the library. The transfer itself was already
// file-backed end to end (background download task to
// disk, chunked sha256): no step of it holds a model
// file in memory, at any size.
//
// v0.56.2 — the crash persisted on v0.56.1, and Glenn's
// report pinned the moment: the very END of the
// download, "when it is verifying or similar". The whole
// finish path was re-audited line by line — the delegate
// landing, the verify pass, the registration publish,
// every observer of the ready state (the setup sheet,
// the persona picker's auto-switch), and the inference
// seam. Honest result: no culprit in the app's code.
// Nothing after the last byte loads, probes, parses, or
// re-reads the model (LocalBrain's engine is built
// lazily at the first chat or call turn, never at
// finish); the verify hashes in the same 4 MB chunks;
// reconciliation settles per file by size, never by
// re-hashing the library; the pair's second-leg logic
// cannot run for a single-file brain; and the ready
// publish reaches only cheap view state. What this
// build changes is therefore hardening plus evidence,
// not a claimed fix: (1) ALL finish-path file motion —
// the staging rename and the landing move, which used
// to ride the main actor — now runs inside the detached
// verify task, so the main thread does bookkeeping only
// at the end of a download; (2) DownloadTrail (above)
// breadcrumbs every finish stage to a small file beside
// the brains, so if the app still dies at the end of
// this download, the trail's last line names the stage
// and the hunt stops guessing.
//
// v0.58.2 — the trail did its job. On v0.58.1 the field
// evidence came back verbatim: both 4.69 GB brains
// (Smarter, Most open Smarter) wrote "downloaded" then
// "verifying" and then nothing, across three attempts,
// while the 2.5 GB class verifies fine — death sits
// INSIDE the hash pass, between the verifying and
// verified breadcrumbs, 100% reproducible and
// size-correlated. The old loop's shape explains it:
// FileHandle.read(upToCount:) is Objective-C-backed, so
// each 4 MB chunk's storage is autoreleased — and the
// loop ran inside ONE long detached-task invocation
// (~1,170 iterations at 4.69 GB) with no autoreleasepool
// anywhere, so nothing drained the pool between
// iterations and the footprint grew with the file until
// iOS jetsam killed the process mid-hash. A 2.5 GB file
// (~610 iterations) finished under the kill line; a
// 4.69 GB file crossed it partway through. The hash
// loop is rewritten flat (see sha256Hex): a POSIX read
// into ONE preallocated buffer reused for every chunk,
// fed to SHA256 through its buffer-pointer API, each
// iteration wrapped in an explicit autoreleasepool —
// peak memory is O(chunk), independent of file size.
// The pass also breadcrumbs its quarter steps
// (verifying-25/50/75) so if a future build ever dies
// mid-hash again, the trail shows how far it got.

/// Where the AppDelegate parks the system's background-session
/// completion handler until ModelLibrary's delegate has seen
/// every pending event (urlSessionDidFinishEvents). Written by
/// the AppDelegate on the main thread, read and cleared by
/// ModelLibrary on the main actor.
enum GUSBackgroundSessionEvents {
    static var completionHandler: (() -> Void)?
}

/// The finish-path breadcrumb trail (v0.56.2): one small
/// line per stage — downloaded → verifying → verified →
/// registered → ready, plus a failed-<stage> line where a
/// stage gives up, and (v0.58.2) the hash pass's quarter
/// steps verifying-25/50/75 inside the verifying stage —
/// appended to a capped text file beside
/// the brains. The 4.69 GB Smarter brain kept dying at the
/// end of its download with the app-side finish path
/// reading clean (see the ModelLibrary header), so the
/// next field failure should name its stage in this file
/// instead of needing the phone's crash log to guess.
/// Every write is best-effort and serialized; the trail
/// can never take the download down with it.
enum DownloadTrail {
    private static let lock = NSLock()

    static func note(_ entry: ModelDownloadEntry, _ stage: String) {
        lock.lock()
        defer { lock.unlock() }
        let url = ModelStore.directory.appendingPathComponent("download-trail.txt")
        // Capped: past ~16 KB the trail starts over — the
        // recent past is the part a diagnosis reads.
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber, size.int64Value > 16 * 1024 {
            try? FileManager.default.removeItem(at: url)
        }
        let line = "\(Int(Date().timeIntervalSince1970 * 1000)) \(entry.id) \(stage)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// The trail's tail, for Settings → About's Download
    /// log (v0.58.1): the last `limit` lines verbatim, or
    /// an empty array when the file doesn't exist yet —
    /// the About block shows its "no downloads yet" line
    /// for exactly that case. Read fresh on every call;
    /// the About section calls it on appear, never caches,
    /// so the lines a report quotes are the file's own.
    static func recentLines(limit: Int) -> [String] {
        let url = ModelStore.directory.appendingPathComponent("download-trail.txt")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        return Array(lines.suffix(limit))
    }
}

@MainActor
final class ModelLibrary: NSObject, ObservableObject {
    static let shared = ModelLibrary()

    /// The background session's identifier. The AppDelegate
    /// matches handleEventsForBackgroundURLSession against it,
    /// and the session is recreated under it on every launch —
    /// that recreation is what reconnects the app to downloads
    /// the system kept running (or finished) while it was away.
    static let backgroundSessionIdentifier = "com.startekenterprises.gus.modeldownloads"

    /// UserDefaults key for the persisted download records:
    /// a JSON object keyed by manifest id, each value holding
    /// the background task's identifier plus the manifest's
    /// expected byte size and sha256 at download start.
    private static let recordsKey = "gus.modelDownloads.records"

    private struct DownloadRecord: Codable {
        var taskIdentifier: Int
        var bytes: Int64
        /// The expected sha256 at download start. Optional
        /// since v0.38.0: a custom brain whose repo publishes
        /// no checksum records nil (old records, which always
        /// carry one, decode unchanged).
        var sha256: String?
    }

    enum EntryState: Equatable {
        case notDownloaded
        case downloading(Double)
        case verifying
        case ready
        case failed(String)
    }

    /// Per-entry state, keyed by manifest id. Every manifest
    /// download has an entry here from init on.
    @Published private(set) var states: [String: EntryState] = [:]

    /// The brain the call/chat will load right now (resolved
    /// through ActiveBrain, presence-aware). Republished
    /// whenever downloads land, brains are deleted, or the
    /// person picks a different one.
    @Published private(set) var activeEntryID: String?

    /// Live download tasks by manifest id. At most one entry
    /// by the one-at-a-time rule, but a map — not a single
    /// optional — because launch reconciliation rebuilds it
    /// from whatever the background session still holds.
    private var activeTasks: [String: URLSessionDownloadTask] = [:]
    private var resumeData: [String: Data] = [:]
    private var records: [String: DownloadRecord] = [:]
    private var session: URLSession!

    override init() {
        super.init()
        ModelStore.adoptLegacyDownloads()
        records = Self.loadRecords()
        let config = URLSessionConfiguration.background(withIdentifier: Self.backgroundSessionIdentifier)
        config.waitsForConnectivity = true
        // Not discretionary: the person asked for this brain
        // and is waiting on it — the download proceeds now,
        // in the background, not when the system feels like it.
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        refresh()
        reconcileAfterLaunch()
    }

    // MARK: - Persisted records

    private static func loadRecords() -> [String: DownloadRecord] {
        guard let data = UserDefaults.standard.data(forKey: recordsKey),
              let decoded = try? JSONDecoder().decode([String: DownloadRecord].self, from: data)
        else { return [:] }
        return decoded
    }

    private func saveRecords() {
        if records.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.recordsKey)
        } else if let data = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(data, forKey: Self.recordsKey)
        }
    }

    private func clearRecord(_ id: String) {
        guard records.removeValue(forKey: id) != nil else { return }
        saveRecords()
    }

    // MARK: - Launch reconciliation

    /// Reattach to whatever the background session was doing
    /// while the app was suspended or terminated, and settle
    /// the records of downloads that are no longer live:
    /// a brain whose verified file is on disk is ready no
    /// matter what the task state says; a file that arrived
    /// but was never verified (the app died between arrival
    /// and the integrity check) goes through the same
    /// verify-before-use path as a fresh arrival; anything
    /// else is reported as stopped, never silently resumed
    /// or spliced. Delegate delivery for tasks that finished
    /// while the app was away is authoritative and lands
    /// through the normal callbacks — this pass only rebuilds
    /// the map and mops up what no callback will ever claim.
    private func reconcileAfterLaunch() {
        session.getAllTasks { [weak self] tasks in
            Task { @MainActor in
                guard let self else { return }
                var liveIDs: Set<String> = []
                for task in tasks {
                    guard let downloadTask = task as? URLSessionDownloadTask,
                          let id = downloadTask.taskDescription,
                          let entry = GUSModelManifest.entry(id: id) else { continue }
                    liveIDs.insert(id)
                    self.activeTasks[id] = downloadTask
                    let expected = downloadTask.countOfBytesExpectedToReceive > 0
                        ? downloadTask.countOfBytesExpectedToReceive : entry.bytes
                    let fraction = expected > 0
                        ? min(1, max(0, Double(downloadTask.countOfBytesReceived) / Double(expected))) : 0
                    self.states[id] = .downloading(fraction)
                    if self.records[id]?.taskIdentifier != downloadTask.taskIdentifier {
                        self.records[id] = DownloadRecord(
                            taskIdentifier: downloadTask.taskIdentifier,
                            bytes: entry.bytes, sha256: entry.sha256)
                        self.saveRecords()
                    }
                }
                for id in Array(self.records.keys) where !liveIDs.contains(id) {
                    guard let entry = GUSModelManifest.entry(id: id) else {
                        self.clearRecord(id)
                        continue
                    }
                    // Leg presence (v0.48.0): a record names
                    // ONE file — a pair's model leg or its
                    // projector leg — so it settles on that
                    // file alone. (ModelStore.isPresent on the
                    // pair parent would demand both halves and
                    // misjudge a finished leg as unfinished.)
                    if ModelStore.filePresent(fileName: entry.fileName, bytes: entry.bytes) {
                        self.states[id] = .ready
                        self.activeEntryID = ActiveBrain.resolved()?.id
                        self.clearRecord(id)
                        continue
                    }
                    let staging = ModelStore.directory.appendingPathComponent(entry.fileName + ".incoming")
                    if FileManager.default.fileExists(atPath: staging.path) {
                        // Arrived while the app was away and
                        // the arrival callback never ran (or
                        // its verify pass never finished).
                        self.finishDownload(entry: entry, location: staging, error: nil)
                        continue
                    }
                    let partial = ModelStore.directory.appendingPathComponent(entry.fileName + ".partial")
                    if FileManager.default.fileExists(atPath: partial.path) {
                        self.states[id] = .verifying
                        self.verifyPartial(entry: entry)
                        self.clearRecord(id)
                        continue
                    }
                    self.states[id] = .failed("The download stopped before it finished. Tap Download to start it again.")
                    self.clearRecord(id)
                }
            }
        }
    }

    func state(of entry: ModelDownloadEntry) -> EntryState {
        let stored = states[entry.id] ?? .notDownloaded
        if case .downloading = stored { return stored }
        if stored == .verifying { return stored }
        if case .failed = stored { return stored }
        // Disk truth wins over any stored flag (v0.92.10):
        // a partial file or half a pair is a repair, said
        // plainly — never a silent "not downloaded".
        if case .damaged(let message) = ModelStore.health(of: entry) {
            return .failed(message)
        }
        guard entry.projector != nil else { return stored }
        // A pair's shown state is derived from its two leg
        // states (states[] only ever holds LEG truth: the
        // model leg under the entry's id, the projector leg
        // under its leg id) plus what's on disk — never a
        // stored pair verdict that could drift from either.
        if ModelStore.isPresent(entry) { return .ready }
        let main = states[entry.id] ?? .notDownloaded
        let proj = states[entry.projectorLegID] ?? .notDownloaded
        if case .failed(let message) = main { return .failed(message) }
        if case .failed(let message) = proj { return .failed(message) }
        if main == .verifying || proj == .verifying { return .verifying }
        let mainActive = isDownloading(main)
        let projActive = isDownloading(proj)
        if mainActive || projActive {
            // Byte-weighted progress across both legs; a leg
            // whose file is already on disk counts complete.
            let mainDone = ModelStore.filePresent(fileName: entry.fileName, bytes: entry.bytes)
                ? Double(entry.bytes)
                : (legFraction(main) ?? 0) * Double(entry.bytes)
            let projDone = entry.projector.map {
                ModelStore.filePresent(fileName: $0.fileName, bytes: $0.bytes)
                    ? Double($0.bytes)
                    : (legFraction(proj) ?? 0) * Double($0.bytes)
            } ?? 0
            let total = Double(entry.totalBytes)
            return .downloading(total > 0 ? min(1, max(0, (mainDone + projDone) / total)) : 0)
        }
        // Nothing running and the pair incomplete: not
        // downloaded — the row's Download resumes with
        // whichever leg is missing (see download(_:)).
        return .notDownloaded
    }

    private func isDownloading(_ state: EntryState) -> Bool {
        if case .downloading = state { return true }
        return false
    }

    private func legFraction(_ state: EntryState) -> Double? {
        if case .downloading(let fraction) = state { return fraction }
        return nil
    }

    func refresh() {
        for entry in GUSModelManifest.downloads {
            switch states[entry.id] {
            case .downloading, .verifying:
                continue
            default:
                // Leg truth (v0.48.0): for a pair entry this
                // slot is the MODEL leg's state, so it settles
                // on the model file alone; the pair's shown
                // state is derived in state(of:). For a
                // single-file entry the two are the same check.
                states[entry.id] = ModelStore.filePresent(fileName: entry.fileName, bytes: entry.bytes) ? .ready : .notDownloaded
            }
        }
        // Custom brains (v0.38.0) settle the same way, so
        // their rows are truthful after a relaunch too.
        for entry in CustomBrainStore.shared.entries {
            switch states[entry.id] {
            case .downloading, .verifying:
                continue
            default:
                states[entry.id] = ModelStore.isPresent(entry) ? .ready : .notDownloaded
            }
        }
        activeEntryID = ActiveBrain.resolved()?.id
    }

    /// Any brain ready on this phone — the first-launch setup
    /// prompt's dismissal cue once its download lands.
    var anyBrainReady: Bool {
        GUSModelManifest.downloads.contains { state(of: $0) == .ready }
            || CustomBrainStore.shared.entries.contains { state(of: $0) == .ready }
    }

    /// Every brain actually on this phone right now
    /// (v0.56.0): the curated downloads and the custom
    /// brains together, presence-checked against the disk —
    /// the Manage brains screen's list, and the one count
    /// every surface agrees on because it is read from the
    /// same ModelStore the cards read.
    var downloadedEntries: [ModelDownloadEntry] {
        (GUSModelManifest.downloads + CustomBrainStore.shared.entries)
            .filter { ModelStore.isPresent($0) }
    }

    /// The storage those brains occupy, by their pinned
    /// sizes (presence IS the size check, so the pinned
    /// total is the on-disk total).
    var downloadedBytes: Int64 {
        downloadedEntries.reduce(0) { $0 + $1.totalBytes }
    }

    /// That total as a person would say it ("7.4 GB").
    var downloadedSizeText: String {
        ByteCountFormatter.string(fromByteCount: downloadedBytes, countStyle: .file)
    }

    // MARK: - The everyday brain (the pre-library call sites)

    var brainState: EntryState { state(of: GUSModelManifest.brainVision) }

    var brainReady: Bool { brainState == .ready }

    func downloadBrain() { download(GUSModelManifest.brainVision) }

    // MARK: - Selection

    /// Make a downloaded brain the one the call and chat
    /// load. Nothing is deleted and nothing moves on disk.
    /// Since v0.31.0 the switch lands IN-PROCESS: holders
    /// check their cached brain against what would load now
    /// (LocalBrain.isCurrent) and reload at the next turn or
    /// call — no app restart, and Settings now says that.
    ///
    /// The persistence contract (v0.56.0, pinned): this is
    /// the ONLY activation path, and it never downloads —
    /// the presence guard turns away a brain that is not
    /// already on the phone, and below it there is no call
    /// into the download machinery at all. Downloaded files
    /// live in Application Support (ModelStore), survive
    /// switches and restarts, and are settled back to ready
    /// by refresh() at launch — so switching between two
    /// downloaded brains is a defaults write and nothing
    /// more: instant, offline, free.
    func useBrain(_ entry: ModelDownloadEntry) {
        guard ModelStore.isPresent(entry) else { return }
        ActiveBrain.select(entry)
        activeEntryID = ActiveBrain.resolved()?.id
    }

    // MARK: - Download

    /// Slack demanded beyond a download's own bytes: the
    /// landing path renames the arrived file twice
    /// (staging, then .partial, then into place) — renames
    /// on one volume, cheap — but the verify pass and the
    /// system need breathing room while a multi-GB file
    /// settles, so the room check asks for this much extra.
    private static let downloadHeadroomBytes: Int64 = 256 * 1024 * 1024

    /// The bytes a download of this entry still has to
    /// land: the model file if it isn't on disk yet, plus
    /// the projector if the pair's second leg is missing
    /// (a pair resuming between legs only needs the leg
    /// it doesn't have).
    private static func bytesStillNeeded(for entry: ModelDownloadEntry) -> Int64 {
        var needed: Int64 = ModelStore.filePresent(fileName: entry.fileName, bytes: entry.bytes)
            ? 0 : entry.bytes
        if let projector = entry.projector,
           !ModelStore.filePresent(fileName: projector.fileName, bytes: projector.bytes) {
            needed += projector.bytes
        }
        return needed
    }

    /// Free space on the volume holding the model
    /// directory, as the system reports it for important
    /// usage (space the system can reclaim already
    /// counted). Nil when the system won't say — and an
    /// unreadable gauge is never a refusal.
    private static func availableDiskBytes() -> Int64? {
        let values = try? ModelStore.directory.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }

    func download(_ entry: ModelDownloadEntry) {
        if ModelStore.isPresent(entry) {
            states[entry.id] = .ready
            activeEntryID = ActiveBrain.resolved()?.id
            return
        }
        // One at a time: a second request while another brain
        // is mid-download is ignored (its row keeps its own
        // state; the person can start it when this one lands).
        guard activeTasks.isEmpty else { return }
        // Room first (v0.56.1): a multi-GB download that
        // cannot fit must say so BEFORE it starts, in plain
        // words — never die mid-transfer or at the landing
        // move with an opaque system error, and never take
        // the app with it. Judged on the bytes still
        // missing, plus headroom.
        let neededBytes = Self.bytesStillNeeded(for: entry)
        if let freeBytes = Self.availableDiskBytes(),
           freeBytes < neededBytes + Self.downloadHeadroomBytes {
            states[entry.id] = .failed(
                "There isn't room on this iPhone for this brain — it needs about \(ByteCountFormatter.string(fromByteCount: neededBytes, countStyle: .file)) of free space and this iPhone has \(ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file)) free. Delete a brain you aren't using, or free up space, and try again.")
            return
        }
        if entry.projector != nil {
            // The pair gate (v0.48.0): model + projector
            // COMBINED against the same 40%-of-RAM BrainFit
            // cap brain search uses — the two files load
            // together, so they are judged together. The
            // library row hides the offer entirely when the
            // pair doesn't fit; this is the same rule at the
            // door itself, so no caller can start what the
            // row wouldn't offer.
            guard BrainFit.fitsOnThisDevice(fileBytes: entry.totalBytes) else { return }
            if ModelStore.filePresent(fileName: entry.fileName, bytes: entry.bytes),
               let leg = entry.projectorLegEntry() {
                // The model half is already on disk (an
                // earlier download stopped between legs):
                // fetch the eyes, not the whole brain again.
                startLeg(leg)
            } else {
                startLeg(entry)
            }
            return
        }
        startLeg(entry)
    }

    /// Start one file's download: a whole single-file entry,
    /// or one leg of a pair (the entry passed IS the leg —
    /// the projector leg arrives as its own entry, resolved
    /// by GUSModelManifest.entry(id:) everywhere else too).
    private func startLeg(_ entry: ModelDownloadEntry) {
        states[entry.id] = .downloading(0)
        let task: URLSessionDownloadTask
        if let data = resumeData[entry.id] {
            task = session.downloadTask(withResumeData: data)
        } else {
            task = session.downloadTask(with: entry.url)
        }
        task.taskDescription = entry.id
        activeTasks[entry.id] = task
        records[entry.id] = DownloadRecord(
            taskIdentifier: task.taskIdentifier, bytes: entry.bytes, sha256: entry.sha256)
        saveRecords()
        task.resume()
    }

    func cancelDownload(_ entry: ModelDownloadEntry) {
        // A pair cancels whichever leg is running (v0.48.0);
        // a single-file entry only ever has its own.
        let legIDs = [entry.id, entry.projectorLegID]
        guard let activeID = legIDs.first(where: { activeTasks[$0] != nil }),
              let task = activeTasks[activeID] else { return }
        task.cancel(byProducingResumeData: { [weak self] data in
            Task { @MainActor in
                if let data { self?.resumeData[activeID] = data }
            }
        })
        activeTasks[activeID] = nil
        clearRecord(activeID)
        states[entry.id] = ModelStore.isPresent(entry) ? .ready : .notDownloaded
    }

    func delete(_ entry: ModelDownloadEntry) {
        // Everyday vision is the undeletable default
        // (v0.92.10, Glenn): downloads once, stays, always
        // works. Every other brain stays deletable.
        guard entry.id != GUSModelManifest.brainVision.id else { return }
        if activeTasks[entry.id] != nil || activeTasks[entry.projectorLegID] != nil {
            cancelDownload(entry)
        }
        ModelStore.remove(entry)
        resumeData[entry.id] = nil
        resumeData[entry.projectorLegID] = nil
        clearRecord(entry.projectorLegID)
        states[entry.id] = .notDownloaded
        states[entry.projectorLegID] = .notDownloaded
        // If this was the brain in use, ActiveBrain's
        // presence-aware resolution falls back on its own
        // (another downloaded brain, or none at all).
        activeEntryID = ActiveBrain.resolved()?.id
    }

    /// Re-verify an on-disk brain against the manifest hash
    /// (the download path already verifies before first use;
    /// this is the operator's re-check).
    func verify(_ entry: ModelDownloadEntry) {
        guard ModelStore.isPresent(entry) else {
            states[entry.id] = .notDownloaded
            return
        }
        states[entry.id] = .verifying
        // A pair entry (v0.48.0) verifies BOTH files: the
        // projector carries a pinned hash just like the
        // model, and a pair is only as verified as its
        // weaker half.
        var checks: [(url: URL, sha256: String)] = []
        if let projector = entry.projector, let url = ModelStore.projectorURL(for: entry) {
            checks.append((url, projector.sha256))
        }
        // A custom brain whose repo publishes no checksum
        // (v0.38.0) has nothing to hash against: presence —
        // which is itself the size gate — is the whole
        // check, and the entry's description says so. (For a
        // pair, the guard below only excuses the model
        // file; the projector's check above still runs.)
        guard let expected = entry.sha256 else {
            if checks.isEmpty {
                states[entry.id] = .ready
                return
            }
            runVerifyChecks(entry, checks: checks)
            return
        }
        checks.append((ModelStore.fileURL(for: entry), expected))
        runVerifyChecks(entry, checks: checks)
    }

    /// The detached hash pass behind verify(_:): every
    /// listed file must match its pinned sha256, or the
    /// entry is removed and reported — never half-trusted.
    private func runVerifyChecks(_ entry: ModelDownloadEntry, checks: [(url: URL, sha256: String)]) {
        Task.detached(priority: .utility) {
            let ok = checks.allSatisfy { (try? Self.sha256Hex(of: $0.url)) == $0.sha256 }
            await MainActor.run { [weak self] in
                guard let self else { return }
                if ok {
                    self.states[entry.id] = .ready
                } else {
                    ModelStore.remove(entry)
                    self.states[entry.id] = .failed("The downloaded brain failed its integrity check and was removed. Download it again.")
                    self.activeEntryID = ActiveBrain.resolved()?.id
                }
            }
        }
    }

    // MARK: - Completion (called from the delegate, off-main)

    private nonisolated func finishDownload(entry: ModelDownloadEntry, location: URL?, error: Error?) {
        Task { @MainActor in
            self.activeTasks[entry.id] = nil
            self.clearRecord(entry.id)
            if let error {
                let nsError = error as NSError
                if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
                    self.refresh()
                    return
                }
                self.states[entry.id] = .failed("Download failed: \(error.localizedDescription)")
                return
            }
            guard let location else {
                self.states[entry.id] = .failed("Download failed: no file arrived.")
                return
            }
            self.states[entry.id] = .verifying
            self.resumeData[entry.id] = nil
            // The main actor does bookkeeping only from
            // here (v0.56.2): the staging rename, the
            // verify pass, and the landing move all run
            // inside verifyAndLand's detached task, so no
            // file motion of any size ever rides the main
            // thread at the end of a download.
            self.verifyAndLand(entry: entry, staging: location)
        }
    }

    /// Launch reconciliation's door into the same pass the
    /// fresh-arrival path takes: the arrived file is
    /// already staged as a .partial, so there is no staging
    /// rename to run first.
    private func verifyPartial(entry: ModelDownloadEntry) {
        verifyAndLand(entry: entry, staging: nil)
    }

    /// The whole finish, off the main actor (v0.56.2):
    /// stage the arrived file as a .partial (fresh arrivals
    /// only), run the verify-before-use pass over it — size
    /// AND sha256 must match the manifest — then move it
    /// into place. Anything that fails is deleted and
    /// reported. Only the outcome publish (the state, the
    /// active-brain resolution, a pair's next leg) returns
    /// to the main actor; every byte of file motion and
    /// hashing stays in this detached task, at any file
    /// size. Shared by the fresh-arrival path and launch
    /// reconciliation, and trailed stage by stage in
    /// DownloadTrail so a death anywhere along it names
    /// the stage it died in.
    private func verifyAndLand(entry: ModelDownloadEntry, staging: URL?) {
        let partial = ModelStore.directory.appendingPathComponent(entry.fileName + ".partial")
        Task.detached(priority: .utility) {
            DownloadTrail.note(entry, "verifying")
            if let staging {
                try? FileManager.default.removeItem(at: partial)
                do {
                    try FileManager.default.moveItem(at: staging, to: partial)
                } catch {
                    DownloadTrail.note(entry, "failed-stage")
                    await MainActor.run { [weak self] in
                        self?.states[entry.id] = .failed("Download failed: couldn't store the file (\(error.localizedDescription)).")
                    }
                    return
                }
            }
            let sizeOK = ((try? FileManager.default.attributesOfItem(atPath: partial.path))?[.size] as? NSNumber)?.int64Value == entry.bytes
            // Size is ALWAYS checked. The hash is checked
            // when the entry carries one; a custom brain
            // whose repo publishes no checksum (v0.38.0)
            // passes on size alone — the honest degradation,
            // named in the entry's own description, never a
            // silent skip dressed up as a verification.
            let hashOK = entry.sha256.map { expected in
                (try? Self.sha256Hex(of: partial, trailEntry: entry, expectedBytes: entry.bytes)) == expected
            } ?? true
            guard sizeOK && hashOK else {
                DownloadTrail.note(entry, "failed-verify")
                try? FileManager.default.removeItem(at: partial)
                await MainActor.run { [weak self] in
                    self?.states[entry.id] = .failed("The download didn't match the manifest (size or integrity check failed) and was removed. Try again.")
                }
                return
            }
            DownloadTrail.note(entry, "verified")
            let dest = ModelStore.fileURL(for: entry)
            try? FileManager.default.removeItem(at: dest)
            do {
                try FileManager.default.moveItem(at: partial, to: dest)
            } catch {
                DownloadTrail.note(entry, "failed-land")
                await MainActor.run { [weak self] in
                    self?.states[entry.id] = .failed("Downloaded and verified, but couldn't move into place: \(error.localizedDescription)")
                }
                return
            }
            DownloadTrail.note(entry, "registered")
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.states[entry.id] = .ready
                self.activeEntryID = ActiveBrain.resolved()?.id
                DownloadTrail.note(entry, "ready")
                self.legLanded(entry)
            }
        }
    }

    /// A file just landed and verified (v0.48.0): if it was
    /// the model half of a pair whose projector is still
    /// missing, start the projector leg — the pair is one
    /// offer, so it completes itself. If another download
    /// has taken the pipe by now, the leg waits: the pair's
    /// derived state offers Download, which resumes with
    /// the missing leg (see download(_:)).
    private func legLanded(_ leg: ModelDownloadEntry) {
        guard let projector = leg.projector,
              !ModelStore.filePresent(fileName: projector.fileName, bytes: projector.bytes),
              activeTasks.isEmpty,
              let legEntry = leg.projectorLegEntry() else { return }
        startLeg(legEntry)
    }

    /// Streaming sha256 with a FLAT memory profile
    /// (v0.58.2): one preallocated buffer, reused for
    /// every read, so the pass's peak footprint is the
    /// chunk size no matter how large the file is. The
    /// pre-v0.58.2 loop read through FileHandle, whose
    /// chunks are Objective-C-backed and autoreleased;
    /// inside one long detached-task invocation nothing
    /// drained the pool between its ~1,170 iterations
    /// over a 4.69 GB file, the footprint grew with the
    /// file, and iOS jetsam killed the process mid-hash
    /// (the trail showed "verifying" with no "verified"
    /// after it, three attempts running, while 2.5 GB
    /// files finished under the kill line). This loop
    /// reads with POSIX read() straight into the reused
    /// buffer — no per-chunk allocation exists to drain
    /// — feeds SHA256 through its buffer-pointer API,
    /// and still wraps each iteration in an explicit
    /// autoreleasepool, so nothing per-iteration can
    /// survive the iteration whatever it is backed by.
    /// When a trail entry and its expected byte count
    /// are supplied (the download verify path), the pass
    /// breadcrumbs its quarter steps — verifying-25,
    /// verifying-50, verifying-75 — so a death inside a
    /// future hash still says how far it got.
    nonisolated static func sha256Hex(of url: URL, trailEntry: ModelDownloadEntry? = nil, expectedBytes: Int64 = 0) throws -> String {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: nil)
        }
        defer { close(fd) }
        var hasher = SHA256()
        var buffer = [UInt8](repeating: 0, count: 4 * 1024 * 1024)
        var hashed: Int64 = 0
        var notedQuarter = 0
        while true {
            let chunkBytes = autoreleasepool { () -> Int in
                let n = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
                guard n > 0 else { return n }
                buffer.withUnsafeBytes { raw in
                    hasher.update(bufferPointer: UnsafeRawBufferPointer(start: raw.baseAddress, count: n))
                }
                return n
            }
            if chunkBytes == 0 { break }
            if chunkBytes < 0 {
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: nil)
            }
            hashed += Int64(chunkBytes)
            if let trailEntry, expectedBytes > 0 {
                let quarter = min(3, Int(hashed * 4 / expectedBytes))
                while notedQuarter < quarter {
                    notedQuarter += 1
                    DownloadTrail.note(trailEntry, "verifying-\(notedQuarter * 25)")
                }
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - URLSessionDownloadDelegate

extension ModelLibrary: URLSessionDownloadDelegate {
    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didFinishDownloadingTo location: URL) {
        // The temp file dies when this callback returns — move
        // it synchronously here, verify later.
        guard let id = downloadTask.taskDescription,
              let entry = GUSModelManifest.entry(id: id) else { return }
        let staging = ModelStore.directory.appendingPathComponent(entry.fileName + ".incoming")
        try? FileManager.default.removeItem(at: staging)
        let moved = (try? FileManager.default.moveItem(at: location, to: staging)) != nil
        if moved {
            DownloadTrail.note(entry, "downloaded")
        } else {
            DownloadTrail.note(entry, "failed-arrive")
        }
        finishDownload(entry: entry, location: moved ? staging : nil, error: nil)
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        guard let id = task.taskDescription,
              let entry = GUSModelManifest.entry(id: id) else { return }
        if let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            Task { @MainActor in self.resumeData[id] = data }
        }
        finishDownload(entry: entry, location: nil, error: error)
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                                didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                                totalBytesExpectedToWrite: Int64) {
        guard let id = downloadTask.taskDescription,
              let entry = GUSModelManifest.entry(id: id) else { return }
        let expected = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : entry.bytes
        let fraction = min(1, max(0, Double(totalBytesWritten) / Double(expected)))
        Task { @MainActor in
            // Throttled (v0.56.1): the session reports
            // progress per buffer flush — over a multi-GB
            // download that is tens of thousands of
            // callbacks, and republishing @Published state
            // on every one churns every screen watching
            // the library for the whole transfer. The
            // shown fraction moves in half-percent steps
            // and always lands on 100%; nothing a person
            // can see is lost.
            if case .downloading(let shown) = self.states[id],
               fraction >= 1 || abs(fraction - shown) >= 0.005 {
                self.states[id] = .downloading(fraction)
            }
        }
    }

    /// Every event the system held for the background session
    /// has now been delivered — the moment to run the
    /// completion handler the AppDelegate parked, which tells
    /// the system this background wake is fully handled and
    /// the app may be suspended again.
    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            let handler = GUSBackgroundSessionEvents.completionHandler
            GUSBackgroundSessionEvents.completionHandler = nil
            handler?()
        }
    }
}
