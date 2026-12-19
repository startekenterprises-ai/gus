import AppKit
import ImageIO
import SwiftUI

/// The Mac stepped avatar creator (v0.94.7, Glenn's
/// screenshot of the old sheet: dense, overlapping,
/// truncated, and no photo path at all). Avaturn's
/// shape, GUS's rules: start with three photos —
/// taken here or uploaded, operator's choice — then
/// step through Body, Head, Outfit, Glasses, Shoes,
/// and Action, and Create makes the full-body .vrm
/// on this Mac. Photos never leave the Mac; the
/// likeness is photo-textured onto the body, not a
/// cloud scan, and the sheet says so in plain words.
///
/// No live 3D preview here, honestly: this Mac's
/// WebKit cannot run the WebGL stage (the closed
/// v0.79.x verdict), so the preview card shows the
/// front photo (or a silhouette) and a written
/// summary instead of embedding a stage that would
/// only fail. The full body shows on the iPhone,
/// and in calls on a newer Mac.
///
/// Views are split per step (the v0.93.6 lesson:
/// one giant body expression times the type checker
/// out at archive time, which is the first real
/// Swift compile this code gets).

enum MacAvatarCreatorTab: String, CaseIterable,
    Identifiable {
    case photos = "Photos"
    case body = "Body"
    case head = "Head"
    case outfit = "Outfit"
    case glasses = "Glasses"
    case shoes = "Shoes"
    case action = "Action"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .photos: return "camera"
        case .body: return "figure.stand"
        case .head: return "person.crop.circle"
        case .outfit: return "tshirt"
        case .glasses: return "eyeglasses"
        case .shoes: return "shoeprints.fill"
        case .action: return "hand.wave"
        }
    }
}

/// One of the three photo slots, front first — the
/// same front/left/right the iPhone guided selfies
/// take, textured onto the head the same way.
enum MacAvatarPhotoSlot: String, CaseIterable,
    Identifiable {
    case front
    case left
    case right

    var id: String { rawValue }

    var title: String {
        switch self {
        case .front: return "Front"
        case .left: return "Left side"
        case .right: return "Right side"
        }
    }

    var guidance: String {
        switch self {
        case .front: return "Look straight at the camera"
        case .left: return "Turn your head left"
        case .right: return "Turn your head right"
        }
    }
}

extension AvatarAction {
    /// Plain names for the Action step; the stored
    /// raw values stay the plain words.
    var macLabel: String {
        switch self {
        case .idle: return "Idle"
        case .wave: return "Wave"
        case .bow: return "Bow"
        case .nod: return "Nod"
        case .spin: return "Spin"
        case .turnAround: return "Turn"
        case .jump: return "Jump"
        case .dance: return "Dance"
        }
    }

    var macBlurb: String {
        switch self {
        case .idle: return "Stands calmly, breathing."
        case .wave: return "Raises a hand and waves hello."
        case .bow: return "Bows from the waist."
        case .nod: return "Nods, friendly and brief."
        case .spin: return "Turns all the way around once, ending facing you."
        case .turnAround: return "Turns 180 degrees; say face me to come back."
        case .jump: return "A happy little jump."
        case .dance: return "A short happy dance."
        }
    }
}

struct MacAvatarCreatorView: View {
    @ObservedObject var model: DesktopModel
    /// Called after the avatar is saved, so the sheet
    /// can close; the notice words are the model's.
    let onCreated: () -> Void

    @State private var options =
        AvatarCreatorPalette.presets[0]
    @State private var tab: MacAvatarCreatorTab = .photos
    @State private var showAdvanced = false // v0.94.13 kid-friendly, default off
    @State private var source: PhotoSource = .take
    @State private var captureSlot: MacAvatarPhotoSlot =
        .front
    @State private var thumbnails:
        [MacAvatarPhotoSlot: NSImage] = [:]
    @State private var photoNote: String?
    @State private var generating = false
    /// This sheet's own camera — the call camera's
    /// controller class, a separate instance, so the
    /// sheet never touches a call's camera. It runs
    /// only after the operator taps Turn camera on
    /// (or Retake), and stops when the sheet leaves
    /// the Photos step or closes.
    @StateObject private var camera = MacCameraController()

