import SwiftUI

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
    @State private var roll: WildcardRoll

    init(onMeet: @escaping (WildcardRoll) -> Void,
         onKeep: @escaping (WildcardRoll) -> Void) {
        self.onMeet = onMeet
        self.onKeep = onKeep
        // The roll happens as the card is dealt — its
        // receipt is written by the dice at the same
        // moment (WildcardDice.roll), so even a card
        // closed untouched leaves its record.
        _roll = State(initialValue: WildcardDice.roll())
    }

    /// The rolled voice's catalog name, for the card's
    /// voice line.
    private var voiceName: String {
        KokoroVoice.all.first { $0.id == roll.voiceID }?.displayName ?? roll.voiceID
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("A new character every time — roll the dice.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                PersonaAvatarView(face: roll.face, side: 110)
                VStack(spacing: 4) {
                    Text(roll.name)
                        .font(.title)
                        .fontWeight(.bold)
                    Text(roll.identityLine)
                        .font(.callout)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                }
                VStack(spacing: 2) {
                    Text("\(roll.archetype.name) — quirk: \(roll.quirk)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                    Text("Voice: \(voiceName)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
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
                Text("A roll lasts for this visit only — keep this one to make them a persona of your own. Every roll is written to the Wildcard trail on this iPhone, kept or not.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding(24)
        }
    }
}
