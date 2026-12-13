import AppKit
import AVFoundation
import CoreImage
import SwiftUI

// The Mac camera (v0.90.7) — Watching comes to the DMG
// builds. Through v0.90.6 the Mac claimed no camera
// pipeline and left the eyes to the iPhone; but iMacs
// and MacBooks have cameras, and external ones plug in,
// so the Mac gets the same pipeline the phone runs,
// in its single-camera shape: an AVCaptureSession on
// the chosen camera, a preview layer for the self-view
// PiP, and a video data output whose delegate keeps
// only the LATEST frame — converted at most twice a
// second, downscaled on conversion (long edge ≤768 px)
// — so the sampler in DesktopModel encodes a small JPEG
// whenever it fires, exactly the iPhone's WatchCapture
// contract (apps/ios/Shared/WatchCapture.swift). The
// capture itself never encodes, never uploads, never
// writes a file; frames live in this controller's
// memory and are dropped whole when it stops. The core
// knows this camera as "front" — the slot a face camera
// has always had in the watch routes — whichever
// physical camera the operator picks.
//
// The camera runs only inside a call the operator
// started and only after the operator turns it on:
// DesktopModel stops it with the call, every time.

/// One camera this Mac can see — the built-in, a
/// plugged-in external, a Continuity Camera iPhone.
struct MacCameraDevice: Identifiable {
    let id: String
    let name: String
}

final class MacCameraController: NSObject, ObservableObject {
    /// Whether the camera is running (or starting).
    @Published private(set) var isOn = false
    /// Why the camera is not running, in plain words —
    /// permission denied, no camera found, a start that
    /// failed. Nil when there is nothing to explain.
    /// The call screen shows it beside the toggle, with
    /// the way to the Camera privacy pane when the wall
    /// is permission.
    @Published private(set) var problem: String?
    /// The cameras discovery found, refreshed whenever
    /// the call screen asks (a camera plugged in
    /// mid-call appears without a relaunch).
    @Published private(set) var devices: [MacCameraDevice] = []
    /// The operator's pick, by device id; nil is the
    /// system default camera. Persisted — the pick
    /// outlives the call and the launch.
    @Published private(set) var selectedDeviceID: String?

    /// The camera actually started or stopped — the
    /// model tells the core (watch on/off) and runs the
    /// frame sampler from here, so the eyes the core
    /// holds can never claim a camera that isn't
    /// running, or miss one that is.
    var onStateChange: ((Bool) -> Void)?

    /// The preview surface the call stage embeds. The
    /// controller owns the layer; the view only frames
    /// it. Rebuilt with every start, nil while off — a
    /// stopped camera shows no last frame frozen.
    private(set) var previewLayer: AVCaptureVideoPreviewLayer?

    private let sessionQueue = DispatchQueue(label: "gus.mac.camera")
    private var session: AVCaptureSession?
    private var output: AVCaptureVideoDataOutput?

    // The latest frame, converted on the session queue
    // and read from the main actor — the lock is the
    // whole synchronization story (the iPhone's shape).
    private let frameLock = NSLock()
    private var latest: CGImage?
    private var lastConvertedAt: Date?
    private let ciContext = CIContext()

    private static let deviceDefaultsKey = "gus.camera.deviceID"

    override init() {
        selectedDeviceID = UserDefaults.standard
            .string(forKey: Self.deviceDefaultsKey)
        super.init()
        refreshDevices()
    }

    // MARK: - Discovery

