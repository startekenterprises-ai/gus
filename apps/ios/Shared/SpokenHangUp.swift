import Foundation

/// The spoken hang-up (v0.91.5) — the on-device mirror of
/// the voice channel's end-call speech act
/// (packages/channels/voice/src/phrases.ts). A pin test
/// keeps the two phrase lists identical.
///
/// Exact match after normalization only — never fuzzy,
/// never keyword-spotted inside a longer sentence: a TV
/// in the room is real, and "…so then he said hang up
/// and…" must not end anyone's call. Bare "bye" /
/// "goodbye" are deliberately absent: people and TVs say
/// them to each other within earshot, so a farewell must
/// address Gus by name; only explicit hang-up phrasing
/// counts without the name.
///
/// This is the polite End Call, distinct from the kill
/// phrase ("GUS stop"): hanging up trips no switch and
/// cancels no job.
enum SpokenHangUp {
    /// Normalized forms, verbatim from phrases.ts.
    static let phrases: [String] = [
        "hang up",
        "gus hang up",
        "hang up gus",
        "end call",
        "end the call",
        "gus end the call",
        "goodbye gus",
        "bye gus",
        "thats all gus",
        "that s all gus",
        "talk later gus",
    ]

    /// Whether this settled transcript is exactly a
    /// hang-up phrase. Normalization matches phrases.ts:
    /// lowercase, punctuation to spaces, collapse runs.
    static func isHangUp(_ text: String) -> Bool {
        phrases.contains(normalized(text))
    }

    /// Whether the phrase addresses Gus by name. Dog
    /// Companion sessions run unattended beside a crate
    /// with a TV nearby, so there only a Gus-addressed
    /// farewell ends the session — a bare "hang up" from
    /// the television is room sound, logged and met with
    /// silence like every other room sound.
    static func isAddressedHangUp(_ text: String) -> Bool {
        let n = normalized(text)
        return phrases.contains(n) && n.contains("gus")
    }

    static func normalized(_ text: String) -> String {
        let lowered = text.lowercased()
        let spaced = lowered.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) {
                return Character(scalar)
            }
            return " "
        }
        return String(spaced)
            .split(separator: " ")
            .joined(separator: " ")
    }
}
