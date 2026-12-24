import ImageIO
import Photos
import PhotosUI
import MediaPlayer
import SwiftUI

/// Watch face pack (v0.91.9, recentered v0.92.1).
///
/// The honest shape of this feature: Apple does not allow
/// true third-party watch faces. Every "watch faces" app in
/// the store — MobyFox and kin — ships wallpaper images for
/// Apple's own Photos face. So that is what this is, done
/// properly: four GUS images with the subject dead-center
/// (raised a touch so the time Apple overlays bottom-right
/// lands below the subject, not across it), saved to
/// Photos with one tap, then picked in the Watch app's Face
/// Gallery. Tapping the time opening Calendar is Apple's
/// Photos-face behavior, not something a face app controls.
/// v0.92.1 adds the GUS complications (Talk to Gus, GUS
/// status) for the Photos face's top and bottom slots.
struct WatchFace: Identifiable {
    let id: String
    let title: String
    let blurb: String
    /// Asset-catalog image name (WatchFace<Name>.imageset,
    /// decoded from its .b64 master by build-ipa.sh).
    let imageName: String

    static let pack: [WatchFace] = [
        WatchFace(id: "gus", title: "Gus",
                  blurb: "Gus himself, centered on deep navy in a gold ring.",
                  imageName: "WatchFaceGus"),
        WatchFace(id: "shield", title: "Shield & spear",
                  blurb: "The Agent-Shield knight's shield and jousting spear.",
                  imageName: "WatchFaceShield"),
        WatchFace(id: "g", title: "Champagne G",
                  blurb: "The brushed champagne G on gunmetal — the quiet one.",
                  imageName: "WatchFaceG"),
        WatchFace(id: "dog", title: "Dog Companion",
                  blurb: "A gold paw for the crate-side company.",
                  imageName: "WatchFaceDog"),
    ]
}

/// The Settings section: gallery, tap to preview, Save to
/// Photos, and the plain-words steps to the wrist.
struct WatchFaceSection: View {
    @State private var preview: WatchFace?
    @State private var saveNote: String?
    /// The wrist display board's words (v0.92.2), carried
    /// to the Watch in the snapshot (within a minute, on
    /// the builder's refresh). The wrist can also dictate
    /// its own; a change here wins when it arrives.
    @AppStorage("gus.watch.boardName") private var boardName = ""
    @AppStorage("gus.watch.boardMessage") private var boardMessage = ""
    /// Board Song mode (v0.92.13): send the Apple
    /// Music track to the wrist as text. Off until
    /// turned on here; turning it on asks iOS for
    /// Music access, the only door iOS opens.
    @AppStorage("gus.watch.nowPlayingEnabled") private var nowPlayingEnabled = false
    @State private var nowPlayingNote: String?
    /// The display board's image (v0.92.12): the
    /// operator's photo/logo for the wrist sign's Img
    /// mode. Downscaled JPEG kept here; the snapshot
    /// builder syncs it to the Watch by revision.
    @State private var boardImageItem: PhotosPickerItem?
    @State private var boardImageNote: String?
    @State private var boardImageRevision =
        UserDefaults.standard.integer(forKey: "gus.watch.boardImageRevision")
    @State private var boardPreviewImage: UIImage?
    /// Re-entrancy guard + breadcrumb (v0.94.18):
    /// the board-image door crashed on launch three
    /// rounds running, each time a little further.
    /// Every step names itself in UserDefaults before
    /// it runs; if the app dies mid-step, the next
    /// visit says exactly where it stopped instead
    /// of another silent crash report.
    @State private var boardImageBusy = false
    /// Board type (v0.92.20, Glenn): family, size,
    /// weight for the wrist sign, synced in the
    /// snapshot (within a minute).
    @AppStorage("gus.watch.boardFontFamily") private var boardFontFamily = "default"
    @AppStorage("gus.watch.boardFontSize") private var boardFontSize = 36.0
    @AppStorage("gus.watch.boardFontWeight") private var boardFontWeight = "bold"