    private enum PhotoSource: String, CaseIterable,
        Identifiable {
        case take
        case upload
        var id: String { rawValue }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            MacAvatarPreviewCard(
                options: options,
                frontPhoto: thumbnails[.front])
            tabBar
            Toggle("Advanced", isOn: $showAdvanced)
            tabContent
                .frame(maxWidth: .infinity,
                       alignment: .leading)
            createRow
        }
        .onChange(of: tab) { _, newTab in
            if newTab != .photos { camera.turnOff() }
        }
        .onChange(of: source) { _, newSource in
            if newSource == .upload { camera.turnOff() }
        }
        .onDisappear { camera.turnOff() }
    }

    // MARK: Tab bar

    private var tabBar: some View {
        HStack(spacing: 4) {
            ForEach(MacAvatarCreatorTab.allCases) { step in
                Button {
                    tab = step
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: step.icon)
                            .font(.system(size: 16))
                        Text(step.rawValue)
                            .font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(tab == step
                                  ? Color.accentColor
                                      .opacity(0.18)
                                  : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Step: \(step.rawValue)")
            }
        }
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .photos:
            photosTab
        case .body:
            MacAvatarBodyTab(options: $options, showAdvanced: showAdvanced)
        case .head:
            MacAvatarHeadTab(options: $options, showAdvanced: showAdvanced)
        case .outfit:
            MacAvatarOutfitTab(options: $options, showAdvanced: showAdvanced)
        case .glasses:
            MacAvatarGlassesTab(options: $options)
        case .shoes:
            MacAvatarShoesTab(options: $options, showAdvanced: showAdvanced)
        case .action:
            MacAvatarActionTab(options: $options)
        }
    }

    // MARK: Create

    private var createRow: some View {
        HStack(spacing: 10) {
            Button(generating
                   ? "Making your avatar…"
                   : "Create this avatar") {
                create()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(generating)
            .help("Generate the full-body avatar on this Mac and save it as Gus's 3D model for calls.")
            if generating {
                ProgressView()
                    .controlSize(.small)
            }
            Text("Made on this Mac from fully original StarTek meshes — no cloud, no license strings, yours to use commercially.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false,
                           vertical: true)
        }
    }

    private func create() {
        generating = true
        camera.turnOff()
        let snapshot = options
        // Generation off the main actor (the iPhone
        // creator's shape); the save and its notice
        // words stay the model's.
        Task { @MainActor in
            let data = await Task.detached {
                AvatarCreator.makeVRM(snapshot)
            }.value
            model.saveCreatedAvatar(data: data)
            generating = false
            onCreated()
        }
    }

    // MARK: Photos step

    private var photosTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Start with three photos")
                .font(.headline)
            Text("Take photos with this Mac's camera, or upload photos you already have — your choice, neither is forced. The front photo carries the likeness; the sides help when the head turns. Your photos stay on this Mac: the avatar is made here, photo-textured onto a full body. It is not a cloud scan, and nothing is uploaded.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false,
                           vertical: true)
            Picker("Photo source", selection: $source) {
                Text("Take photos").tag(PhotoSource.take)
                Text("Upload photos").tag(PhotoSource.upload)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            if source == .take {
                cameraBlock
            } else {
                Text("Pick a photo for each slot, front first. Big photos are shrunk on this Mac before use; the originals are not kept.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false,
                               vertical: true)
            }
            HStack(alignment: .top, spacing: 12) {
                ForEach(MacAvatarPhotoSlot.allCases) { slot in
                    MacAvatarPhotoSlotView(
                        slot: slot,
                        image: thumbnails[slot],
                        primaryTitle: primaryTitle(for: slot),
                        onPrimary: { primaryAction(slot) },
                        onRemove: { removePhoto(slot) })
                }
            }
            if let photoNote {
                Text(photoNote)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false,
                               vertical: true)
            }
            HStack {
                Button("Skip photos (preset only)") {
                    skipPhotos()
                }
                .help("No photos — build the avatar from a preset and the steps after this one.")
                Spacer()
                Button("Next: Body") { tab = .body }
                    .help("Keep these photos and move to the Body step.")
            }
        }
    }

    private var cameraBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.secondary.opacity(0.12))
                if camera.isOn {
                    MacCameraPreviewView(camera: camera)
                        .clipShape(
                            RoundedRectangle(cornerRadius: 10))
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "camera")
                            .font(.system(size: 28))
                            .foregroundColor(.secondary)
                        Text("The camera is off. It turns on only when you tap the button below, and the photos stay on this Mac.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false,
                                       vertical: true)
                            .padding(.horizontal, 24)
                    }
                }
            }
            .frame(height: 220)
            Text(captureSlot.guidance)
                .font(.headline)
            if let problem = camera.problem {
                Text(problem)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false,
                               vertical: true)
            }
            HStack(spacing: 8) {
                if camera.isOn {
                    Button("Take \(captureSlot.title.lowercased()) photo") {
                        capturePhoto()
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Capture the \(captureSlot.title.lowercased()) photo from the camera preview.")
                    Button("Turn camera off") {
                        camera.turnOff()
                    }
                } else {
                    Button("Turn camera on") {
                        camera.turnOn()
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Start this Mac's camera for the three avatar photos.")
                }
            }
        }
    }

    private func primaryTitle(
        for slot: MacAvatarPhotoSlot
    ) -> String {
        if source == .upload {
            return thumbnails[slot] == nil
                ? "Choose…" : "Replace…"
        }
        return thumbnails[slot] == nil
            ? "Take this one" : "Retake"
    }

    private func primaryAction(_ slot: MacAvatarPhotoSlot) {
        if source == .upload {
            choosePhoto(slot)
        } else {
            // Retake is the operator's tap, so the
            // camera may start from it.
            captureSlot = slot
            if !camera.isOn { camera.turnOn() }
        }
    }

    private func capturePhoto() {
        guard let frame = camera.latestFrame() else {
            photoNote = "The camera hasn't sent a picture yet — give it a second and tap again."
            return
        }
        accept(frame, slot: captureSlot)
        // Move on to the next slot still empty.
        if let next = MacAvatarPhotoSlot.allCases
            .first(where: { thumbnails[$0] == nil }) {
            captureSlot = next
        }
    }

    private func choosePhoto(_ slot: MacAvatarPhotoSlot) {
        let panel = NSOpenPanel()
        panel.title = "Choose your \(slot.title.lowercased()) photo"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK,
              let url = panel.url else { return }
        let attributes = try? FileManager.default
            .attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?
            .intValue ?? 0
        guard size <= MacAvatarPhotoCodec.maxRawBytes else {
            photoNote = "That photo is over 25 MB — pick a smaller copy. Nothing was changed."
            return
        }
        guard let raw = try? Data(contentsOf: url),
              let image = MacAvatarPhotoCodec
                  .boundedCGImage(from: raw) else {
            photoNote = "That photo couldn't be read as an image — try a PNG or JPEG. Nothing was changed."
            return
        }
        accept(image, slot: slot)
    }

    /// Both doors land here: a bounded square PNG
    /// into the options (the writer sniffs the mime
    /// type), the thumbnail back into the slot.
    private func accept(_ image: CGImage,
                        slot: MacAvatarPhotoSlot) {
        guard let png = MacAvatarPhotoCodec
            .squarePNG(from: image) else {
            photoNote = "That photo couldn't be prepared — try another. Nothing was changed."
            return
        }
        setPhotoData(png, slot: slot)
        thumbnails[slot] = NSImage(data: png)
        photoNote = nil
    }

    private func removePhoto(_ slot: MacAvatarPhotoSlot) {
        setPhotoData(nil, slot: slot)
        thumbnails[slot] = nil
    }

    private func setPhotoData(_ data: Data?,
                              slot: MacAvatarPhotoSlot) {
        switch slot {
        case .front: options.facePhotoJPEG = data
        case .left: options.leftPhotoJPEG = data
        case .right: options.rightPhotoJPEG = data
        }
    }

    private func skipPhotos() {
        for slot in MacAvatarPhotoSlot.allCases {
            removePhoto(slot)
        }
        camera.turnOff()
        photoNote = nil
        tab = .body
    }
}