    /// Every video camera this Mac offers: built-in
    /// (iMac, MacBook), external (USB, display cameras),
    /// and Continuity Camera. Bog-standard discovery;
    /// the picker only appears when there is a choice.
    func refreshDevices() {
        let found = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera,
                          .external,
                          .continuityCamera],
            mediaType: .video,
            position: .unspecified).devices
        devices = found.map {
            MacCameraDevice(id: $0.uniqueID, name: $0.localizedName)
        }
        // A pick that left the building falls back to
        // the system default rather than stranding the
        // toggle on a camera that isn't there.
        if let selectedDeviceID,
           !devices.contains(where: { $0.id == selectedDeviceID }) {
            self.selectedDeviceID = nil
        }
    }

    func selectDevice(_ id: String?) {
        selectedDeviceID = id
        if let id {
            UserDefaults.standard.set(id, forKey: Self.deviceDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.deviceDefaultsKey)
        }
        // A new camera mid-watch is a new scene: rebuild
        // around it at once, the way Flip does on the
        // phone.
        if isOn { startSession() }
    }

    // MARK: - On / off

    /// Turn the camera on, meeting the permission wall
    /// in plain words: the system's own prompt the
    /// first time, and after a denial a sentence that
    /// names the exact Settings pane — never a silent
    /// black tile.
    func turnOn() {
        guard !isOn else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if granted {
                        self.startSession()
                    } else {
                        self.problem = Self.deniedWords
                    }
                }
            }
        default:
            problem = Self.deniedWords
        }
    }

    private static let deniedWords =
        "Camera access is off for GUS — grant it in System Settings → Privacy & Security → Camera, then turn the camera on again. The call carries on without it."

    /// Stop everything and drop the held frame. The
    /// preview layer goes too.
    func turnOff() {
        let wasOn = isOn
        isOn = false
        previewLayer = nil
        sessionQueue.async { [weak self] in self?.teardown() }
        if wasOn { onStateChange?(false) }
    }

    /// The newest frame, if one has been converted yet.
    /// Already downscaled (see the delegate).
    func latestFrame() -> CGImage? {
        frameLock.lock()
        defer { frameLock.unlock() }
        return latest
    }

    /// Eye reflection (v0.90.5 on the phone, parity
    /// here): the newest frame for the pupil
    /// reflections on the call stage. Reuses the
    /// latest-frame store — no new session, no new
    /// preview layer, presentation only.
    func eyeReflectionImage() -> NSImage? {
        guard let frame = latestFrame() else { return nil }
        return NSImage(cgImage: frame, size: .zero)
    }

    /// The latest frame as the watch routes carry it:
    /// a small JPEG (long edge ≤768, enforced at
    /// conversion; q0.4) and its perceptual hash — the
    /// iPhone's WatchFrameEncoder contract, byte for
    /// byte in shape, so the core compares hashes
    /// across devices without knowing which sent them.
    func encodeLatestFrame() -> (data: Data, hash: String)? {
        guard let frame = latestFrame() else { return nil }
        let rep = NSBitmapImageRep(cgImage: frame)
        guard let data = rep.representation(
            using: .jpeg,
            properties: [.compressionFactor: 0.4])
        else { return nil }
        return (data, Self.averageHash(of: frame))
    }

    /// The aHash: draw the frame into an 8×8 grayscale
    /// context, average the 64 cells, and set each
    /// cell's bit when it beats the average. Copied
    /// from the iPhone's encoder — the hex string is
    /// the whole contract.
    private static func averageHash(of image: CGImage) -> String {
        let side = 8
        var pixels = [UInt8](repeating: 0, count: side * side)
        let drawn = pixels.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let context = CGContext(
                    data: base, width: side, height: side,
                    bitsPerComponent: 8, bytesPerRow: side,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue)
            else { return false }
            context.interpolationQuality = .low
            context.draw(
                image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return "" }
        let average = Double(pixels.reduce(0) { $0 + Int($1) })
            / Double(side * side)
        var bits: UInt64 = 0
        for i in 0..<(side * side) where Double(pixels[i]) > average {
            bits |= UInt64(1) << UInt64(i)
        }
        return String(format: "%016llx", bits)
    }

    // MARK: - Building (session queue only)

    private func startSession() {
        problem = nil
        isOn = true
        refreshDevices()
        let wantedID = selectedDeviceID
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.teardown()
            let device: AVCaptureDevice?
            if let wantedID {
                device = AVCaptureDevice(uniqueID: wantedID)
                    ?? AVCaptureDevice.default(for: .video)
            } else {
                device = AVCaptureDevice.default(for: .video)
            }
            guard let device else {
                self.fail("This Mac has no camera GUS can use — plug one in or pick another in the camera menu, and the call carries on without it meanwhile.")
                return
            }
            let newSession = AVCaptureSession()
            // Frames are downscaled to 768 px before they
            // travel; capturing beyond 720p buys nothing
            // but heat. A camera that can't do 720p keeps
            // its own default rather than failing.
            if newSession.canSetSessionPreset(.hd1280x720) {
                newSession.sessionPreset = .hd1280x720
            }
            newSession.beginConfiguration()
            guard let input = try? AVCaptureDeviceInput(device: device),
                  newSession.canAddInput(input)
            else {
                newSession.commitConfiguration()
                self.fail("The camera couldn't start — another app may be holding it. The call carries on without it.")
                return
            }
            newSession.addInput(input)
            let newOutput = AVCaptureVideoDataOutput()
            newOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            newOutput.alwaysDiscardsLateVideoFrames = true
            newOutput.setSampleBufferDelegate(self, queue: self.sessionQueue)
            guard newSession.canAddOutput(newOutput) else {
                newSession.commitConfiguration()
                self.fail("The camera couldn't start. The call carries on without it.")
                return
            }
            newSession.addOutput(newOutput)
            let layer = AVCaptureVideoPreviewLayer(session: newSession)
            layer.videoGravity = .resizeAspectFill
            // The self-view mirrors, the way every Mac
            // camera app shows you yourself. The frames
            // the brain receives do not — the data
            // output's connection is left alone, so what
            // GUS sees is the room as it is.
            if let connection = layer.connection,
               connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = true
            }
            newSession.commitConfiguration()
            self.session = newSession
            self.output = newOutput
            newSession.startRunning()
            guard newSession.isRunning else {
                self.teardown()
                self.fail("The camera couldn't start. The call carries on without it.")
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                // Turned off while the session was still
                // building: the build landed after the
                // stop, so stop it now — a running camera
                // under an off toggle is not a state the
                // operator should ever be left in.
                guard self.isOn else {
                    self.sessionQueue.async { [weak self] in
                        self?.teardown()
                    }
                    return
                }
                self.previewLayer = layer
                self.objectWillChange.send()
                self.onStateChange?(true)
            }
        }
    }

    /// A start that failed says so in words and leaves
    /// the toggle honestly off.
    private func fail(_ words: String) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isOn = false
            self.previewLayer = nil
            self.problem = words
        }
    }

    private func teardown() {
        if let session, session.isRunning { session.stopRunning() }
        session = nil
        output = nil
        frameLock.lock()
        latest = nil
        lastConvertedAt = nil
        frameLock.unlock()
    }
}

