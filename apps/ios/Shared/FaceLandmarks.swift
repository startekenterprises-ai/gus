import Foundation
import UIKit
import Vision

/// Landmark face geometry (v0.70.0 — the avatar panel
/// round's unanimous first fix, 2026-12-06: "putting the
/// mouth where the lips actually are," with the discipline
/// to not animate a face that can't be placed).
///
/// Through v0.69.0 every face's mouth came from its
/// PersonaFace record: measured by hand (vision-grounded,
/// in v0.32.0) for the shipped portraits, and nothing at
/// all behind a borrowed face beyond that same record.
/// This file adds the on-device pass the panel prescribed:
/// Apple Vision finds the face in the portrait itself —
/// lips, eyes, pose — and the geometry is DERIVED from the
/// landmarks instead of estimated. It runs once per
/// portrait, on this phone, and the verdict is cached
/// (gus.faceGeometry.v1); no image ever leaves the device,
/// and no model is added — Vision is the system's own.
///
/// THE GATE is the other half of the panel's answer, the
/// part five seats proposed independently: when Vision
/// cannot find a confident, roughly frontal face — an
/// angle, an occlusion, a non-face — the portrait gets NO
/// mouth. The call screen shows the still portrait with
/// its speaking treatment (the swelling disc, the pulse
/// ring, the breathing sway) and the mouth patch is simply
/// never drawn. A mouth in the wrong place is worse than
/// no mouth; the gate is what makes the derived geometry
/// safe to trust on an arbitrary photo.
///
/// The fallback ladder, per face:
///   1. a cached Vision verdict — placed geometry when the
///      pass found the face, a gated verdict when it did
///      not (a gated verdict stands until the portrait
///      itself changes; the pass is not re-run on hope);
///   2. before any verdict exists (and if the pass cannot
///      run at all), the PersonaFace record's measured
///      mouth — the shipped portraits were measured for
///      exactly this, so a first call is never mouthless
///      while Vision thinks;
///   3. blink waits for a placed verdict: the measured
///      records carry no eyes, and an eyelid drawn at a
///      guessed eye is the mouth-on-the-chin failure all
///      over again.
///
/// All geometry here is in FULL-ART fractions (the whole
/// portrait, top-left origin, y down) — the space the
/// v0.32.0 measurements were taken in. FaceGeometryResolver
/// converts into a PersonaFace crop window the same way
/// those measurements were converted: (value − origin) ÷
/// side. The gate's arithmetic (assess) is a pure function
/// of plain numbers, so the suite pins it directly and a
/// landmark set that does not form a plausible face —
/// mouth above the eye line, lips wider than the head —
/// is rejected by construction, never drawn.

// MARK: - The derived record

/// One portrait's Vision verdict, cached. When
/// `mouthPlaced` is false the geometry fields are zero
/// and meaningless — the verdict is the whole record:
/// this photo does not carry a mouth. Eye fields are
/// optional inside a placed verdict: a face can place
/// its lips and still not offer eyes worth blinking.
struct FaceGeometry: Codable, Equatable {
    var mouthPlaced: Bool
    var mouthCenterX: Double
    var mouthCenterY: Double
    var mouthWidth: Double
    var leftEyeCenterX: Double?
    var leftEyeCenterY: Double?
    var rightEyeCenterX: Double?
    var rightEyeCenterY: Double?
    var eyeWidth: Double?

    /// The gated verdict: no geometry, no mouth.
    static let gated = FaceGeometry(
        mouthPlaced: false,
        mouthCenterX: 0, mouthCenterY: 0, mouthWidth: 0,
        leftEyeCenterX: nil, leftEyeCenterY: nil,
        rightEyeCenterX: nil, rightEyeCenterY: nil,
        eyeWidth: nil)
}

/// A point in fractions, for the resolver's output.
struct FacePoint: Equatable {
    let x: Double
    let y: Double
}