/// One photo slot: the thumbnail (or an empty
/// frame), its name, and its two plain actions.
struct MacAvatarPhotoSlotView: View {
    let slot: MacAvatarPhotoSlot
    let image: NSImage?
    let primaryTitle: String
    let onPrimary: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.secondary.opacity(0.12))
                if let image {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "person.crop.square")
                        .font(.system(size: 30))
                        .foregroundColor(.secondary)
                }
            }
            .frame(height: 110)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            Text(slot.title)
                .font(.callout)
                .fontWeight(.medium)
            HStack(spacing: 6) {
                Button(primaryTitle) { onPrimary() }
                if image != nil {
                    Button("Remove") { onRemove() }
                }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
    }
}

/// The always-visible preview card: the front photo
/// or a silhouette, a written summary of the
/// choices so far, and the honest no-live-3D note.
struct MacAvatarPreviewCard: View {
    let options: AvatarCreatorOptions
    let frontPhoto: NSImage?

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.secondary.opacity(0.12))
                if let frontPhoto {
                    Image(nsImage: frontPhoto)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "figure.stand")
                        .font(.system(size: 44))
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: 96, height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(frontPhoto == nil
                     ? options.presetName
                     : "\(options.presetName) · your photos")
                    .font(.headline)
                Text("\(options.outfit.rawValue) · \(outfitColorName) · \(shoeColorName) shoes")
                    .font(.callout)
                    .fixedSize(horizontal: false,
                               vertical: true)
                Text("\(options.glasses ? "Glasses on" : "No glasses") · Action: \(options.action.macLabel)")
                    .font(.callout)
                    .fixedSize(horizontal: false,
                               vertical: true)
                Text("No live 3D preview on this Mac — its graphics can't run the stage. You'll see the full-body avatar on your iPhone, and in calls on a newer Mac.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false,
                               vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(Color.secondary.opacity(0.07)))
    }

    private var outfitColorName: String {
        name(in: AvatarCreatorPalette.outfitColors,
             at: options.outfitColorIndex)
    }

    private var shoeColorName: String {
        name(in: AvatarCreatorPalette.shoeColors,
             at: options.shoeColorIndex)
    }

    private func name(in swatches: [AvatarSwatch],
                      at index: Int) -> String {
        swatches[min(max(index, 0),
                     swatches.count - 1)].name
    }
}