// MARK: - Frame conversion

extension MacCameraController: AVCaptureVideoDataOutputSampleBufferDelegate {
    /// Keep the latest frame — converted at most twice
    /// a second, downscaled as it converts, so what's
    /// stored (and later encoded) is already small. The
    /// delegate runs on the session queue; nothing here
    /// encodes, uploads, or touches the UI. The
    /// iPhone's delegate, one camera instead of two.
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        let now = Date()
        if let last = lastConvertedAt,
           now.timeIntervalSince(last) < 0.4 { return }
        lastConvertedAt = now
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer)
        else { return }
        let image = CIImage(cvPixelBuffer: pixelBuffer)
        let extent = image.extent
        guard extent.width > 0, extent.height > 0 else { return }
        var scaled = image
        let longest = max(extent.width, extent.height)
        if longest > 768 {
            let factor = 768 / longest
            scaled = image.transformed(
                by: CGAffineTransform(scaleX: factor, y: factor))
        }
        guard let cg = ciContext.createCGImage(scaled, from: scaled.extent)
        else { return }
        frameLock.lock()
        latest = cg
        frameLock.unlock()
    }
}

// MARK: - Preview surface

/// The preview layer's host: a layer-backed view that
/// keeps the layer filling it. The controller owns the
/// layer; this view only frames it.
final class MacCameraPreviewNSView: NSView {
    var previewLayer: AVCaptureVideoPreviewLayer? {
        didSet {
            oldValue?.removeFromSuperlayer()
            if let previewLayer {
                wantsLayer = true
                layer?.addSublayer(previewLayer)
                previewLayer.frame = bounds
            }
        }
    }

    override func layout() {
        super.layout()
        previewLayer?.frame = bounds
    }
}

struct MacCameraPreviewView: NSViewRepresentable {
    @ObservedObject var camera: MacCameraController

    func makeNSView(context: Context) -> MacCameraPreviewNSView {
        let view = MacCameraPreviewNSView()
        view.previewLayer = camera.previewLayer
        return view
    }

    func updateNSView(_ view: MacCameraPreviewNSView, context: Context) {
        if view.previewLayer !== camera.previewLayer {
            view.previewLayer = camera.previewLayer
        }
    }
}
