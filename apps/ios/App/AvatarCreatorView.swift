import PhotosUI
import SwiftUI
import UIKit

/// Avatar Creator (v0.94.0): Settings → Voice →
/// "Create my avatar…" — presets and sliders, a live
/// preview on the real call stage, then "Use this
/// avatar" puts it on stage for every persona, and
/// "Export .vrm" shares the file anywhere.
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
    @ObservedObject private var customAvatar =
        CustomAvatarStore.shared
    @State private var options =
        AvatarCreatorPalette.presets[0]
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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    introText
                    previewStage
                    framingPicker
                    presetPicker
                    describeBox
                    photoSlots
                    appearanceControls
                    outfitControls
                    buildControls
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
                Task {
                    if let data = try? await item
                        .loadTransferable(type: Data.self),
                       let image = UIImage(data: data) {
                        acceptPhoto(image)
                    } else {
                        photoNote = "That photo couldn't be read — try another."
                    }
                }
            }
            .fullScreenCover(isPresented: $showCamera) {
                AvatarCameraPicker { image in
                    showCamera = false
                    if let image { acceptPhoto(image) }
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
            if !previewed {
                backup = try? Data(
                    contentsOf: CustomAvatarStore.fileURL)
                regenerate()
            }
        }
        .onDisappear {
            if previewed && !confirmed { restoreBackup() }
        }
    }

    private var introText: some View {
        Text("Made on this iPhone from fully original StarTek meshes — no cloud, no account, no license strings. The avatar you make is yours to use commercially. Pick a preset, adjust, preview, and it stands on the call stage for every persona.")
            .font(.subheadline)
            .foregroundColor(.secondary)
    }

    private var previewStage: some View {
        HStack {
            Spacer()
            VRMFaceView(
                level: 0, speaking: false, listening: false,
                visemes: [], utteranceStart: nil,
                framing: framing, actionName: nil,
                actionSeq: 0,
                modelFile: CustomAvatarStore.stageModelFile(
                    customActive: true,
                    revision: customAvatar.revision,
                    stockModelFile: "seed.vrm"),
                side: 320)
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

    private var presetPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Preset").font(.headline)
            HStack(spacing: 10) {
                ForEach(AvatarCreatorPalette.presets,
                        id: \.presetName) { preset in
                    Button(preset.presetName) {
                        let photo = options.facePhotoJPEG
                        options = preset
                        options.facePhotoJPEG = photo
                        regenerate()
                    }
                    .buttonStyle(.bordered)
                    .tint(options.presetName == preset.presetName
                          ? .accentColor : .secondary)
                }
            }
            Text("Founder is the house look: bald, glasses, light stubble, navy suit, white sneakers. Every preset is a starting point — adjust anything below, then tap Preview.")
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
    private var photoSlots: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Make it look like you (photos)")
                .font(.headline)
            HStack(spacing: 12) {
                photoSlotView("Front", image: frontPhoto,
                              slot: "front")
                photoSlotView("Left side",
                              image: leftPhoto, slot: "left")
                photoSlotView("Right side",
                              image: rightPhoto, slot: "right")
            }
            Text(photoNote
                 ?? "Front photo does the likeness — face forward, good light, no sunglasses. Side photos are saved with the avatar for later shape work. Photos never leave this iPhone; the front one is baked into the avatar file you make, so exporting the avatar shares that likeness.")
                .font(.caption)
                .foregroundColor(.secondary)
            if frontPhoto != nil {
                Button("Remove photos", role: .destructive) {
                    frontPhoto = nil
                    leftPhoto = nil
                    rightPhoto = nil
                    options.facePhotoJPEG = nil
                    photoNote = nil
                    regenerate()
                }
                .font(.caption)
            }
        }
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
                    showCamera = true
                }
                Button("Choose from library") {
                    photoSlot = slot
                    showPhotoPicker = true
                }
            }
            .font(.caption)
        }
    }

    private func acceptPhoto(_ image: UIImage) {
        switch photoSlot {
        case "left": leftPhoto = image
        case "right": rightPhoto = image
        default:
            frontPhoto = image
            options.facePhotoJPEG =
                Self.faceTextureJPEG(from: image)
            if let skin = Self.nearestSkinIndex(
                for: image) {
                options.skinIndex = skin
            }
        }
        photoNote = photoSlot == "front"
            ? "Front photo set — preview shows your likeness on the face. Add the side photos too if you like."
            : "Side photo saved with the avatar."
        regenerate()
    }

    /// Center square crop at 512px, JPEG — the face
    /// texture the writer embeds.
    private static func faceTextureJPEG(
        from image: UIImage) -> Data? {
        let side = min(image.size.width, image.size.height)
        guard side > 0 else { return nil }
        let crop = CGRect(
            x: (image.size.width - side) / 2,
            y: (image.size.height - side) / 2,
            width: side, height: side)
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: 512, height: 512))
        let squared = renderer.image { _ in
            image.draw(in: CGRect(
                x: -crop.origin.x * 512 / side,
                y: -crop.origin.y * 512 / side,
                width: image.size.width * 512 / side,
                height: image.size.height * 512 / side))
        }
        return squared.jpegData(compressionQuality: 0.85)
    }

    /// Average tone of the photo's center, matched to
    /// the nearest skin swatch.
    private static func nearestSkinIndex(
        for image: UIImage) -> Int? {
        let renderer = UIGraphicsImageRenderer(
            size: CGSize(width: 1, height: 1))
        let pixel = renderer.image { _ in
            image.draw(in: CGRect(
                x: -image.size.width / 2,
                y: -image.size.height / 2,
                width: image.size.width,
                height: image.size.height))
        }
        guard let cg = pixel.cgImage,
              let data = cg.dataProvider?.data,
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

    private var appearanceControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Appearance").font(.headline)
            swatchRow(title: "Skin tone",
                      swatches: AvatarCreatorPalette.skins,
                      selection: $options.skinIndex)
            Picker("Hair", selection: $options.hairStyle) {
                ForEach(AvatarHairStyle.allCases) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            .pickerStyle(.segmented)
            if options.hairStyle != .bald
                || options.facialHair != .none {
                swatchRow(title: "Hair color",
                          swatches: AvatarCreatorPalette.hairColors,
                          selection: $options.hairColorIndex)
            }
            Toggle("Glasses", isOn: $options.glasses)
            Picker("Facial hair",
                   selection: $options.facialHair) {
                ForEach(AvatarFacialHair.allCases) { style in
                    Text(style.rawValue).tag(style)
                }
            }
            .pickerStyle(.segmented)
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
                      swatches: AvatarCreatorPalette.outfitColors,
                      selection: $options.outfitColorIndex)
            swatchRow(title: "Shoe color",
                      swatches: AvatarCreatorPalette.shoeColors,
                      selection: $options.shoeColorIndex)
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
            Button {
                useAvatar()
            } label: {
                Label("Use this avatar",
                      systemImage: "person.crop.circle.badge.checkmark")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            if let exportURL {
                ShareLink(item: exportURL) {
                    Label("Export .vrm",
                          systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            Text("Export shares the .vrm file — it works in other VRM apps and on the Mac. A clean stylized character, not a photo scan; selfie-made avatars are a later tier.")
                .font(.caption)
                .foregroundColor(.secondary)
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
    /// door; also refresh the export file.
    private func regenerate() {
        let data = AvatarCreator.makeVRM(options)
        error = customAvatar.importModel(data: data)
        if error == nil {
            previewed = true
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("my-gus-avatar.vrm")
            try? data.write(to: url, options: .atomic)
            exportURL = url
        }
    }

    private func useAvatar() {
        regenerate()
        if error == nil {
            // v0.94.2: keep it in the library by name
            // and make it the default — earlier avatars
            // stay saved, like downloaded brains.
            let data = AvatarCreator.makeVRM(options)
            let added = AvatarLibraryStore.shared.add(
                data: data,
                name: options.presetName == "Custom"
                    ? "My avatar" : options.presetName)
            if let entry = added.entry {
                AvatarLibraryStore.shared
                    .setDefault(entry.id)
                // Side photos ride beside the avatar
                // file for later shape work.
                for (suffix, photo) in
                    [("left", leftPhoto),
                     ("right", rightPhoto)] {
                    if let photo,
                       let jpeg = photo.jpegData(
                           compressionQuality: 0.85) {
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
    }

    private func cancel() {
        restoreBackup()
        confirmed = true
        dismiss()
    }

    private func restoreBackup() {
        if let backup {
            _ = customAvatar.importModel(data: backup)
        } else if previewed {
            customAvatar.removeModel()
        }
        previewed = false
    }
}


/// System camera for avatar photos (v0.94.3) — the
/// same stock picker pattern the call screen uses.
private struct AvatarCameraPicker:
    UIViewControllerRepresentable {
    let onCapture: (UIImage?) -> Void

    func makeUIViewController(
        context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(
        _ uiViewController: UIImagePickerController,
        context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onCapture: onCapture)
    }

    final class Coordinator: NSObject,
        UIImagePickerControllerDelegate,
        UINavigationControllerDelegate {
        let onCapture: (UIImage?) -> Void
        init(onCapture: @escaping (UIImage?) -> Void) {
            self.onCapture = onCapture
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info:
                [UIImagePickerController.InfoKey: Any]
        ) {
            onCapture(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(
            _ picker: UIImagePickerController) {
            onCapture(nil)
        }
    }
}
