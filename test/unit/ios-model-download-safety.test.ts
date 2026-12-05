/**
 * v0.56.1: the large-download safety pins.
 *
 * Glenn's field report on v0.56.0 (2026-12-04): downloading
 * the Smarter brain — Llama 3.1 8B Q4_K_S, 4,692,673,952
 * bytes, the library's first file over 4 GiB — crashed
 * the app on his iPhone, while the 2.5 GB brains landed
 * fine. The investigation read the whole path the
 * download touches (ModelDownloader.swift, ModelStore,
 * the verify pass, BrainSearch, the cards):
 *
 *  - The transfer was ALREADY file-backed end to end: a
 *    background URLSessionDownloadTask writes to disk,
 *    and the verify hash streams in 4 MB chunks. No step
 *    accumulates a model file in a Data buffer, and every
 *    byte count on the path is Int64. Those properties
 *    are pinned here so they can never quietly regress —
 *    they are exactly the failure shape a 4 GiB+ file
 *    would expose first.
 *  - Two real gaps WERE in the path, and this build
 *    closes them: nothing checked the phone had room
 *    before starting a multi-GB download (a phone that
 *    couldn't hold the file found out mid-transfer or
 *    at the landing move, opaquely), and the progress
 *    delegate republished @Published state on EVERY
 *    buffer-flush callback — tens of thousands of
 *    main-actor state writes over one 4.69 GB transfer,
 *    re-rendering every screen that watches the library.
 *    The pins below hold both fixes in place: the
 *    capacity check runs before any leg starts and
 *    refuses in plain words, and progress moves in
 *    half-percent steps.
 *
 * v0.56.2: the crash persisted, and Glenn's report
 * pinned the moment — the very END of the download,
 * "when it is verifying or similar". The finish path
 * (delegate landing → verify → registration → the
 * ready state's observers → the inference seam) was
 * re-audited line by line. Honest result: no culprit
 * in the app's code — nothing at finish loads, probes,
 * parses, or re-reads the model, and every step that
 * touches bytes was already bounded and off-main. So
 * this build pins the two changes it does make:
 * (1) ALL finish-path file motion (the staging rename
 * and the landing move used to ride the main actor)
 * now runs inside the detached verify task — the main
 * actor does bookkeeping only; (2) a DownloadTrail
 * breadcrumb (downloaded → verifying → verified →
 * registered → ready, plus failed-<stage>) lands in a
 * small capped file beside the brains, so the next
 * field failure names its stage instead of guessing.
 *
 * v0.58.2: the trail named the stage. On v0.58.1 both
 * 4.69 GB brains (Smarter, Most open Smarter) wrote
 * "downloaded" → "verifying" → nothing, three attempts
 * running, while the 2.5 GB class verifies fine — death
 * inside the hash pass, size-correlated, 100%
 * reproducible. The old loop read via FileHandle, whose
 * chunks are Objective-C-backed and autoreleased, and
 * ran inside ONE long detached-task invocation with no
 * autoreleasepool anywhere: ~1,170 iterations of
 * undrained 4 MB chunks grew the footprint with the
 * file until iOS jetsam killed the process mid-hash.
 * The pins below hold the rewrite: one preallocated
 * buffer reused for every chunk (POSIX read, SHA256's
 * buffer-pointer API), an explicit autoreleasepool per
 * iteration, no per-iteration allocation surviving the
 * iteration — peak memory is O(chunk) at any file
 * size — plus verifying-25/50/75 quarter-step
 * breadcrumbs inside the hash, so a future mid-hash
 * death still says how far it got.
 */
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const root = process.cwd();
const read = (p: string) => readFileSync(join(root, p), "utf8");

const modelDownloader = read("apps/ios/Shared/ModelDownloader.swift");
const swiftManifest = read("apps/ios/Shared/ModelManifest.swift");

// The download door: from download(_:) to the leg starter
// it guards.
const downloadRegion = modelDownloader.slice(
  modelDownloader.indexOf("func download(_ entry: ModelDownloadEntry)"),
  modelDownloader.indexOf("private func startLeg"),
);

// The verify hash: from its declaration to the class's
// end (the delegate MARK that follows it).
const hashRegion = modelDownloader.slice(
  modelDownloader.indexOf("static func sha256Hex"),
  modelDownloader.indexOf("// MARK: - URLSessionDownloadDelegate"),
);

// The progress delegate callback.
const progressRegion = modelDownloader.slice(
  modelDownloader.indexOf("didWriteData bytesWritten"),
  modelDownloader.indexOf("/// Every event the system held"),
);

// The completion bookkeeping: from finishDownload's
// declaration to the reconciliation door below it.
const finishRegion = modelDownloader.slice(
  modelDownloader.indexOf("private nonisolated func finishDownload"),
  modelDownloader.indexOf("private func verifyPartial"),
);