/// A face as the call screen consumes it: the mouth and
/// eyes in the PersonaFace crop window's own fractions
/// (the space AvatarFaceView draws in), plus the gate's
/// word on whether a mouth may be drawn at all.
struct ResolvedFaceGeometry: Equatable {
    /// False exactly when a cached Vision verdict gated
    /// this portrait: the mouth patch is not drawn.
    let mouthAllowed: Bool
    let mouthCenter: FacePoint
    let mouthWidth: Double
    /// Both nil unless a placed verdict measured them —
    /// the blink draws only on measured eyes.
    let leftEye: FacePoint?
    let rightEye: FacePoint?
    let eyeWidth: Double
}

// MARK: - Resolution (pure)

enum FaceGeometryResolver {
    /// The face the call screen draws, from its measured
    /// record and whatever verdict the cache holds:
    /// a placed verdict's geometry (converted into the
    /// crop window) outranks the record; a gated verdict
    /// forbids the mouth outright; no verdict yet means
    /// the record stands, eyes unmeasured.
    static func resolve(face: PersonaFace, derived: FaceGeometry?) -> ResolvedFaceGeometry {
        if let derived {
            guard derived.mouthPlaced else {
                return ResolvedFaceGeometry(
                    mouthAllowed: false,
                    mouthCenter: FacePoint(x: face.mouthCenterX, y: face.mouthCenterY),
                    mouthWidth: face.mouthWidth,
                    leftEye: nil, rightEye: nil, eyeWidth: 0)
            }
            func convert(_ point: FacePoint) -> FacePoint {
                FacePoint(
                    x: (point.x - face.cropOriginX) / face.cropSide,
                    y: (point.y - face.cropOriginY) / face.cropSide)
            }
            var leftEye: FacePoint?
            var rightEye: FacePoint?
            if let lx = derived.leftEyeCenterX, let ly = derived.leftEyeCenterY,
               let rx = derived.rightEyeCenterX, let ry = derived.rightEyeCenterY {
                leftEye = convert(FacePoint(x: lx, y: ly))
                rightEye = convert(FacePoint(x: rx, y: ry))
            }
            return ResolvedFaceGeometry(
                mouthAllowed: true,
                mouthCenter: convert(FacePoint(x: derived.mouthCenterX, y: derived.mouthCenterY)),
                mouthWidth: derived.mouthWidth / face.cropSide,
                leftEye: leftEye, rightEye: rightEye,
                eyeWidth: (derived.eyeWidth ?? 0) / face.cropSide)
        }
        return ResolvedFaceGeometry(
            mouthAllowed: true,
            mouthCenter: FacePoint(x: face.mouthCenterX, y: face.mouthCenterY),
            mouthWidth: face.mouthWidth,
            leftEye: nil, rightEye: nil, eyeWidth: 0)
    }
}

// MARK: - The landmark pass