    var body: some View {
        Section {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(WatchFace.pack) { face in
                    Button {
                        Self.boardImageBreadcrumb("face-preview-\(face.id)")
                        preview = face
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            if let image = UIImage(named: face.imageName) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(height: 150)
                                    .clipped()
                                    .cornerRadius(18)
                            }
                            Text(face.title)
                                .font(.callout)
                                .fontWeight(.medium)
                                .foregroundColor(.primary)
                            Text(face.blurb)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
            // Inline preview (v0.96.0, Glenn: watch
            // graphic export crashed on first click).
            // The preview used to present as a .sheet
            // from this filtered List section — the
            // same presentation class that crashed the
            // board-image picker three rounds running.
            // No presentation door remains: tap a face,
            // it previews and saves right here.
            if let preview {
                WatchFacePreview(face: preview) { note in
                    saveNote = note
                }
                Button("Close preview") { self.preview = nil }
                    .font(.caption)
            }
            if let saveNote {
                Text(saveNote)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            // The communicator's display board (v0.92.2):
            // name tag and message for the wrist sign.
            TextField("Display board — name tag", text: $boardName)
            TextField("Display board — message", text: $boardMessage)
            // Display-board image (v0.92.12): a photo or
            // logo for the wrist sign's Img mode.
            // Bounded preview (v0.93.6, Glenn: logo
            // add crashed GUS): a board image stored by
            // an older build can be a full-size photo;
            // decoding it in body on every render is a
            // jetsam crash. Thumbnail-decode once via
            // BoardImageCodec, off the stored bytes.
            if let image = boardPreviewImage {
                HStack(spacing: 12) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 56, height: 56)
                        .clipped()
                        .cornerRadius(12)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Display board image")
                        Text("Shows full-screen in the Watch board's Img mode.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            // Inline picker row (v0.96.6, Glenn: still
            // crashing on tap). Every prior door
            // presented FROM this Section inside the
            // ShelfFilter-conditional List — sheet,
            // then .photosPicker modifier on the
            // Section itself. A Section is not a
            // stable presentation anchor: the filter
            // can rebuild/remove it mid-presentation.
            // The row below is its own view and the
            // PhotosPicker presents from itself, the
            // standard shape, with no modifier or
            // sheet riding the filtered list.
            BoardImagePickerRow(disabled: boardImageBusy) { item in
                boardImageItem = item
            }
            if UserDefaults.standard.data(forKey: "gus.watch.boardImageJPEG") != nil {
                Button("Remove display board image", role: .destructive) {
                    saveBoardImage(nil)
                }
            }
            Picker("Display board font", selection: $boardFontFamily) {
                Text("Default").tag("default")
                Text("Rounded").tag("rounded")
                Text("Serif").tag("serif")
                Text("Monospaced").tag("monospaced")
                Text("Iconform (GUS)").tag("iconform")
            }
            Picker("Display board size", selection: $boardFontSize) {
                Text("Small").tag(28.0)
                Text("Medium").tag(36.0)
                Text("Large").tag(44.0)
                Text("Extra large").tag(54.0)
            }
            Picker("Display board weight", selection: $boardFontWeight) {
                Text("Regular").tag("regular")
                Text("Semibold").tag("semibold")
                Text("Bold").tag("bold")
                Text("Heavy").tag("heavy")
            }
            if boardFontFamily == "iconform" {
                Text("Iconform is our squared GUS font — A-Z and 0-9; lowercase shows as uppercase.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Text(boardName.isEmpty ? "Glenn" : boardName)
                .font(boardPreviewFont)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)
                .padding(.vertical, 4)
            Toggle("Display board — show Apple Music song", isOn: $nowPlayingEnabled)
                .onChange(of: nowPlayingEnabled) { _, on in
                    guard on else { nowPlayingNote = nil; return }
                    MPMediaLibrary.requestAuthorization { status in
                        Task { @MainActor in
                            nowPlayingNote = status == .authorized
                                ? "The Watch board's Song mode shows the track as text — no artwork. Apple Music only: iOS does not share other apps' music with GUS."
                                : "Music access was not granted, so Song mode will say nothing is playing. Allow it in iPhone Settings → Privacy → Media & Apple Music."
                        }
                    }
                }
            if let nowPlayingNote {
                Text(nowPlayingNote)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            if let boardImageNote {
                Text(boardImageNote)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        } header: {
            shelfHeader("Devices & Data — watch face", "applewatch")
        } footer: {
            Text("No app can add a watch face or its complications automatically — Apple offers no such API, so Save to Photos plus the Watch app steps below are the whole route, for GUS and every face app. Apple doesn't allow true third-party watch faces — every face app ships wallpaper for Apple's Photos face, and so do we. Tap a face, save it to Photos, then on this iPhone open the Watch app → Face Gallery → Photos and pick the image. For the top and bottom complication slots, choose GUS: Talk to Gus opens GUS on your wrist, ready to talk, and GUS status shows his last reported status with its age. Tapping the time opening Calendar is Apple's Photos-face behavior.\n\nThe communicator: open GUS on the Watch and the persona fills the screen — Call records on the wrist — speak naturally, a short pause sends the recording to this iPhone to become words, and the reply speaks back sentence by sentence in the persona's own Kokoro voice from this iPhone (the Watch system voice, labeled, only if Kokoro is unavailable); tap the avatar to interrupt. Chat shows recent wrist exchanges. The mic button is push-to-talk — tap to dictate or type; during a call it becomes Mute — tap to stop listening, tap again to resume. While a voice call runs on this iPhone, opening GUS on the Watch shows live captions automatically. Swipe to switch personas. Words ride to this iPhone, pass the Shield gate with a receipt, and answer through the persona's brain here or on your core; the reply is spoken on the wrist. If you imported your own avatar, its portrait syncs to the wrist for Gus — your own file, personal-use license, to be replaced with a licensed avatar before App Store distribution. Swipe up for the display board — name tag, message, live captions, or your image full-screen; set its words and image above (they reach the wrist within a minute) or dictate the words on the Watch. Tap the board text or image for full screen; Keep showing holds it front and full-contrast (watchOS still dims on its own schedule).")
        }
        // No shared-library picker: passing the
        // shared library makes PhotosUI require
        // NSPhotoLibraryUsageDescription; the plain
        // out-of-process picker needs no
        // authorization, only the photo picked.
        .onChange(of: boardImageItem) { _, item in
            guard let item, !boardImageBusy else { return }
            boardImageBusy = true
            Self.boardImageBreadcrumb("picked-loading")
            Task {
                // Let the picker finish dismissing before
                // any work starts — nothing heavy rides
                // the presentation animation.
                try? await Task.sleep(nanoseconds: 350_000_000)
                let raw = try? await item.loadTransferable(type: Data.self)
                if let raw, raw.count > BoardImageCodec.maxRawBytes {
                    await MainActor.run {
                        boardImageNote = "That image is too large to put on the Watch (over 25 MB) — pick a smaller copy. Nothing was changed."
                        boardImageItem = nil
                        boardImageBusy = false
                        Self.boardImageBreadcrumb("done")
                    }
                    return
                }
                Self.boardImageBreadcrumb("picked-decoding")
                let jpeg: Data? = await Task.detached(priority: .userInitiated) {
                    raw.flatMap { BoardImageCodec.boardJPEG(from: $0) }
                }.value
                await MainActor.run {
                    Self.boardImageBreadcrumb("picked-saving")
                    if let jpeg {
                        saveBoardImage(jpeg)
                    } else {
                        boardImageNote = "That image couldn't be read — nothing was changed."
                    }
                    boardImageItem = nil
                    boardImageBusy = false
                    Self.boardImageBreadcrumb("done")
                }
            }
        }
        .onAppear {
            // If the last attempt never reached "done",
            // say where it stopped (v0.94.18) — a crash
            // or a cancelled picker, named either way.
            if let step = UserDefaults.standard.string(
                forKey: "gus.watch.boardImageStep"),
               step != "done" {
                boardImageNote = "The last board-image attempt stopped at: \(step). If you cancelled the picker, ignore this — otherwise that step is where it crashed, and this note is the evidence."
                Self.boardImageBreadcrumb("done")
            }
            loadBoardPreview()
        }
    }

    /// Decode the stored board image at thumbnail
    /// size only (v0.93.6). An oversized image stored
    /// by an older build is re-encoded down to wrist
    /// size once, so no later render can jetsam.
    fileprivate func loadBoardPreview() {
        guard let data = UserDefaults.standard.data(
            forKey: "gus.watch.boardImageJPEG") else {
            boardPreviewImage = nil
            return
        }
        Task.detached(priority: .userInitiated) {
            let jpeg = BoardImageCodec.boardJPEG(from: data)
            await MainActor.run {
                if let jpeg {
                    boardPreviewImage = UIImage(data: jpeg)
                    if jpeg.count < data.count {
                        saveBoardImage(jpeg)
                    }
                } else {
                    boardPreviewImage = nil
                    boardImageNote = "The saved board image couldn't be read — pick it again. Nothing else changed."
                }
            }
        }
    }
}

extension WatchFaceSection {
    static func boardImageBreadcrumb(_ step: String) {
        UserDefaults.standard.set(step, forKey: "gus.watch.boardImageStep")
    }

    /// Live preview of the board type picks, at
    /// wrist size, so the choice is made by eye.
    fileprivate var boardPreviewFont: Font {
        IconformFont.board(family: boardFontFamily,
                           size: boardFontSize,
                           weight: boardFontWeight)
    }

    /// Keep or clear the board image and sync it to
    /// the wrist at once (the builder also re-syncs on
    /// its refresh, by revision).
    fileprivate func saveBoardImage(_ jpeg: Data?) {
        if let jpeg {
            UserDefaults.standard.set(jpeg, forKey: "gus.watch.boardImageJPEG")
        } else {
            UserDefaults.standard.removeObject(forKey: "gus.watch.boardImageJPEG")
        }
        boardImageRevision += 1
        UserDefaults.standard.set(
            boardImageRevision, forKey: "gus.watch.boardImageRevision")
        WatchBridge.shared.syncBoardImage(revision: boardImageRevision, jpeg: jpeg)
        boardPreviewImage = jpeg.flatMap { UIImage(data: $0) }
        boardImageNote = jpeg == nil
            ? "Board image removed — the wrist clears it on sync."
            : "Board image saved — it reaches the wrist within a minute, in the board's Img mode."
    }
}


/// The board-image picker row (v0.96.6): its own
/// view, inline PhotosPicker presenting from
/// itself — never a modifier/sheet anchored to the
/// ShelfFilter-conditional Settings Section, the
/// presentation family that crashed on tap through
/// v0.96.6. Selection hands up to the section,
/// which owns decode/save/breadcrumbs.
struct BoardImagePickerRow: View {
    let disabled: Bool
    var onPicked: (PhotosPickerItem) -> Void
    @State private var item: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $item, matching: .images) {
            Text("Display board image — pick photo or logo")
        }
        .disabled(disabled)
        .simultaneousGesture(TapGesture().onEnded {
            WatchFaceSection.boardImageBreadcrumb("picker-open")
        })
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            onPicked(picked)
            item = nil
        }
    }
}

/// Board-image codec (v0.93.1 hardening). The old
/// path decoded the full picked photo with
/// UIImage(data:) on the main actor — a 48 MP pick
/// is a ~190 MB bitmap and a jetsam crash after
/// picking. ImageIO thumbnail decode subsamples
/// straight to wrist size, off the main actor, and
/// the raw pick is capped before any decode.
enum BoardImageCodec {
    /// 25 MB: generous for a phone photo, far below
    /// anything that can pressure memory as raw data.
    static let maxRawBytes = 25_000_000

    /// Downscale a picked photo/logo to wrist size:
    /// long edge capped at 512 px, JPEG, orientation
    /// baked in. A pick that won't decode returns
    /// nil and changes nothing.
    static func boardJPEG(from raw: Data) -> Data? {
        guard raw.count <= maxRawBytes,
              let source = CGImageSourceCreateWithData(raw as CFData, nil),
              CGImageSourceGetCount(source) > 0
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 512,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let thumb = CGImageSourceCreateThumbnailAtIndex(
            source, 0, options as CFDictionary)
        else { return nil }
        // Output cap (v0.94.11): what rides to the
        // wrist and into UserDefaults is bounded,
        // whatever the pick was. v0.94.18: step the
        // quality down before giving up — a noisy
        // pano logo still lands instead of failing.
        for quality in [0.75, 0.55, 0.35] {
            if let jpeg = UIImage(cgImage: thumb)
                .jpegData(compressionQuality: quality),
               jpeg.count <= 1_500_000 {
                return jpeg
            }
        }
        return nil
    }
}

/// Full preview with the Save to Photos door. Add-only
/// authorization: GUS can put a face in, never read the
/// library back.
extension WatchFacePreview {
    /// Bounded fresh render of a face image for Photos.
    fileprivate static func renderedFace(_ source: UIImage) -> UIImage? {
        let size = CGSize(width: 800, height: 1000)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            source.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

struct WatchFacePreview: View {
    let face: WatchFace
    var onSaved: (String) -> Void
    @State private var note: String?
    @State private var saving = false

    var body: some View {
        VStack(spacing: 12) {
            if let image = UIImage(named: face.imageName) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 260)
                    .cornerRadius(28)
            }
            Text(face.title).fontWeight(.semibold)
            Text(face.blurb)
                .font(.callout)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
            Button {
                save()
            } label: {
                Text(saving ? "Saving…" : "Save to Photos")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(saving)
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 8)
    }

    private func save() {
        // Render a fresh, downscaled copy first
        // (v0.92.19, Glenn: export crashed the app).
        // Handing Photos a catalog image directly can
        // carry a huge backing store; a rendered
        // 800x1000 copy is bounded and always has a
        // CGImage. Any failure is a note, not a crash.
        WatchFaceSection.boardImageBreadcrumb("face-save-start-\(face.id)")
        guard let source = UIImage(named: face.imageName) else {
            note = "That face image couldn't be prepared — nothing was saved."
            WatchFaceSection.boardImageBreadcrumb("done")
            return
        }
        saving = true
        Task.detached(priority: .userInitiated) {
            let rendered = WatchFacePreview.renderedFace(source)
            await MainActor.run {
                guard let image = rendered else {
                    saving = false
                    note = "That face image couldn't be prepared — nothing was saved."
                    WatchFaceSection.boardImageBreadcrumb("done")
                    return
                }
                saveRendered(image)
            }
        }
    }

    private func saveRendered(_ image: UIImage) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    saving = false
                    WatchFaceSection.boardImageBreadcrumb("done")
                    note = "Photos access was not granted, so nothing was saved. You can allow it in iOS Settings → GUS → Photos."
                    return
                }
                guard let jpeg = image.jpegData(compressionQuality: 0.92) else {
                    saving = false
                    note = "That face image couldn't be prepared — nothing was saved."
                    return
                }
                PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .photo, data: jpeg, options: nil)
                } completionHandler: { success, error in
                    DispatchQueue.main.async {
                        saving = false
                        WatchFaceSection.boardImageBreadcrumb("done")
                        if success {
                            let done = "Saved “\(face.title)” to Photos. Next: Watch app → Face Gallery → Photos → pick it."
                            note = done
                            onSaved(done)
                        } else {
                            note = "Saving failed\(error.map { ": \($0.localizedDescription)" } ?? ""). Nothing was added to Photos."
                        }
                    }
                }
            }
        }
    }
}