// MARK: - Steps after Photos

struct MacAvatarBodyTab: View {
    @Binding var options: AvatarCreatorOptions
    var showAdvanced: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Body")
                .font(.headline)
            Text("Start from a preset, then shape it. Picking a preset keeps your photos and your chosen action.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false,
                           vertical: true)
            HStack(spacing: 8) {
                ForEach(AvatarCreatorPalette.presets,
                        id: \.presetName) { preset in
                    Button(preset.presetName) {
                        apply(preset)
                    }
                    .buttonStyle(.bordered)
                    .tint(options.presetName
                          == preset.presetName
                          ? .accentColor : .secondary)
                }
            }
            HStack(spacing: 8) {
                ForEach([("Slim", 0.85), ("Regular", 1.0), ("Broad", 1.2)], id: \.0) { name, value in
                    Button(name) { options.build = value }.buttonStyle(.bordered)
                }
            }
            if showAdvanced {
            HStack(spacing: 8) {
                Text("Slim").font(.caption)
                Slider(value: $options.build,
                       in: 0.8...1.25)
                Text("Broad").font(.caption)
            }
            HStack(spacing: 8) {
                Text("Shorter").font(.caption)
                Slider(value: $options.height,
                       in: 0.92...1.08)
                Text("Taller").font(.caption)
            }
            Picker("Skin tone", selection: $options.skinIndex) {
                ForEach(Array(AvatarCreatorPalette.skins
                    .enumerated()), id: \.offset) {
                    index, swatch in
                    Text(swatch.name).tag(index)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
            }
        }
    }

    private func apply(_ preset: AvatarCreatorOptions) {
        var next = preset
        next.facePhotoJPEG = options.facePhotoJPEG
        next.leftPhotoJPEG = options.leftPhotoJPEG
        next.rightPhotoJPEG = options.rightPhotoJPEG
        next.action = options.action
        options = next
    }
}

