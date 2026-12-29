import Combine
import Foundation
import UIKit

/// Bring your own 3D avatar (v0.87.0): the operator can
/// import a .vrm model (an Avaturn or VRoid Studio
/// export, anyone's) in Settings → Voice, and it stands
/// on the call stage for every persona while it is on
/// file and enabled — a global override in v1;
/// per-persona models are a later refinement. The Mac
/// has had the same door since v0.79.0
/// (~/.gus/state/desktop/model.vrm); this is the iPhone
/// half, so the feature reads the same on both.
///
/// The file is COPIED into the app container
/// (Application Support/CustomAvatar/custom.vrm), so the
/// choice survives the original moving or being deleted
/// in Files. Nothing imported here is uploaded anywhere:
/// the stage serves it from this phone, the same
/// private scheme handler that serves the bundled pair.
/// The model itself stays the operator's — GUS ships no
/// imported model and redistributes none.
final class CustomAvatarStore: ObservableObject {
    static let shared = CustomAvatarStore()

    /// The stage's name for the imported model — the
    /// scheme handler serves this name from the app
    /// container instead of the bundle.
    static let stageFileName = "custom.vrm"

    private static let enabledKey = "gus.avatar.custom.enabled"
    private static let revisionKey = "gus.avatar.custom.revision"

    /// Whether the imported model overrides the stock
    /// pair. Importing turns it on; Remove turns it off
    /// and deletes the copy. Persisted, so the choice
    /// survives launches.
    @Published private(set) var enabled: Bool
    /// Bumped on every import/remove and folded into the
    /// stage request, so a swapped model can never be
    /// served from a stale page cache (the v0.86.0
    /// lesson: a cached stage kept the previous model).
    @Published private(set) var revision: Int
    /// Plain-English problem with the file on record
    /// (missing, or no longer a readable VRM), shown in
    /// Settings; nil when all is well. The stage falls
    /// back to the stock pair whenever this is set —
    /// never a blank stage.
    @Published private(set) var problem: String?
    /// Size and import date of the copy on file, for the
    /// Settings state line; nil when no model is kept.
    @Published private(set) var fileSize: Int64?
    @Published private(set) var importedAt: Date?

    private init() {
        enabled = UserDefaults.standard.bool(forKey: Self.enabledKey)
        revision = UserDefaults.standard.integer(forKey: Self.revisionKey)
        refresh()
    }

    /// Where the imported copy lives.
    static var fileURL: URL {
        let support = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return support
            .appendingPathComponent("CustomAvatar", isDirectory: true)
            .appendingPathComponent(stageFileName)
    }

    /// Whether the stage should wear the imported model
    /// right now: enabled, on file, and still a readable
    /// VRM at last check.
    var isActive: Bool {
        enabled && problem == nil && fileSize != nil
    }

    /// The stage model for a call: the imported model
    /// when it is active, else the persona's stock model.
    /// Pure precedence, pinned by test.
    static func stageModelFile(customActive: Bool, revision: Int,
                               stockModelFile: String) -> String {
        customActive ? "\(stageFileName)?v=\(revision)" : stockModelFile
    }

    /// Minimal VRM validation (v0.87.0): a VRM is a
    /// binary glTF — "glTF" magic up front, then a JSON
    /// chunk that must declare the VRM extension (VRM
    /// 0.x spells it "VRM", 1.0 "VRMC_vrm"). Anything
    /// else is refused with words the operator can act
    /// on, before a byte is copied. Pure, pinned by test
    /// through its source shape.
    static func validationProblem(in data: Data) -> String? {
        guard data.count >= 20,
              data.prefix(4) == Data("glTF".utf8) else {
            return "That file isn't a VRM model — the 3D stage needs a .vrm export (Avaturn and VRoid Studio both make them)."
        }
        // Chunk 0 header at byte 12: length, then "JSON".
        let chunkLength = data.withUnsafeBytes {
            $0.loadUnaligned(fromByteOffset: 12, as: UInt32.self)
        }
        let jsonStart = 20
        let jsonEnd = min(data.count, jsonStart + Int(chunkLength))
        guard jsonEnd > jsonStart,
              let json = String(data: data[jsonStart..<jsonEnd],
                                encoding: .utf8),
              json.contains("\"VRM\"") || json.contains("VRMC_vrm") else {
            return "That file is a 3D model, but not a VRM avatar — export it as .vrm (Avaturn and VRoid Studio both offer that) and import the .vrm."
        }
        return nil
    }

