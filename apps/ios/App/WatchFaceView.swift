import Photos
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
        WatchFace(id: "g", title: "Didone G",
                  blurb: "The gold G on navy — the quiet one.",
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

    var body: some View {
        Section {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                ForEach(WatchFace.pack) { face in
                    Button {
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
            if let saveNote {
                Text(saveNote)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            // The communicator's display board (v0.92.2):
            // name tag and message for the wrist sign.
            TextField("Display board — name tag", text: $boardName)
            TextField("Display board — message", text: $boardMessage)
        } header: {
            Text("Watch face")
        } footer: {
            Text("Apple doesn't allow true third-party watch faces — every face app ships wallpaper for Apple's Photos face, and so do we. Tap a face, save it to Photos, then on this iPhone open the Watch app → Face Gallery → Photos and pick the image. For the top and bottom complication slots, choose GUS: Talk to Gus opens GUS on your wrist, ready to talk, and GUS status shows his last reported status with its age. Tapping the time opening Calendar is Apple's Photos-face behavior.\n\nThe communicator: open GUS on the Watch and the persona fills the screen — Call records on the wrist — speak naturally, a short pause sends the recording to this iPhone to become words, and the reply speaks back sentence by sentence in the persona's own Kokoro voice from this iPhone (the Watch system voice, labeled, only if Kokoro is unavailable); tap the avatar to interrupt. Chat shows recent wrist exchanges, Mic takes one utterance. Swipe to switch personas. Words ride to this iPhone, pass the Shield gate with a receipt, and answer through the persona's brain here or on your core; the reply is spoken on the wrist. If you imported your own avatar, its portrait syncs to the wrist for Gus — your own file, personal-use license, to be replaced with a licensed avatar before App Store distribution. Swipe up for the display board — name tag, message, or live captions; set its words above (they reach the wrist within a minute) or dictate them on the Watch.")
        }
        .sheet(item: $preview) { face in
            WatchFacePreview(face: face) { note in
                saveNote = note
            }
        }
    }
}

/// Full preview with the Save to Photos door. Add-only
/// authorization: GUS can put a face in, never read the
/// library back.
struct WatchFacePreview: View {
    let face: WatchFace
    var onSaved: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var note: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if let image = UIImage(named: face.imageName) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .cornerRadius(28)
                        .padding(.horizontal, 40)
                }
                Text(face.blurb)
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                Button {
                    save()
                } label: {
                    Text(saving ? "Saving…" : "Save to Photos")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(saving)
                .padding(.horizontal)
                if let note {
                    Text(note)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                }
                Spacer()
            }
            .padding(.top)
            .navigationTitle(face.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func save() {
        guard let image = UIImage(named: face.imageName) else {
            note = "That face image is missing from the app — nothing was saved."
            return
        }
        saving = true
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    saving = false
                    note = "Photos access was not granted, so nothing was saved. You can allow it in iOS Settings → GUS → Photos."
                    return
                }
                PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAsset(from: image)
                } completionHandler: { success, error in
                    DispatchQueue.main.async {
                        saving = false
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
