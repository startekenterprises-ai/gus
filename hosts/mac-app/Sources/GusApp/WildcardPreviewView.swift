import AppKit
import SwiftUI

/// A borrowed face on its own (v0.71.0): the round crop
/// PersonaAvatarView draws for a starter, keyed by the
/// face record alone — the preview card's carousel deals
/// in faces before any starter exists. Same crop math,
/// same fallback (the app's own avatar) when a portrait
/// failed to load.
struct MacFaceAvatarView: View {
    let face: MacPersonaFace
    var side: CGFloat = 110

    var body: some View {
        Group {
            if let image = MacPersonaAvatars.image(named: face.imageName) {
                let scaled = side / face.cropSide
                Image(nsImage: image)
                    .resizable()
                    .frame(width: scaled, height: scaled)
                    .offset(
                        x: (0.5 - (face.cropOriginX + face.cropSide / 2)) * scaled,
                        y: (0.5 - (face.cropOriginY + face.cropSide / 2)) * scaled
                    )
                    .frame(width: side, height: side)
                    .clipped()
            } else {
                Image(nsImage: DesktopModel.fallbackAvatarImage
                      ?? NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: side, height: side)
            }
        }
        .clipShape(Circle())
    }
}

/// The Wildcard preview card on the Mac (v0.71.0) — the
/// Mac mirror of the iPhone's card (v0.64.0, spin
/// v0.67.0): what a roll deals, shown BEFORE any voice.
/// The rolled character is met here first, on paper: its
/// borrowed face, its name, its one-line identity, its
/// archetype and quirk, and the voice it will speak
/// with. Three doors and an exit: Meet them (the pick
/// lands on the roll and the chat is theirs), Roll again
/// (a fresh roll — the old one is already on the trail's
/// record), Keep this one (the roll is saved as a
/// created persona through MacCustomPersonaStore and
/// picked), or Not now (the card closes; the character
/// vanishes, its receipt stays).
///
/// The deal is PRESENTED like a slot machine settling,
/// as on the iPhone: the roll itself is computed
/// instantly and written to the trail exactly as the
/// dice deal it — the spin is presentation only, over
/// the already-decided result: the face cycles through
/// the roll's own gender-matched pool, fast swaps easing
/// out over ~1.25 seconds, then lands on the rolled face
/// with a small bounce and one haptic tap (the Mac's
/// trackpad performer standing in for the iPhone's
/// impact generator). The words reveal at the settle,
/// and the doors stay shut while the carousel turns.
/// Under Reduce Motion there is no carousel and no
/// bounce — the card is dealt face-up at once.
///
/// The card is presented by the persona strip, which
/// owns the consequences (the pick, the save) through
/// the two closures — this view owns only the candidate
/// roll on screen.
struct MacWildcardPreviewView: View {
    /// Meet the roll on screen: the strip adopts it into
    /// MacWildcardSession and picks it.
    var onMeet: (MacWildcardRoll) -> Void
    /// Keep the roll on screen: the strip saves it as a
    /// created persona and picks that.
    var onKeep: (MacWildcardRoll) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var roll: MacWildcardRoll
    /// The face on screen: a carousel face while the
    /// spin runs, the rolled face once it settles.
    @State private var displayFace: MacPersonaFace
    /// True while the carousel turns: the words wait for
    /// the settle and the doors stay disabled. Starts
    /// true so the card never flashes its answer before
    /// the deal begins (onAppear releases it at once
    /// under Reduce Motion, where no spin runs).
    @State private var spinning = true
    /// The settle bounce: popped to 1.14 at the landing,
    /// sprung back to 1.
    @State private var settleScale: CGFloat = 1
    @State private var spinTask: Task<Void, Never>?

    init(onMeet: @escaping (MacWildcardRoll) -> Void,
         onKeep: @escaping (MacWildcardRoll) -> Void) {
        self.onMeet = onMeet
        self.onKeep = onKeep
        // The roll happens as the card is dealt — its
        // receipt is written by the dice at the same
        // moment (MacWildcardDice.roll), so even a card
        // closed untouched leaves its record.
        let dealt = MacWildcardDice.roll()
        _roll = State(initialValue: dealt)
        _displayFace = State(initialValue: dealt.face)
    }

    /// The rolled voice's catalog name, for the card's
    /// voice line.
    private var voiceName: String {
        MacKokoroVoices.displayName(for: roll.voiceID)
    }

    /// The faces the carousel cycles: the roll's own
    /// gender-matched borrow pool — the same names the
    /// dice drew the rolled face from.
    private var facePool: [MacPersonaFace] {
        let names = roll.gender == .male
            ? MacWildcardIngredients.maleFaceNames
            : MacWildcardIngredients.femaleFaceNames
        let pool = MacWildcardFaces.choices.filter { names.contains($0.catalogName) }
        return pool.isEmpty ? [roll.face] : pool.map(\.face)
    }

    /// Run the deal's presentation over the roll already
    /// on screen. Decelerating swaps: the gap between
    /// faces grows ~16% a step from 40ms, so the cycle
    /// starts a blur and eases out over ~1.25 seconds,
    /// then the rolled face lands — bounce, one haptic
    /// tap, words revealed. Reduce Motion skips the whole
    /// performance: the rolled face, at once.
    private func startSpin() {
        spinTask?.cancel()
        settleScale = 1
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            displayFace = roll.face
            spinning = false
            return
        }
        spinning = true
        let pool = facePool
        let target = roll.face
        spinTask = Task { @MainActor in
            var gap = 0.04
            var elapsed = 0.0
            while elapsed < 1.25 {
                if Task.isCancelled { return }
                // Never sit on the same face twice in a
                // row — a stall reads as a stop.
                let next = pool.filter { $0.imageName != displayFace.imageName }
                    .randomElement() ?? target
                displayFace = next
                try? await Task.sleep(nanoseconds: UInt64(gap * 1_000_000_000))
                elapsed += gap
                gap *= 1.16
            }
            if Task.isCancelled { return }
            displayFace = target
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            settleScale = 1.14
            withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) {
                settleScale = 1.0
            }
            spinning = false
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("A new character every time — roll the dice.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                MacFaceAvatarView(face: displayFace, side: 110)
                    .scaleEffect(settleScale)
                VStack(spacing: 4) {
                    Text(roll.name)
                        .font(.title)
                        .fontWeight(.bold)
                    Text(roll.identityLine)
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                .opacity(spinning ? 0 : 1)
                VStack(spacing: 2) {
                    Text("\(roll.archetype.name) — quirk: \(roll.quirk)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Text("Voice: \(voiceName)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .opacity(spinning ? 0 : 1)
                VStack(spacing: 10) {
                    Button {
                        onMeet(roll)
                        dismiss()
                    } label: {
                        Text("Meet \(roll.name)")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        roll = MacWildcardDice.roll()
                        startSpin()
                    } label: {
                        Text("Roll again")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    Button {
                        onKeep(roll)
                        dismiss()
                    } label: {
                        Text("Keep this one")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    Button("Not now") { dismiss() }
                        .font(.callout)
                }
                .disabled(spinning)
                Text("A roll lasts for this visit only — keep this one to make them a persona of your own. Every roll is written to the Wildcard trail on this Mac, kept or not.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
        .frame(width: 440, height: 560)
        .animation(.easeIn(duration: 0.2), value: spinning)
        .onAppear { startSpin() }
        .onDisappear { spinTask?.cancel() }
    }
}