enum FaceLandmarkDeriver {
    /// Run Vision over one portrait and return the
    /// verdict. Blocking — the store calls it off the
    /// main thread. A completed pass always answers,
    /// placed or gated; nil means the request itself
    /// failed, which is NOT a verdict — the store caches
    /// nothing for it, the measured record stands, and a
    /// later appearance may try the pass again.
    static func derive(from image: CGImage) -> FaceGeometry? {
        let request = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return nil
        }
        guard let faces = request.results, !faces.isEmpty else { return .gated }
        // The portrait's subject is its largest face.
        let face = faces.max {
            $0.boundingBox.width * $0.boundingBox.height
                < $1.boundingBox.width * $1.boundingBox.height
        }!
        // Vision's normalized space is bottom-left origin;
        // the app's fractions are top-left. Convert here,
        // once, in the open: a box point (x, y) in Vision
        // space is (x, 1 − y) in the app's, and a landmark
        // point is placed through its face box the same way.
        let box = face.boundingBox
        let faceBox = CGRect(
            x: box.minX, y: 1 - box.maxY,
            width: box.width, height: box.height)
        func imagePoints(_ region: VNFaceLandmarkRegion2D?) -> [CGPoint] {
            guard let region else { return [] }
            return region.normalizedPoints.map { point in
                let imageX = box.minX + Double(point.x) * box.width
                let imageY = box.minY + Double(point.y) * box.height
                return CGPoint(x: imageX, y: 1 - imageY)
            }
        }
        return assess(
            faceBox: faceBox,
            outerLips: imagePoints(face.landmarks?.outerLips),
            leftEye: imagePoints(face.landmarks?.leftEye),
            rightEye: imagePoints(face.landmarks?.rightEye),
            yaw: face.yaw?.doubleValue,
            roll: face.roll?.doubleValue)
    }

    /// The gate and the measuring, as a pure function of
    /// plain numbers — every input a fraction of the
    /// image, top-left origin. A landmark set is PLACED
    /// only when all of it agrees on a confident, roughly
    /// frontal face:
    ///   - the face fills a real share of the portrait;
    ///   - the head is not turned or tilted far (when the
    ///     request reports pose at all);
    ///   - the lips carry enough points to mean anything;
    ///   - the mouth's width is sane against the face's;
    ///   - the mouth sits inside the face box, in its
    ///     lower half — and below the eye line when eyes
    ///     were measured. A set that fails the layout is
    ///     not a face this app will draw a mouth on,
    ///     whatever the detector thought it saw.
    /// Eyes are measured when both carry enough points;
    /// a placed mouth with unmeasured eyes simply never
    /// blinks.
    static func assess(
        faceBox: CGRect,
        outerLips: [CGPoint],
        leftEye: [CGPoint],
        rightEye: [CGPoint],
        yaw: Double?,
        roll: Double?
    ) -> FaceGeometry {
        guard faceBox.width >= 0.18, faceBox.height >= 0.18 else { return .gated }
        if let yaw, abs(yaw) > 0.45 { return .gated }
        if let roll, abs(roll) > 0.5 { return .gated }
        guard outerLips.count >= 12 else { return .gated }

        let mouthCenter = centroid(of: outerLips)
        let mouthWidth = outerLips.map(\.x).max()! - outerLips.map(\.x).min()!
        guard mouthWidth >= 0.08, mouthWidth <= 0.50 else { return .gated }
        let widthShare = mouthWidth / faceBox.width
        guard widthShare >= 0.15, widthShare <= 0.65 else { return .gated }
        let slack = 0.10 * max(faceBox.width, faceBox.height)
        guard mouthCenter.x >= faceBox.minX - slack,
              mouthCenter.x <= faceBox.maxX + slack,
              mouthCenter.y >= faceBox.minY - slack,
              mouthCenter.y <= faceBox.maxY + slack
        else { return .gated }
        guard mouthCenter.y > faceBox.midY else { return .gated }

        var geometry = FaceGeometry(
            mouthPlaced: true,
            mouthCenterX: mouthCenter.x, mouthCenterY: mouthCenter.y,
            mouthWidth: mouthWidth,
            leftEyeCenterX: nil, leftEyeCenterY: nil,
            rightEyeCenterX: nil, rightEyeCenterY: nil,
            eyeWidth: nil)
        if leftEye.count >= 6, rightEye.count >= 6 {
            let left = centroid(of: leftEye)
            let right = centroid(of: rightEye)
            let leftWidth = leftEye.map(\.x).max()! - leftEye.map(\.x).min()!
            let rightWidth = rightEye.map(\.x).max()! - rightEye.map(\.x).min()!
            let eyeLine = (left.y + right.y) / 2
            // The layout check: below the eye line, or the
            // landmarks are not the face they claim to be.
            guard mouthCenter.y > eyeLine + 0.02 else { return .gated }
            geometry.leftEyeCenterX = left.x
            geometry.leftEyeCenterY = left.y
            geometry.rightEyeCenterX = right.x
            geometry.rightEyeCenterY = right.y
            geometry.eyeWidth = (Double(leftWidth) + Double(rightWidth)) / 2
        }
        return geometry
    }

    private static func centroid(of points: [CGPoint]) -> CGPoint {
        let n = Double(points.count)
        return CGPoint(
            x: points.reduce(0) { $0 + Double($1.x) } / n,
            y: points.reduce(0) { $0 + Double($1.y) } / n)
    }
}

// MARK: - The cache