    /// Import the operator's pick: read it under its
    /// security scope, validate, copy into the container,
    /// and switch the stage to it (which also turns the
    /// 3D avatar switch on, so the import is visible on
    /// the next call without a second hunt). Returns a
    /// plain-English problem, or nil when it landed.
    @discardableResult
    func importModel(from url: URL) -> String? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return "That file couldn't be read — try picking it again from Files."
        }
        return importModel(data: data)
    }

    /// Import model bytes already in hand (v0.94.0:
    /// the Avatar Creator generates its .vrm on this
    /// iPhone and lands it through the same door —
    /// same validation, same copy, same switch-on).
    /// Returns a plain-English problem, or nil.
    @discardableResult
    func importModel(data: Data) -> String? {
        if let problem = Self.validationProblem(in: data) {
            return problem
        }
        do {
            try FileManager.default.createDirectory(
                at: Self.fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true)
            try data.write(to: Self.fileURL, options: .atomic)
        } catch {
            return "The model couldn't be saved on this iPhone: \(error.localizedDescription)"
        }
        enabled = true
        UserDefaults.standard.set(true, forKey: Self.enabledKey)
        UserDefaults.standard.set(true, forKey: "gus.avatar.vrm3d")
        bumpRevision()
        refresh()
        return nil
    }

    /// Watch portrait (v0.92.3): a still of the
    /// imported model captured from the stage on this
    /// phone, kept beside the model and synced to the
    /// wrist at runtime. The operator's own imported
    /// file only — personal-use license, never bundled
    /// or committed; replace with a licensed avatar
    /// before App Store distribution.
    static var watchPortraitURL: URL {
        fileURL.deletingLastPathComponent()
            .appendingPathComponent("watch-portrait.jpg")
    }

    func watchPortraitJPEG() -> Data? {
        try? Data(contentsOf: Self.watchPortraitURL)
    }

    /// Save a stage capture as the watch portrait:
    /// composited on navy (the stage is transparent),
    /// downscaled to wrist size, JPEG. The capture is
    /// aspect-filled into the square with a centered
    /// crop on both axes (v0.92.11) — never stretched
    /// into it, which squashed the face and left it
    /// wherever the stage framing had put it; the wrist
    /// then centers the square on the watch face.
    func saveWatchPortrait(_ image: UIImage) {
        // Head+shoulders square crop (v0.100.36):
        // .35 aspect-FIT the tall stage snapshot into
        // a square, so the face shrank small with a
        // dark hood halo (Glenn screenshot). Crop a
        // full-width square from the upper stage —
        // head+shoulders fill the width, face large
        // and centered, no halo — then fill 512.
        let side: CGFloat = 512
        guard image.size.width > 0, image.size.height > 0 else { return }
        let cropSide = min(image.size.width, image.size.height)
        let cropY = min(
            max(0, image.size.height * 0.04),
            max(0, image.size.height - cropSide))
        let cropRect = CGRect(
            x: (image.size.width - cropSide) / 2, y: cropY,
            width: cropSide, height: cropSide)
        let scale = image.scale
        let pixelRect = CGRect(
            x: cropRect.origin.x * scale,
            y: cropRect.origin.y * scale,
            width: cropRect.width * scale,
            height: cropRect.height * scale)
        let cropped = image.cgImage?.cropping(to: pixelRect)
            .map { UIImage(cgImage: $0, scale: scale,
                           orientation: image.imageOrientation) }
            ?? image
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: side, height: side))
        let composed = renderer.image { context in
            UIColor(red: 0.03, green: 0.07, blue: 0.18, alpha: 1)
                .setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
            cropped.draw(in: CGRect(
                x: 0, y: 0, width: side, height: side))
        }
        if let jpeg = composed.jpegData(compressionQuality: 0.92) {
            try? jpeg.write(to: Self.watchPortraitURL, options: .atomic)
            // New crop must re-sync to the wrist even
            // when the model itself did not change.
            revision += 1
            UserDefaults.standard.set(revision, forKey: Self.revisionKey)
        }
    }

    /// Back to the stock pair: delete the copy, clear
    /// the switch, and let the next call wear Seed-san /
    /// the sample model again.
    func removeModel() {
        try? FileManager.default.removeItem(at: Self.fileURL)
        try? FileManager.default.removeItem(at: Self.watchPortraitURL)
        enabled = false
        UserDefaults.standard.set(false, forKey: Self.enabledKey)
        bumpRevision()
        refresh()
    }

    private func bumpRevision() {
        revision += 1
        UserDefaults.standard.set(revision, forKey: Self.revisionKey)
    }

    /// Re-read the copy on file: size, date, and whether
    /// it still validates. Runs at launch and after every
    /// import/remove, so a file deleted or damaged behind
    /// the app's back falls back to stock with a Settings
    /// note instead of a broken stage.
    private func refresh() {
        let path = Self.fileURL.path
        guard FileManager.default.fileExists(atPath: path) else {
            fileSize = nil
            importedAt = nil
            problem = enabled
                ? "Your imported avatar file is missing, so calls use the stock 3D pair. Import it again to bring it back."
                : nil
            return
        }
        let attributes = try? FileManager.default.attributesOfItem(atPath: path)
        fileSize = (attributes?[.size] as? NSNumber)?.int64Value
        importedAt = attributes?[.modificationDate] as? Date
        // Validate the head only — magic + JSON chunk —
        // never the whole model on every launch.
        if let handle = try? FileHandle(forReadingFrom: Self.fileURL),
           let head = try? handle.read(upToCount: 1_048_576) {
            try? handle.close()
            problem = Self.validationProblem(in: head)
                .map { _ in
                    "Your imported avatar file no longer reads as a VRM model, so calls use the stock 3D pair. Remove it or import it again."
                }
        } else {
            problem = "Your imported avatar file couldn't be read, so calls use the stock 3D pair. Remove it or import it again."
        }
    }
}
