import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import Vision

/// Avatar Creator (v0.94.0): Settings → Voice →
/// "Create my avatar…" — presets and sliders, a live
/// preview on the real call stage, then "Use this
/// avatar" puts it on stage for every persona, and
/// "Export .vrm" shares the file anywhere.

/// The creator steps, same labels, icons, and order
/// as the Mac sheet's MacAvatarCreatorTab.
enum AvatarCreatorTab: String, CaseIterable,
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

extension AvatarAction {
    /// Plain names for the Action step; the stored
    /// raw values stay the plain words the stage's
    /// playAction knows (wave/bow/nod/spin).
    var stepLabel: String {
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

    var stepBlurb: String {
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

/// Stepped tabs (v0.94.8, mirroring the Mac creator
/// of v0.94.7): Photos → Body → Head → Outfit →
/// Glasses → Shoes → Action, starting on Photos,
/// with the live preview stage and framing picker
/// pinned above the tabs — the full-body preview is
/// this screen's advantage over the Mac sheet, so it
/// never scrolls away behind a step. Preview / Use /
/// Export stay below the tabs, always visible.
/// Step content lives in separate computed views
/// (the v0.93.6 lesson: one giant body expression
/// times the type checker out at archive time).
///
/// Preview mechanics, honestly: the stage serves one
/// custom model (custom.vrm), so previewing writes
/// the generated model through CustomAvatarStore —
/// the same door an imported .vrm uses. Whatever
/// custom avatar was there before is kept in memory
/// and restored if the operator cancels; only "Use
/// this avatar" makes the new one permanent.
struct AvatarCreatorView: View {
    @Environment(\.dismiss) private var dismiss
    // v0.94.5: NO observed store in this sheet's
    // init — Glenn's crash was immediate on tapping
    // Create, before the screen appeared. The store
    // is touched only from actions, after first
    // frame; its revision is mirrored into state.
    @State private var previewRevision = 0
    @State private var options =
        AvatarCreatorPalette.presets.first
        ?? AvatarCreatorOptions(
            presetName: "Custom", skinIndex: 1,
            hairStyle: .bald, hairColorIndex: 4,
            glasses: true, facialHair: .stubble,
            outfit: .suit, outfitColorIndex: 0,
            shoeColorIndex: 0, build: 1.0, height: 1.0)
    @State private var framing = "full"
    @State private var error: String?
    @State private var previewed = false
    @State private var confirmed = false
    @State private var backup: Data?
    @State private var exportURL: URL?
    @State private var describeText = ""
    @State private var describeNote: String?
    @State private var frontPhoto: UIImage?
    @State private var leftPhoto: UIImage?
    @State private var rightPhoto: UIImage?
    @State private var photoSlot = "front"
    @State private var libraryItem: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var showCamera = false
    @State private var photoNote: String?
    /// v0.94.5 crash hardening: generation runs off
    /// the main actor; the token drops stale results
    /// and results landing after dismissal.
    @State private var generating = false
    @State private var generationToken = 0
    @State private var lastGenerated: Data?
    @State private var dismissed = false
    /// Photo source (Glenn 2026-12-18): guided
    /// selfies OR uploaded photos — user's choice,
    /// equal prominence, same generation after.
    @State private var photoSource = "selfies"
    @State private var showGuidedSelfies = false
    /// Current step (v0.94.8); the creator opens on
    /// Photos, like the Mac sheet.
    @State private var tab: AvatarCreatorTab = .photos
    /// v0.94.13 kid-friendly: detail behind Advanced, default off.
    @State private var showAdvanced = false
    /// Rising sequence for the Action step's "Try
    /// it": each tap bumps it and the preview stage
    /// plays options.action once. Idle plays nothing.
    @State private var actionSeq = 0
    /// Import instead (v0.99.1): a picked .vrm goes
    /// straight to the library and opens the assign
    /// sheet — it never touches the preview/backup
    /// flow above. Separate state for the picker and
    /// the sheet, so neither fights the creator's own
    /// presentation.
    @State private var showImportPicker = false
    @State private var importedEntry: AvatarLibraryEntry?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    introText
                    previewStage
                    framingPicker
                    tabBar
                    Toggle("Advanced", isOn: $showAdvanced).font(.subheadline)
                    tabContent
                    actionButtons
                    if let error {
                        Text(error)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
                .padding()
            }
            .photosPicker(isPresented: $showPhotoPicker,
                          selection: $libraryItem,
                          matching: .images)
            .onChange(of: libraryItem) { _, item in
                guard let item else { return }
                libraryItem = nil
                let slot = photoSlot
                Task {
                    // v0.94.5: raw cap + ImageIO
                    // thumbnail decode off the main
                    // actor (the v0.93.1 board pattern).
                    // The old path decoded the full
                    // 48 MP pick with UIImage(data:) and
                    // mutated state off the main actor —
                    // a jetsam/crash after picking.
                    let raw = try? await item
                        .loadTransferable(type: Data.self)
                    let image: UIImage? =
                        await Task.detached(
                            priority: .userInitiated) {
                            raw.flatMap {
                                AvatarPhotoCodec
                                    .boundedImage(from: $0)
                            }
                        }.value
                    await MainActor.run {
                        if let raw,
                           raw.count
                               > AvatarPhotoCodec.maxRawBytes {
                            photoNote = "That photo is too large (over 25 MB) — pick a smaller copy. Nothing was changed."
                        } else if let image {
                            photoSlot = slot
                            acceptPhoto(image)
                        } else {
                            photoNote = "That photo couldn't be read — try another."
                        }
                    }
                }
            }
            .fullScreenCover(
                isPresented: $showGuidedSelfies) {
                GuidedSelfieView { photos in
                    showGuidedSelfies = false
                    acceptGuidedPhotos(photos)
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                AvatarCameraPicker { image in
                    showCamera = false
                    if let image {
                        acceptCameraPhoto(image)
                    }
                }
                .ignoresSafeArea()
            }
            .navigationTitle("Create my avatar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { cancel() }
                }
            }
        }
        .onAppear {
            dismissed = false
            guard !previewed && !generating else { return }
            // Deferred past first frame (v0.94.5):
            // presentation does no generation and no
            // file IO; the placeholder shows first.
            Task {
                try? await Task.sleep(
                    nanoseconds: 350_000_000)
                let existing = await Task.detached(
                    priority: .utility) {
                    try? Data(contentsOf:
                        CustomAvatarStore.fileURL)
                }.value
                await MainActor.run {
                    guard !dismissed, !previewed,
                          !generating else { return }
                    backup = existing
                    regenerate()
                }
            }
        }
        .onDisappear {
            dismissed = true
            generationToken += 1
            generating = false
            if previewed && !confirmed { restoreBackup() }
        }
    }

    private var introText: some View {
        Text("Made on this iPhone from fully original StarTek meshes — no cloud, no account, no license strings. The avatar you make is yours to use commercially. Start with photos or skip them, then step through body, head, outfit, glasses, shoes, and action — preview as you go, and it stands on the call stage for every persona.")
            .font(.subheadline)
            .foregroundColor(.secondary)
    }

    private var previewStage: some View {
        HStack {
            Spacer()
            if previewed {
                stageView
            } else {
                // First frame is a placeholder (v0.94.5):
                // no web view, no generation, no file
                // IO while the sheet is presenting.
                RoundedRectangle(cornerRadius: 28)
                    .fill(Color.secondary.opacity(0.12))
                    .frame(width: 240, height: 340)
                    .overlay {
                        VStack(spacing: 10) {
                            Image(systemName:
                                "person.crop.circle")
                                .font(.largeTitle)
                                .foregroundColor(.secondary)
                            Text(generating
                                 ? "Making your avatar…"
                                 : "Your avatar will appear here")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
            }
            Spacer()
        }
        .overlay {
            if generating && previewed {
                VStack(spacing: 8) {
                    ProgressView()
                    Text("Making your avatar…")
                        .font(.caption)
                }
                .padding(12)
                .background(.ultraThinMaterial,
                            in: RoundedRectangle(
                                cornerRadius: 14))
            }
        }
    }

    private var stageView: some View {
        HStack {
            Spacer()
            VRMFaceView(
                level: 0, speaking: false, listening: false,
                visemes: [], utteranceStart: nil,
                framing: framing,
                actionName: options.action == .idle
                    ? nil : options.action.rawValue,
                actionSeq: actionSeq,
                modelFile: CustomAvatarStore.stageModelFile(
                    customActive: previewed,
                    revision: previewRevision,
                    stockModelFile: "seed.vrm"),
                side: framing == "full" ? 205 : 300)
            Spacer()
        }
    }

    private var framingPicker: some View {
        Picker("Preview", selection: $framing) {
            Text("Full body").tag("full")
            Text("Upper body").tag("upper")
            Text("Face").tag("face")
        }
        .pickerStyle(.segmented)
    }

    /// Step chips (v0.94.8): a horizontal scroll row
    /// of icon + label pills, same steps as the Mac
    /// sheet. The selected step is filled; every chip
    /// is a plain button VoiceOver can name.
    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(AvatarCreatorTab.allCases) { step in
                    tabChip(step)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func tabChip(
        _ step: AvatarCreatorTab) -> some View {
        Button {
            tab = step
        } label: {
            HStack(spacing: 6) {
                Image(systemName: step.icon)
                Text(step.rawValue)
            }
            .font(.subheadline)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                Capsule().fill(tab == step
                               ? Color.accentColor
                               : Color.secondary
                                   .opacity(0.14)))
            .foregroundColor(tab == step
                             ? .white : .primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Step: \(step.rawValue)")
        .accessibilityAddTraits(tab == step
                                ? [.isSelected] : [])
    }

    /// One step at a time; each step is its own
    /// computed view so no single body expression
    /// grows giant (the type-check timeout lesson).
    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .photos:
            photosTab
        case .body:
            bodyTab
        case .head:
            headTab
        case .outfit:
            outfitTab
        case .glasses:
            glassesTab
        case .shoes:
            shoesTab
        case .action:
            actionTab
        }
    }

    /// Body step: preset, build/height, skin tone.
    private var bodyTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            presetPicker
            HStack(spacing: 10) {
                ForEach([("Slim", 0.85), ("Regular", 1.0), ("Broad", 1.2)], id: \.0) { name, value in
                    Button { options.build = value; regenerate() } label: {
                        VStack { Image(systemName: "figure.stand").font(.title2); Text(name) }
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                    }.buttonStyle(.bordered)
                    .tint(abs(options.build - value) < 0.05 ? .accentColor : .secondary)
                }
            }
            if showAdvanced {
                buildControls
                swatchRow(title: "Skin tone",
                          swatches: AvatarCreatorPalette.skins,
                          selection: $options.skinIndex)
            }
        }
    }

    /// Head step: hair, facial hair, and the
    /// describe-it box (words can set more than the
    /// head; it lives here like the Mac sheet).
    private var headTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            headControls
            Toggle("Glasses", isOn: $options.glasses)
            if showAdvanced { describeBox }
        }
    }

    /// Outfit step: outfit and its color. Shoes get
    /// their own step, like the Mac sheet.
    private var outfitTab: some View {
        outfitControls
    }

    /// Glasses step: the toggle, plainly explained.
    private var glassesTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Glasses").font(.headline)
            Toggle("Glasses", isOn: $options.glasses)
            Text("Frames are drawn on the avatar's face. If your front photo already shows glasses, leaving this off avoids doubling them. Tap Preview to see the change on the stage.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    /// Shoes step: shoe color.
    private var shoesTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Shoes").font(.headline)
            swatchRow(title: "Shoe color",
                      swatches: showAdvanced ? AvatarCreatorPalette.shoeColors : Array(AvatarCreatorPalette.shoeColors.prefix(4)),
                      selection: $options.shoeColorIndex)
            Text("Tap Preview to see the change on the stage.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    /// Action step (v0.94.8): the greeting move,
    /// stored inside the avatar file itself (the
    /// v0.94.7 extras), with "Try it" playing it on
    /// the preview stage above. Picking regenerates
    /// so the stored file always matches the pick;
    /// idle is the calm default and plays nothing.
    private var actionTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Action").font(.headline)
            Text("The avatar's greeting move. Your choice is stored inside the avatar file itself, so it travels with the avatar wherever the file goes.")
                .font(.caption)
                .foregroundColor(.secondary)
            Picker("Action", selection: $options.action) {
                ForEach(AvatarAction.allCases) { action in
                    Text(action.stepLabel).tag(action)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: options.action) { _, _ in
                regenerate()
            }
            Text(options.action.stepBlurb)
                .font(.caption)
                .foregroundColor(.secondary)
            Button {
                actionSeq += 1
            } label: {
                Label("Try it", systemImage: "hand.wave")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(generating || !previewed
                      || options.action == .idle)
            if options.action == .idle {
                Text("Idle needs no trying — pick Wave, Bow, Spin, Jump, or Dance and tap Try it to see it on the stage.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var presetPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Preset").font(.headline)
            HStack(spacing: 10) {
                ForEach(AvatarCreatorPalette.presets,
                        id: \.presetName) { preset in
                    Button(preset.presetName) {
                        let photo = options.facePhotoJPEG
                        let left = options.leftPhotoJPEG
                        let right = options.rightPhotoJPEG
                        let action = options.action
                        options = preset
                        options.facePhotoJPEG = photo
                        options.leftPhotoJPEG = left
                        options.rightPhotoJPEG = right
                        options.action = action
                        regenerate()
                    }
                    .buttonStyle(.bordered)
                    .tint(options.presetName == preset.presetName
                          ? .accentColor : .secondary)
                }
            }
            Text("Founder is the house look: bald, glasses, light stubble, navy suit, white sneakers. Every preset is a starting point — picking one keeps your photos and your chosen action. Adjust anything in the steps, then tap Preview.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    /// Describe it (v0.94.1, Glenn: the Mac could
    /// type, this screen could not) — words set the
    /// same controls, read on this iPhone.
    private var describeBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Describe what you want").font(.headline)
            HStack(spacing: 8) {
                TextField(
                    "e.g. bald man, glasses, stubble, navy suit, white sneakers",
                    text: $describeText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { applyDescription() }
                Button("Make it") { applyDescription() }
                    .buttonStyle(.bordered)
                    .disabled(describeText
                        .trimmingCharacters(
                            in: .whitespacesAndNewlines)
                        .isEmpty)
            }
            Text(describeNote
                 ?? "Words are read on this iPhone — hair, glasses, beard, outfit, colors, build. Nothing is sent anywhere.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private func applyDescription() {
        let applied = AvatarDescribeParser.apply(
            describeText, to: &options)
        options.presetName = "Custom"
        describeNote = applied.isEmpty
            ? "No words I know in that yet — try bald, glasses, beard, navy suit, white sneakers, slim, tall."
            : "Set from your words: "
                + applied.joined(separator: ", ") + "."
        regenerate()
    }

    /// Photo avatar (v0.94.3, Glenn: Avaturn's front
    /// + 2 side photos): the front photo textures the
    /// face for real likeness; side photos are kept
    /// with the avatar and the front photo's tone
    /// sets the skin pick. On-device only, honestly
    /// a photo likeness — not cloud generation.
    private var photosTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Make it look like you (photos)")
                .font(.headline)
            Picker("Photo source",
                   selection: $photoSource) {
                Text("Take selfies").tag("selfies")
                Text("Upload photos").tag("upload")
            }
            .pickerStyle(.segmented)
            Text(photoSource == "selfies"
                 ? "GUS walks you through three quick selfies — front, left, right. Your choice; nothing is forced."
                 : "Pick photos you already have — front is required, sides are optional. Your choice; nothing is forced.")
                .font(.caption)
                .foregroundColor(.secondary)
            if photoSource == "selfies" {
                Button {
                    if UIImagePickerController
                        .isSourceTypeAvailable(.camera) {
                        showGuidedSelfies = true
                    } else {
                        photoNote = "The camera isn't available right now — upload photos instead."
                    }
                } label: {
                    Label("Start guided selfies",
                          systemImage: "camera")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            HStack(spacing: 12) {
                photoSlotView("Front", image: frontPhoto,
                              slot: "front")
                photoSlotView("Left side",
                              image: leftPhoto, slot: "left")
                photoSlotView("Right side",
                              image: rightPhoto, slot: "right")
            }
            Text(photoNote
                 ?? "Front photo does the likeness — face forward, good light, no sunglasses. Side photos wrap the sides of the head. Either way, photos stay on this iPhone; they are baked into the avatar file you make, so exporting the avatar shares that likeness. This is a photo-textured likeness made on-device, not a cloud-generated scan.")
                .font(.caption)
                .foregroundColor(.secondary)
            Button("Skip photos (preset only)") {
                skipPhotos()
            }
            .buttonStyle(.bordered)
            if frontPhoto != nil {
                Button("Remove photos", role: .destructive) {
                    frontPhoto = nil
                    leftPhoto = nil
                    rightPhoto = nil
                    options.facePhotoJPEG = nil
                    options.leftPhotoJPEG = nil
                    options.rightPhotoJPEG = nil
                    photoNote = nil
                    regenerate()
                }
                .font(.caption)
            }
        }
    }

    /// Skip the photos and build from a preset
    /// (v0.94.8, the Mac sheet's shape): any photos
    /// already taken are cleared, so "preset only"
    /// means what it says, then on to Body.
    private func skipPhotos() {
        if frontPhoto != nil || leftPhoto != nil
            || rightPhoto != nil {
            frontPhoto = nil
            leftPhoto = nil
            rightPhoto = nil
            options.facePhotoJPEG = nil
            options.leftPhotoJPEG = nil
            options.rightPhotoJPEG = nil
            photoNote = nil
            regenerate()
        }
        tab = .body
    }

    private func photoSlotView(_ title: String,
                               image: UIImage?,
                               slot: String) -> some View {
        VStack(spacing: 6) {
            Group {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "person.crop.rectangle")
                        .font(.title)
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: 84, height: 84)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.secondary.opacity(0.35)))
            Text(title).font(.caption)
            Menu("Add") {
                Button("Take photo") {
                    photoSlot = slot
                    if UIImagePickerController
                        .isSourceTypeAvailable(.camera) {
                        showCamera = true
                    } else {
                        photoNote = "The camera isn't available right now — choose a photo from the library instead."
                    }
                }
                Button("Choose from library") {
                    photoSlot = slot
                    showPhotoPicker = true
                }
            }
            .font(.caption)
        }
    }

    /// Camera captures arrive full-resolution; bound
    /// them through the same codec before any use
    /// (v0.94.5), off the main actor.
    private func acceptCameraPhoto(_ image: UIImage) {
        let slot = photoSlot
        Task {
            let bounded: UIImage? =
                await Task.detached(
                    priority: .userInitiated) {
                    image.jpegData(
                        compressionQuality: 0.9).flatMap {
                        AvatarPhotoCodec.boundedImage(
                            from: $0)
                    }
                }.value
            await MainActor.run {
                if let bounded {
                    photoSlot = slot
                    acceptPhoto(bounded)
                } else {
                    photoNote = "That photo couldn't be read — try again."
                }
            }
        }
    }

    private func acceptGuidedPhotos(
        _ photos: [String: UIImage]) {
        guard !photos.isEmpty else { return }
        for slot in ["front", "left", "right"] {
            if let image = photos[slot] {
                photoSlot = slot
                acceptPhoto(image)
            }
        }
        photoNote = "Selfies set — preview shows your likeness. Retake any slot below if you like."
    }

    private func acceptPhoto(_ image: UIImage) {
        let slot = photoSlot
        switch slot {
        case "left": leftPhoto = image
        case "right": rightPhoto = image
        default: frontPhoto = image
        }
        if let skin = Self.nearestSkinIndex(for: image),
           slot == "front" {
            options.skinIndex = skin
        }
        if slot == "front" {
            // v0.94.10: a front photo carries its own
            // glasses if it has them — modeled frames
            // over it doubled them in Glenn's shot.
            options.glasses = false
        }
        // Face-centered, feathered texture off the
        // main actor (v0.94.6); same path whether the
        // photo came from guided selfies or upload.
        Task {
            let texture = await Task.detached(
                priority: .userInitiated) {
                Self.faceTexturePNG(from: image)
            }.value
            await MainActor.run {
                guard let texture else {
                    photoNote = "That photo couldn't be used — try another."
                    return
                }
                switch slot {
                case "left":
                    options.leftPhotoJPEG = texture
                case "right":
                    options.rightPhotoJPEG = texture
                default:
                    options.facePhotoJPEG = texture
                }
                photoNote = slot == "front"
                    ? "Front photo set — preview shows your likeness on the face. Add the side photos too if you like."
                    : "Side photo set — it wraps that side of the head."
                regenerate()
            }
        }
    }

    /// Face-centered square crop with a feathered
    /// alpha edge (v0.94.6): Vision finds the face so
    /// the likeness lands centered even in an
    /// off-center selfie; no face found falls back to
    /// center crop. PNG keeps the feather. Runs off
    /// the main actor; image is already bounded.
    nonisolated private static func faceTexturePNG(
        from image: UIImage) -> Data? {
        let size = image.size
        guard size.width > 0, size.height > 0
        else { return nil }
        var cropSide = min(size.width, size.height)
        var center = CGPoint(x: size.width / 2,
                             y: size.height / 2)
        if let cg = image.cgImage {
            let request = VNDetectFaceRectanglesRequest()
            let handler = VNImageRequestHandler(
                cgImage: cg, options: [:])
            if (try? handler.perform([request])) != nil,
               let face = request.results?.first {
                // Vision boxes are normalized with a
                // bottom-left origin.
                let box = face.boundingBox
                center = CGPoint(
                    x: box.midX * size.width,
                    y: (1 - box.midY) * size.height)
                cropSide = min(
                    max(box.width * size.width,
                        box.height * size.height) * 1.45,
                    min(size.width, size.height))
            }
        }
        let origin = CGPoint(
            x: min(max(center.x - cropSide / 2, 0),
                   max(size.width - cropSide, 0)),
            y: min(max(center.y - cropSide / 2, 0),
                   max(size.height - cropSide, 0)))
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: 512, height: 512),
            format: format)
        let squared = renderer.image { context in
            let scale = 512 / cropSide
            image.draw(in: CGRect(
                x: -origin.x * scale,
                y: -origin.y * scale,
                width: size.width * scale,
                height: size.height * scale))
            // Feather: erase toward the edges with a
            // radial gradient so photo blends to skin.
            let cg = context.cgContext
            cg.setBlendMode(.destinationIn)
            let colors = [
                UIColor.white.cgColor,
                UIColor.white.cgColor,
                UIColor.clear.cgColor,
            ] as CFArray
            if let gradient = CGGradient(
                colorsSpace: CGColorSpaceCreateDeviceRGB(),
                colors: colors,
                locations: [0, 0.84, 1]) {
                cg.drawRadialGradient(
                    gradient,
                    startCenter: CGPoint(x: 256, y: 256),
                    startRadius: 0,
                    endCenter: CGPoint(x: 256, y: 256),
                    endRadius: 256,
                    options: [])
            }
        }
        return squared.pngData()
    }

    /// Average tone of the photo's center, matched to
    /// the nearest skin swatch.
    private static func nearestSkinIndex(
        for image: UIImage) -> Int? {
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: 1, height: 1))
        // Draw scaled INTO the 1x1 target (v0.94.5:
        // the old rect drew at full photo size).
        let pixel = renderer.image { _ in
            image.draw(in: CGRect(
                x: -0.5, y: -0.5, width: 1, height: 1))
        }
        guard let cg = pixel.cgImage,
              let data = cg.dataProvider?.data,
              CFDataGetLength(data) >= 3,
              let bytes = CFDataGetBytePtr(data)
        else { return nil }
        let r = Double(bytes[0]) / 255
        let g = Double(bytes[1]) / 255
        let b = Double(bytes[2]) / 255
        return AvatarCreatorPalette.skins.indices.min {
            let a = AvatarCreatorPalette.skins[$0]
            let c = AvatarCreatorPalette.skins[$1]
            let da = (a.r - r) * (a.r - r)
                + (a.g - g) * (a.g - g)
                + (a.b - b) * (a.b - b)
            let dc = (c.r - r) * (c.r - r)
                + (c.g - g) * (c.g - g)
                + (c.b - b) * (c.b - b)
            return da < dc
        }
    }

    private var headControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Head").font(.headline)
            Picker("Hair", selection: $options.hairStyle) {
                ForEach(AvatarHairStyle.allCases) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            .pickerStyle(.segmented)
            if showAdvanced && (options.hairStyle != .bald
                || options.facialHair != .none) {
                swatchRow(title: "Hair color",
                          swatches: AvatarCreatorPalette.hairColors,
                          selection: $options.hairColorIndex)
            }
            if showAdvanced { Picker("Facial hair",
                   selection: $options.facialHair) {
                ForEach(AvatarFacialHair.allCases) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            .pickerStyle(.segmented)
            }
        }
    }

    private var outfitControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Outfit").font(.headline)
            Picker("Outfit", selection: $options.outfit) {
                ForEach(AvatarOutfit.allCases) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            .pickerStyle(.segmented)
            swatchRow(title: "Outfit color",
                      swatches: showAdvanced ? AvatarCreatorPalette.outfitColors : Array(AvatarCreatorPalette.outfitColors.prefix(4)),
                      selection: $options.outfitColorIndex)
            if options.outfit == .suit {
                Text("Suit comes with shirt, tie, and pocket square.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var buildControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Build").font(.headline)
            HStack {
                Text("Slim")
                Slider(value: $options.build, in: 0.8...1.25)
                Text("Broad")
            }
            .font(.caption)
            HStack {
                Text("Shorter")
                Slider(value: $options.height, in: 0.92...1.08)
                Text("Taller")
            }
            .font(.caption)
        }
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            Button {
                regenerate()
            } label: {
                Label("Preview", systemImage: "eye")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(generating)
            Button {
                useAvatar()
            } label: {
                Label("Use this avatar",
                      systemImage: "person.crop.circle.badge.checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(generating)
            if let exportURL,
               FileManager.default.fileExists(
                   atPath: exportURL.path) {
                ShareLink(item: exportURL) {
                    Label("Export .vrm",
                          systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            // v0.94.19 (Glenn): no GLB export button —
            // format conversion buys no quality; the
            // .vrm is the export. makeGLB stays in
            // AvatarCreator for later, unbuttoned.
            Text("Export shares the .vrm file — it works in other VRM apps and on the Mac. A clean stylized character, not a photo scan; selfie-made avatars are a later tier.")
                .font(.caption)
                .foregroundColor(.secondary)
            // v0.99.1: the other door — bring a .vrm made
            // elsewhere. It is saved to My avatars as-is
            // and assigned to personas; the creator's
            // sliders only reshape avatars GUS makes
            // here, they cannot tweak an imported mesh.
            Button {
                showImportPicker = true
            } label: {
                Label("Import a .vrm instead…",
                      systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            Text("Already have a .vrm from VRoid Studio or Avaturn? Import it and assign it to personas. The sliders above tweak avatars GUS makes here — an imported avatar is saved, named, and assigned as-is; its mesh isn't reshaped by these sliders.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .fileImporter(
            isPresented: $showImportPicker,
            // Same door as Settings' custom avatar
            // picker: .vrm has no system type, so accept
            // generic data too and let validation refuse
            // anything that is not a VRM, in plain words.
            allowedContentTypes: [
                UTType(filenameExtension: "vrm") ?? .data,
                .data,
            ],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    let added = AvatarLibraryStore.shared
                        .importFile(from: url)
                    if let entry = added.entry {
                        error = nil
                        importedEntry = entry
                    } else {
                        error = added.problem
                    }
                }
            case .failure:
                error =
                    "That file couldn't be picked — try again from Files."
            }
        }
        .sheet(item: $importedEntry) { entry in
            AvatarAssignSheet(entry: entry)
        }
    }

    private func swatchRow(title: String,
                           swatches: [AvatarSwatch],
                           selection: Binding<Int>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(swatches.enumerated()),
                            id: \.offset) { index, swatch in
                        Button {
                            selection.wrappedValue = index
                        } label: {
                            VStack(spacing: 4) {
                                Circle()
                                    .fill(Color(
                                        red: swatch.r,
                                        green: swatch.g,
                                        blue: swatch.b))
                                    .frame(width: 34, height: 34)
                                    .overlay(
                                        Circle().stroke(
                                            selection.wrappedValue
                                                == index
                                                ? Color.accentColor
                                                : Color.secondary
                                                    .opacity(0.35),
                                            lineWidth:
                                                selection.wrappedValue
                                                == index ? 3 : 1))
                                Text(swatch.name)
                                    .font(.caption2)
                                    .foregroundColor(.primary)
                            }
                        }
                        .accessibilityLabel(
                            "\(title): \(swatch.name)")
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    /// Generate from the current controls and put it
    /// on the preview stage through the custom-avatar
    /// door; also refresh the export file. Runs off
    /// the main actor (v0.94.5: synchronous generation
    /// on appear froze/crashed the sheet on device);
    /// stale or post-dismissal results are dropped,
    /// and failure is plain words, never a crash.
    private func regenerate() {
        generationToken += 1
        let token = generationToken
        let snapshot = options
        generating = true
        Task {
            let data = await Task.detached(
                priority: .userInitiated) {
                AvatarCreator.makeVRM(snapshot)
            }.value
            await MainActor.run {
                guard token == generationToken,
                      !dismissed else { return }
                generating = false
                let problem =
                    CustomAvatarStore.shared.importModel(data: data)
                if let problem {
                    error = "The preview couldn't be made: "
                        + problem
                    return
                }
                error = nil
                previewRevision =
                    CustomAvatarStore.shared.revision
                previewed = true
                lastGenerated = data
                let url = FileManager.default
                    .temporaryDirectory
                    .appendingPathComponent(
                        "my-gus-avatar.vrm")
                do {
                    try data.write(to: url,
                                   options: .atomic)
                    exportURL = url
                } catch {
                    exportURL = nil
                }
            }
        }
    }

    private func useAvatar() {
        guard let data = lastGenerated else {
            regenerate()
            error = "Still making your avatar — tap Use this avatar again in a moment."
            return
        }
        // v0.94.2: keep it in the library by name
        // and make it the default — earlier avatars
        // stay saved, like downloaded brains.
        let added = AvatarLibraryStore.shared.add(
            data: data,
            name: options.presetName == "Custom"
                ? "My avatar" : options.presetName)
        if let problem = added.problem {
            error = problem
            return
        }
        if let entry = added.entry {
            AvatarLibraryStore.shared
                .setDefault(entry.id)
            // Side photos ride beside the avatar
            // file for later shape work. Bounded
            // already at accept time (v0.94.5).
            for (suffix, photo) in
                [("left", leftPhoto),
                 ("right", rightPhoto)] {
                if let photo,
                   let jpeg = AvatarPhotoCodec
                       .boundedJPEG(from: photo) {
                    let url = AvatarLibraryStore
                        .libraryDir
                        .appendingPathComponent(
                            "\(entry.id)-\(suffix).jpg")
                    try? jpeg.write(to: url,
                                    options: .atomic)
                }
            }
        }
        confirmed = true
        dismiss()
    }

    private func cancel() {
        restoreBackup()
        confirmed = true
        dismiss()
    }

    private func restoreBackup() {
        if let backup {
            _ = CustomAvatarStore.shared
                .importModel(data: backup)
        } else if previewed {
            CustomAvatarStore.shared.removeModel()
        }
        previewed = false
    }
}


/// System camera for avatar photos (v0.94.3) — the
/// same stock picker pattern the call screen uses.
struct AvatarCameraPicker:
    UIViewControllerRepresentable {
    var guidance: String? = nil
    let onCapture: (UIImage?) -> Void

    func makeUIViewController(
        context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraDevice = .front
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        if let guidance {
            picker.cameraOverlayView =
                Self.guidanceOverlay(guidance)
        }
        return picker
    }

    func updateUIViewController(
        _ uiViewController: UIImagePickerController,
        context: Context) {}

    /// Guidance words + face oval over the camera
    /// preview (v0.94.6). Display only — touches pass
    /// through to the shutter controls.
    private static func guidanceOverlay(
        _ guidance: String) -> UIView {
        let screen = UIScreen.main.bounds
        let overlay = UIView(frame: screen)
        overlay.isUserInteractionEnabled = false
        let oval = UIView(frame: CGRect(
            x: screen.midX - 110, y: screen.midY - 190,
            width: 220, height: 290))
        oval.layer.borderColor =
            UIColor.systemBlue.cgColor
        oval.layer.borderWidth = 3
        oval.layer.cornerRadius = 110
        overlay.addSubview(oval)
        let label = UILabel(frame: CGRect(
            x: 24, y: 70, width: screen.width - 48,
            height: 64))
        label.text = guidance
        label.font = .boldSystemFont(ofSize: 26)
        label.textColor = .white
        label.textAlignment = .center
        label.numberOfLines = 2
        label.shadowColor = .black
        label.shadowOffset = CGSize(width: 0, height: 1)
        overlay.addSubview(label)
        return overlay
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture)
    }

    final class Coordinator: NSObject,
        UIImagePickerControllerDelegate,
        UINavigationControllerDelegate {
        let onCapture: (UIImage?) -> Void
        private var finished = false
        init(onCapture: @escaping (UIImage?) -> Void) {
            self.onCapture = onCapture
        }

        /// One callback, on the main actor (v0.94.5:
        /// dismissal safety — a double or off-main
        /// callback could tear the cover down twice).
        private func finish(_ image: UIImage?) {
            guard !finished else { return }
            finished = true
            DispatchQueue.main.async { [onCapture] in
                onCapture(image)
            }
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info:
                [UIImagePickerController.InfoKey: Any]
        ) {
            finish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(
            _ picker: UIImagePickerController) {
            finish(nil)
        }
    }
}

/// Bounded photo decode for avatar photos (v0.94.5,
/// the v0.93.1 board pattern): raw cap before any
/// decode, ImageIO thumbnail subsample to 1024 px,
/// orientation baked in. A 48 MP selfie never becomes
/// a full-size bitmap in this screen.
enum AvatarPhotoCodec {
    static let maxRawBytes = 25_000_000
    static let maxPixelSize = 1024

    static func boundedImage(from raw: Data) -> UIImage? {
        guard raw.count <= maxRawBytes,
              let source = CGImageSourceCreateWithData(
                  raw as CFData, nil)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize:
                maxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(
            source, 0, options as CFDictionary)
        else { return nil }
        return UIImage(cgImage: thumb)
    }

    static func boundedJPEG(from image: UIImage) -> Data? {
        let longest = max(image.size.width,
                          image.size.height)
        guard longest > 0 else { return nil }
        if longest <= CGFloat(maxPixelSize) {
            return image.jpegData(
                compressionQuality: 0.85)
        }
        let scale = CGFloat(maxPixelSize) / longest
        let size = CGSize(
            width: image.size.width * scale,
            height: image.size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: size)
        let scaled = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero,
                                  size: size))
        }
        return scaled.jpegData(compressionQuality: 0.85)
    }
}

/// Guided selfies (v0.94.6, Glenn: "allow gus to
/// use the camera to take some selfies of me,
/// front/left/right"): one step at a time with plain
/// guidance, retake or skip the sides, then the
/// same generation path uploaded photos take.
/// Photos stay on this iPhone.
struct GuidedSelfieView: View {
    let onFinish: ([String: UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0
    @State private var photos: [String: UIImage] = [:]
    @State private var showCamera = false
    @State private var pending: UIImage?

    private struct Step {
        let slot: String
        let title: String
        let guidance: String
        let optional: Bool
    }
    private let steps = [
        Step(slot: "front", title: "Front",
             guidance: "Look straight at the camera",
             optional: false),
        Step(slot: "left", title: "Left side",
             guidance: "Turn your head left",
             optional: true),
        Step(slot: "right", title: "Right side",
             guidance: "Turn your head right",
             optional: true),
    ]

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if step < steps.count {
                    stepBody(steps[step])
                } else {
                    doneBody
                }
            }
            .padding()
            .navigationTitle("Guided selfies")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onFinish([:]) }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                if step < steps.count {
                    AvatarCameraPicker(
                        guidance: steps[step].guidance
                    ) { image in
                        showCamera = false
                        if let image {
                            bound(image)
                        }
                    }
                    .ignoresSafeArea()
                }
            }
        }
    }

    @ViewBuilder
    private func stepBody(_ current: Step) -> some View {
        Text("Step \(step + 1) of \(steps.count) — \(current.title)")
            .font(.headline)
        Text(current.guidance)
            .font(.title3)
            .multilineTextAlignment(.center)
        ZStack {
            Ellipse()
                .stroke(Color.accentColor, lineWidth: 3)
                .frame(width: 220, height: 290)
            if let pending {
                Image(uiImage: pending)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 220, height: 290)
                    .clipShape(Ellipse())
            } else {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 72))
                    .foregroundColor(.secondary)
            }
        }
        Text("Good light helps. Line your face up in the oval. Photos stay on this iPhone.")
            .font(.caption)
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
        if pending == nil {
            Button {
                showCamera = true
            } label: {
                Label("Take \(current.title.lowercased()) selfie",
                      systemImage: "camera")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            if current.optional {
                Button("Skip this side") { advance() }
            }
        } else {
            Button {
                if let pending {
                    photos[current.slot] = pending
                }
                pending = nil
                advance()
            } label: {
                Label(step == steps.count - 1
                      ? "Use these selfies"
                      : "Use this one — next",
                      systemImage: "checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button("Retake") {
                pending = nil
                showCamera = true
            }
        }
    }

    private var doneBody: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 56))
                .foregroundColor(.accentColor)
            Text("Selfies ready — making your avatar from them now.")
                .multilineTextAlignment(.center)
            Button("Done") { onFinish(photos) }
                .buttonStyle(.borderedProminent)
        }
        .onAppear { onFinish(photos) }
    }

    private func advance() {
        if step + 1 < steps.count {
            step += 1
        } else {
            onFinish(photos)
        }
    }

    /// Bound the capture before it is kept (v0.94.5
    /// codec), off the main actor.
    private func bound(_ image: UIImage) {
        Task {
            let bounded: UIImage? =
                await Task.detached(
                    priority: .userInitiated) {
                    image.jpegData(
                        compressionQuality: 0.9).flatMap {
                        AvatarPhotoCodec.boundedImage(
                            from: $0)
                    }
                }.value
            await MainActor.run {
                pending = bounded ?? image
            }
        }
    }
}