// The detached finish itself: staging, verify, landing.
const landRegion = modelDownloader.slice(
  modelDownloader.indexOf("private func verifyAndLand"),
  modelDownloader.indexOf("private func legLanded"),
);

// The breadcrumb writer.
const trailRegion = modelDownloader.slice(
  modelDownloader.indexOf("enum DownloadTrail"),
  modelDownloader.indexOf("@MainActor\nfinal class ModelLibrary"),
);

test("download: the transfer is a file-backed download task, never an in-memory fetch", () => {
  assert.ok(
    modelDownloader.includes("session.downloadTask(with: entry.url)"),
    "downloads start as URLSessionDownloadTasks, which stream to a file on disk",
  );
  assert.ok(
    modelDownloader.includes("session.downloadTask(withResumeData:"),
    "interrupted downloads resume through the same file-backed task",
  );
  assert.ok(
    !modelDownloader.includes("URLSession.shared.data"),
    "no step of the download may fetch the file into memory with the async data API",
  );
  assert.ok(
    !modelDownloader.includes("dataTask"),
    "no step of the download may ride a data task (which accumulates the body in RAM)",
  );
  assert.ok(
    !modelDownloader.includes("Data(contentsOf"),
    "nothing in the download path may read a model file whole into a Data buffer",
  );
});

test("verify: the sha256 pass hashes the file in bounded chunks", () => {
  assert.ok(hashRegion.length > 0, "sha256Hex is present");
  assert.ok(
    hashRegion.includes("var buffer = [UInt8](repeating: 0, count: 4 * 1024 * 1024)"),
    "the hash allocates ONE 4 MB buffer for the whole pass — the chunk is the memory ceiling",
  );
  assert.ok(
    !hashRegion.includes("Data(contentsOf"),
    "the hash must never load the whole file to hash it",
  );
});

