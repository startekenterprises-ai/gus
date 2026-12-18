import SwiftUI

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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    introText
                    previewStage
                    framingPicker
                    presetPicker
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
                        options = preset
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