struct MacAvatarHeadTab: View {
    @Binding var options: AvatarCreatorOptions
    var showAdvanced: Bool = false
    @State private var describeText = ""
    @State private var describeNote: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Head")
                .font(.headline)
            Picker("Hair", selection: $options.hairStyle) {
                ForEach(AvatarHairStyle.allCases) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
            Toggle("Glasses", isOn: $options.glasses)
            if showAdvanced { Picker("Hair color",
                   selection: $options.hairColorIndex) {
                ForEach(Array(AvatarCreatorPalette
                    .hairColors.enumerated()),
                    id: \.offset) { index, swatch in
                    Text(swatch.name).tag(index)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
            Picker("Facial hair",
                   selection: $options.facialHair) {
                ForEach(AvatarFacialHair.allCases) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
            Divider()
            Text("Or describe the look in words — bald, glasses, beard, navy suit, white sneakers. The words are read on this Mac and can set more than the head.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false,
                           vertical: true)
            HStack(spacing: 8) {
                TextField(
                    "Describe: bald man, glasses, navy suit, white sneakers",
                    text: $describeText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { applyDescription() }
                Button("Use words") { applyDescription() }
                    .disabled(describeText
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines)
                        .isEmpty)
            }
            if let describeNote {
                Text(describeNote)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false,
                               vertical: true)
            }
            }
        }
    }

    private func applyDescription() {
        var next = options
        let applied = AvatarDescribeParser.apply(
            describeText, to: &next)
        next.presetName = "Custom"
        options = next
        describeNote = applied.isEmpty
            ? "No words I know in that yet — try bald, glasses, beard, navy suit, white sneakers."
            : "Set from your words: "
                + applied.joined(separator: ", ") + "."
    }
}

struct MacAvatarOutfitTab: View {
    @Binding var options: AvatarCreatorOptions
    var showAdvanced: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Outfit")
                .font(.headline)
            Picker("Outfit", selection: $options.outfit) {
                ForEach(AvatarOutfit.allCases) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
            Picker("Outfit color",
                   selection: $options.outfitColorIndex) {
                ForEach(Array((showAdvanced ? AvatarCreatorPalette.outfitColors : Array(AvatarCreatorPalette.outfitColors.prefix(4))).enumerated()),
                    id: \.offset) { index, swatch in
                    Text(swatch.name).tag(index)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
        }
    }
}

struct MacAvatarGlassesTab: View {
    @Binding var options: AvatarCreatorOptions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Glasses")
                .font(.headline)
            Toggle("Wear glasses", isOn: $options.glasses)
            Text("Frames are drawn on the avatar's face. If your front photo already shows glasses, leaving this off avoids doubling them.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false,
                           vertical: true)
        }
    }
}

struct MacAvatarShoesTab: View {
    @Binding var options: AvatarCreatorOptions
    var showAdvanced: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Shoes")
                .font(.headline)
            Picker("Shoe color",
                   selection: $options.shoeColorIndex) {
                ForEach(Array((showAdvanced ? AvatarCreatorPalette.shoeColors : Array(AvatarCreatorPalette.shoeColors.prefix(4))).enumerated()),
                    id: \.offset) { index, swatch in
                    Text(swatch.name).tag(index)
                }
            }
            .frame(maxWidth: 320, alignment: .leading)
        }
    }
}

struct MacAvatarActionTab: View {
    @Binding var options: AvatarCreatorOptions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Action")
                .font(.headline)
            Text("The avatar's greeting move. Your choice is stored inside the avatar file itself, so it travels with the avatar wherever the file goes.")
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false,
                           vertical: true)
            Picker("Action", selection: $options.action) {
                ForEach(AvatarAction.allCases) { action in
                    Text(action.macLabel).tag(action)
                }
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            Text(options.action.macBlurb)
                .font(.callout)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false,
                           vertical: true)
        }
    }
}

// MARK: - Bounded photo decode

/// Bounded photo decode for avatar photos (the
/// iPhone creator's v0.94.5 pattern): the raw file
/// is capped before any decode, ImageIO subsamples
/// to 1024 px with orientation baked in, and the
/// face texture is a center-cropped square 512 PNG.
/// A 48 MP photo never becomes a full-size bitmap
/// in this sheet. Skin-tone sampling from the photo
/// is deliberately not done here — the Body step's
/// picker is the honest control.
enum MacAvatarPhotoCodec {
    static let maxRawBytes = 25_000_000
    static let maxPixelSize = 1024

    static func boundedCGImage(from raw: Data) -> CGImage? {
        guard raw.count <= maxRawBytes,
              let source = CGImageSourceCreateWithData(
                  raw as CFData, nil)
        else { return nil }
        let decodeOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize:
                maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(
            source, 0, decodeOptions as CFDictionary)
    }

    static func squarePNG(from image: CGImage) -> Data? {
        let side = min(image.width, image.height)
        guard side > 0 else { return nil }
        let crop = CGRect(
            x: (image.width - side) / 2,
            y: (image.height - side) / 2,
            width: side, height: side)
        guard let cropped = image.cropping(to: crop),
              let context = CGContext(
                  data: nil, width: 512, height: 512,
                  bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo
                      .premultipliedLast.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.draw(cropped,
                     in: CGRect(x: 0, y: 0,
                                width: 512, height: 512))
        guard let scaled = context.makeImage() else {
            return nil
        }
        return NSBitmapImageRep(cgImage: scaled)
            .representation(using: .png, properties: [:])
    }
}