test("verify: the hash loop's memory is flat — reused buffer, drained pool, no accumulation", () => {
  assert.ok(hashRegion.length > 0, "sha256Hex is present");
  // The buffer is allocated ONCE, before the loop; the
  // loop itself only reads into it.
  const allocAt = hashRegion.indexOf("var buffer = [UInt8](repeating: 0");
  const loopAt = hashRegion.indexOf("while true");
  assert.ok(allocAt >= 0 && loopAt > allocAt, "the one buffer is allocated before the read loop, never inside it");
  assert.ok(
    hashRegion.includes("read(fd, $0.baseAddress, $0.count)"),
    "each chunk is a POSIX read straight into the reused buffer — no per-chunk Data exists",
  );
  assert.ok(
    hashRegion.includes("hasher.update(bufferPointer:"),
    "the hasher is fed through its buffer-pointer API, not a copied chunk",
  );
  assert.ok(
    hashRegion.includes("let chunkBytes = autoreleasepool {"),
    "every iteration runs inside an explicit autoreleasepool — nothing per-iteration survives the iteration",
  );
  assert.ok(
    !hashRegion.includes("read(upToCount:"),
    "the FileHandle chunk read is gone — its autoreleased chunks were the accumulation the field crash exposed",
  );
  assert.ok(
    !hashRegion.includes("FileHandle"),
    "the hash pass holds no FileHandle at all anymore",
  );
  assert.ok(
    !hashRegion.includes("hasher.update(data:"),
    "no Data is ever handed to the hasher — there is no chunk object to accumulate",
  );
  assert.ok(
    !/\+= Data|append\(contentsOf/.test(hashRegion),
    "nothing in the loop grows by appending chunk bytes",
  );
});

test("verify: the hash pass breadcrumbs its quarter steps", () => {
  assert.ok(hashRegion.length > 0, "sha256Hex is present");
  assert.ok(
    hashRegion.includes('DownloadTrail.note(trailEntry, "verifying-\\(notedQuarter * 25)")'),
    "crossing each quarter of the expected bytes leaves a verifying-25/50/75 breadcrumb",
  );
  assert.ok(
    hashRegion.includes("min(3, Int(hashed * 4 / expectedBytes))"),
    "the quarter is computed from hashed-vs-expected Int64 bytes and capped at 75% — the 100% mark is the verified line's job",
  );
  assert.ok(
    landRegion.includes("sha256Hex(of: partial, trailEntry: entry, expectedBytes: entry.bytes)"),
    "the download verify path supplies the entry and its expected size, so its hash is the breadcrumbed one",
  );
});

test("sizes: every byte count on the download path is Int64", () => {
  assert.ok(
    swiftManifest.includes("let bytes: Int64"),
    "manifest entries carry their size as Int64 (a 4 GiB+ file overflows 32 bits)",
  );
  assert.ok(
    modelDownloader.includes("var bytes: Int64"),
    "the persisted download record carries its expected size as Int64",
  );
  assert.ok(
    modelDownloader.includes("downloadHeadroomBytes: Int64"),
    "the room check's headroom is Int64 like the sizes it is added to",
  );
});

test("room: the download checks free space before any leg starts, and refuses in plain words", () => {
  assert.ok(
    modelDownloader.includes("volumeAvailableCapacityForImportantUsageKey"),
    "free space is read from the model volume's important-usage capacity",
  );
  const checkAt = downloadRegion.indexOf("availableDiskBytes()");
  const legAt = downloadRegion.indexOf("startLeg(");
  assert.ok(checkAt >= 0, "download(_:) consults the free-space gauge");
  assert.ok(legAt >= 0, "download(_:) still starts legs through startLeg");
  assert.ok(
    checkAt < legAt,
    "the room check runs BEFORE the first leg starts — never after bytes are already flowing",
  );
  assert.ok(
    downloadRegion.includes("There isn't room on this iPhone for this brain"),
    "a phone without room hears why in plain words, as a failed state — not a crash or a silent no-op",
  );
  assert.ok(
    downloadRegion.includes("bytesStillNeeded(for: entry)"),
    "the check judges the bytes still missing, so a pair resuming between legs isn't charged twice",
  );
});

test("progress: the delegate republishes in half-percent steps, not per buffer flush", () => {
  assert.ok(progressRegion.length > 0, "the didWriteData delegate is present");
  assert.ok(
    progressRegion.includes("abs(fraction - shown) >= 0.005"),
    "a progress callback only republishes when the shown fraction moved half a percent",
  );
  assert.ok(
    progressRegion.includes("fraction >= 1"),
    "the final callback always lands the bar on 100%",
  );
});

test("finish: the main actor does bookkeeping only — no file motion at the end of a download", () => {
  assert.ok(finishRegion.length > 0, "finishDownload is present");
  assert.ok(
    !finishRegion.includes("moveItem"),
    "finishDownload must not move files on the main actor (the staging rename lives in the detached task)",
  );
  assert.ok(
    !finishRegion.includes("removeItem"),
    "finishDownload must not delete files on the main actor either",
  );
  assert.ok(
    finishRegion.includes("verifyAndLand(entry: entry, staging: location)"),
    "a fresh arrival hands its staged file to the detached finish",
  );
  assert.ok(
    modelDownloader.includes("verifyAndLand(entry: entry, staging: nil)"),
    "launch reconciliation reaches the same detached finish through verifyPartial",
  );
});

test("finish: staging, verify, and the landing move all run inside the detached task", () => {
  assert.ok(landRegion.length > 0, "verifyAndLand is present");
  assert.ok(
    landRegion.includes("Task.detached(priority: .utility)"),
    "the finish runs detached at utility priority, off the main actor",
  );
  assert.ok(
    landRegion.includes("moveItem(at: staging, to: partial)"),
    "the staging rename happens inside the detached task, not on the main actor",
  );
  assert.ok(
    landRegion.includes("moveItem(at: partial, to: dest)"),
    "the landing move happens inside the detached task, not on the main actor",
  );
  const verifiedAt = landRegion.indexOf('DownloadTrail.note(entry, "verified")');
  const landedAt = landRegion.indexOf("moveItem(at: partial, to: dest)");
  assert.ok(
    verifiedAt >= 0 && landedAt > verifiedAt,
    "the file is verified BEFORE it is moved into place — never the other way round",
  );
});

test("trail: every finish stage leaves a breadcrumb in a small capped file", () => {
  assert.ok(trailRegion.length > 0, "DownloadTrail is present");
  assert.ok(
    trailRegion.includes("download-trail.txt"),
    "the trail lives in one small file beside the brains",
  );
  assert.ok(
    trailRegion.includes("seekToEnd()"),
    "notes append to the trail — the file is never re-read or rebuilt whole",
  );
  assert.ok(
    trailRegion.includes("16 * 1024"),
    "the trail is capped, so the breadcrumb itself can never grow into a problem",
  );
  for (const stage of ["downloaded", "verifying", "verified", "registered", "ready"]) {
    assert.ok(
      modelDownloader.includes(`DownloadTrail.note(entry, "${stage}")`),
      `the ${stage} stage is breadcrumbed`,
    );
  }
  for (const stage of ["failed-arrive", "failed-stage", "failed-verify", "failed-land"]) {
    assert.ok(
      modelDownloader.includes(`DownloadTrail.note(entry, "${stage}")`),
      `a death at ${stage} names itself in the trail`,
    );
  }
});