/// The derived verdicts, kept — the established store
/// pattern (CustomPersonaStore's shape): a lock-guarded
/// store with a published mirror, persisted as Codable
/// JSON under one defaults key, on this iPhone only.
/// A verdict — placed OR gated — is final for its
/// portrait: the pass runs once per image name, ever,
/// unless a future build changes the art behind a name
/// (the suite pins the key's version suffix for that day).
final class FaceGeometryStore: ObservableObject {
    static let shared = FaceGeometryStore()

    static let defaultsKey = "gus.faceGeometry.v1"

    @Published private(set) var geometries: [String: FaceGeometry] = [:]

    private let lock = NSLock()
    private var inFlight: Set<String> = []

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode([String: FaceGeometry].self, from: data) {
            geometries = decoded
        }
    }

    /// The cached verdict for a portrait, if the pass
    /// has run for it.
    func geometry(for imageName: String) -> FaceGeometry? {
        geometries[imageName]
    }

    /// Make sure the pass runs for this face's portrait:
    /// once, off the main thread, and never twice for the
    /// same image. Called when the call screen shows the
    /// face — the one surface that draws from geometry.
    /// A portrait the bundle cannot produce is not cached
    /// as gated (the art may simply not be decoded yet);
    /// a pass that RAN and found no placeable face is.
    func ensureDerived(for face: PersonaFace) {
        let name = face.imageName
        lock.lock()
        let needed = geometries[name] == nil && !inFlight.contains(name)
        if needed { inFlight.insert(name) }
        lock.unlock()
        guard needed else { return }
        Task.detached { [weak self] in
            guard let self else { return }
            guard let image = UIImage(named: name)?.cgImage else {
                self.lock.lock()
                self.inFlight.remove(name)
                self.lock.unlock()
                return
            }
            guard let verdict = FaceLandmarkDeriver.derive(from: image) else {
                self.lock.lock()
                self.inFlight.remove(name)
                self.lock.unlock()
                return
            }
            self.lock.lock()
            self.inFlight.remove(name)
            self.lock.unlock()
            // Publish and persist in the same main-thread
            // beat, so the cache on disk never trails the
            // cache on screen.
            let store = {
                self.geometries[name] = verdict
                self.persist()
            }
            if Thread.isMainThread {
                store()
            } else {
                DispatchQueue.main.async(execute: store)
            }
        }
    }

    private func persist() {
        lock.lock()
        let snapshot = geometries
        lock.unlock()
        if snapshot.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
        } else if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }
}

// MARK: - The blink

/// Procedural blink timing (v0.70.0 garnish — the panel's
/// "near-zero cost, disproportionate alive payoff"): a
/// pure function of time since the face appeared, so the
/// call screen reads a lid position off its existing tick
/// exactly the way it reads a viseme. The cadence is
/// IRREGULAR on purpose — a table of human-ish gaps
/// (2.7–6.1 s) walked in a loop, never a metronome — and
/// each blink is one smooth down-and-up over 0.3 s, long
/// enough for the face's 12 fps tick to draw its middle.
/// Restraint is the brief (Glenn finds the current
/// animation cheesy): the lid is a soft shadow over the
/// measured eye, nothing more, and Reduce Motion turns
/// the whole garnish off at the view.
enum BlinkSync {
    /// One blink's full travel, down and back up.
    static let blinkDuration = 0.3
    /// The gaps between blinks, in seconds, walked in
    /// order and looped — deliberately uneven.
    static let gaps: [Double] = [2.9, 4.3, 3.4, 5.6, 2.7, 4.9, 3.8, 6.1, 3.1, 4.4]

    /// The loop's full length: every gap plus its blink.
    static var cycleLength: Double {
        gaps.reduce(0, +) + Double(gaps.count) * blinkDuration
    }

    /// Lid closure at `time` seconds since the face
    /// appeared: 0 open, 1 fully closed, a sine half-wave
    /// across each blink and 0 everywhere else.
    static func lidClosure(at time: Double) -> Double {
        guard time > 0 else { return 0 }
        var t = time.truncatingRemainder(dividingBy: cycleLength)
        for gap in gaps {
            if t < gap { return 0 }
            t -= gap
            if t < blinkDuration {
                return sin(Double.pi * t / blinkDuration)
            }
            t -= blinkDuration
        }
        return 0
    }
}
