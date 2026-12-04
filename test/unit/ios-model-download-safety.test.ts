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
    hashRegion.includes("handle.read(upToCount: 4 * 1024 * 1024)"),
    "the hash reads the file 4 MB at a time — bounded memory at any file size",
  );
  assert.ok(
    !hashRegion.includes("Data(contentsOf"),
    "the hash must never load the whole file to hash it",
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
