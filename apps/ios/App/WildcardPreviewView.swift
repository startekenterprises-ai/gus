import SwiftUI
import UIKit

/// The Wildcard preview card (v0.64.0): what a roll
/// deals, shown BEFORE any voice — the panel's condition
/// for the dice persona. The rolled character is met
/// here first, on paper: its borrowed face, its name,
/// its one-line identity, its archetype and quirk, and
/// the voice it will speak with. Three doors and an
/// exit: Meet them (the pick lands on the roll and the
/// chat is theirs), Roll again (a fresh roll — the old
/// one is already on the trail's record), Keep this one
/// (the roll is saved as a created persona through the
/// ordinary machinery and picked), or Not now (the card
/// closes; the character vanishes, its receipt stays).
///
/// v0.67.0: the deal is PRESENTED like a slot machine
/// settling. The roll itself is still computed instantly
/// and written to the trail exactly as before — the spin
/// is presentation only, over the already-decided result:
/// the face cycles through the roll's own gender-matched
/// pool, fast swaps easing out over ~1.25 seconds, then
/// lands on the rolled face with a small bounce and one
/// light haptic tap. The words (name, identity, quirk,
/// voice) reveal at the settle, and the doors stay shut
/// while the carousel turns. Under Reduce Motion there
/// is no carousel and no bounce — the card is dealt
/// face-up at once, exactly as v0.64.0 dealt it.
///
/// The card is presented by the persona picker, which
/// owns the consequences (the pick, the save) through
/// the two closures — this view owns only the candidate
/// roll on screen.
struct WildcardPreviewView: View {
    /// Meet the roll on screen: the picker adopts it
    /// into WildcardSession and picks it.
    var onMeet: (WildcardRoll) -> Void
    /// Keep the roll on screen: the picker saves it as a
    /// created persona and picks that.
    var onKeep: (WildcardRoll) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var roll: WildcardRoll
    /// The face on screen: a carousel face while the
    /// spin runs, the rolled face once it settles.
    @State private var displayFace: PersonaFace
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

    init(onMeet: @escaping (WildcardRoll) -> Void,
         onKeep: @escaping (WildcardRoll) -> Void) {
        self.onMeet = onMeet
        self.onKeep = onKeep
        // The roll happens as the card is dealt — its
        // receipt is written by the dice at the same
        // moment (WildcardDice.roll), so even a card
        // closed untouched leaves its record.
        let dealt = WildcardDice.roll()
        _roll = State(initialValue: dealt)
        _displayFace = State(initialValue: dealt.face)
    }

    /// The rolled voice's catalog name, for the card's
    /// voice line.
    private var voiceName: String {
        KokoroVoice.all.first { $0.id == roll.voiceID }?.displayName ?? roll.voiceID
    }

    /// The faces the carousel cycles: the roll's own
    /// gender-matched borrow pool — the same names the
    /// dice drew the rolled face from.
    private var facePool: [PersonaFace] {
        let names = roll.gender == .male
            ? WildcardIngredients.maleFaceNames
            : WildcardIngredients.femaleFaceNames
        let pool = PersonaFaceCatalog.choices.filter { names.contains($0.imageName) }
        return pool.isEmpty ? [roll.face] : pool
    }

    /// Run the deal's presentation over the roll already
    /// on screen. Decelerating swaps: the gap between
    /// faces grows ~16% a step from 40ms, so the cycle
    /// starts a blur and eases out over ~1.25 seconds,
    /// then the rolled face lands — bounce, one light
    /// haptic, words revealed. Reduce Motion skips the
    /// whole performance: the rolled face, at once.
    private func startSpin() {
        spinTask?.cancel()
        settleScale = 1
        guard !reduceMotion else {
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
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
                PersonaAvatarView(face: displayFace, side: 110)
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
                        roll = WildcardDice.roll()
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
                Text("A roll lasts for this visit only — keep this one to make them a persona of your own. Every roll is written to the Wildcard trail on this iPhone, kept or not.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
        .animation(.easeIn(duration: 0.2), value: spinning)
        .onAppear { startSpin() }
        .onDisappear { spinTask?.cancel() }
    }
}
