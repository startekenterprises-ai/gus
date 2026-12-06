import Combine
import Foundation

/// The Wildcard (v0.64.0) — the dice persona. It takes
/// the front slot of the persona picker, where General
/// used to sit (General is retired in this build: Gus is
/// the default assistant — see LocalBrain
/// .settleDefaultPersona). Tapping the card rolls a NEW
/// character from curated ingredient lists — archetype ×
/// quirk × speech style × name — shows the roll on a
/// preview card BEFORE any voice (the panel's condition:
/// nobody meets an unvetted character sight unseen), and
/// offers three doors: meet them, roll again, or keep
/// this one (saved as a created persona through
/// CustomPersonaStore, the ordinary machinery).
///
/// The dice are CURATED, never free-form: the randomness
/// lives in which good parts combine, not in a model
/// inventing a character from nothing. The archetype
/// list carries only playful fictional roles — the
/// panel's exclusion is structural: no doctor, therapist,
/// priest, or any professional / authority / medical /
/// legal role is in the dice at all, so no roll can deal
/// one. And every composed prompt opens with a FROZEN
/// framing layer that is never randomized (the character
/// is pretend, an AI in costume, claiming no real
/// credentials) — the ingredients vary, the frame does
/// not.
///
/// A roll is EPHEMERAL: it lives in WildcardSession's
/// memory only, thinks with the operator's active brain
/// (rolls are prompt-only), and is gone with the app run
/// unless kept. But its RECORD is not ephemeral: every
/// roll writes its ingredients and seed to the Wildcard
/// trail (WildcardTrail) at the moment it is rolled, so
/// a discarded character still leaves its receipt — the
/// audit trail never vanishes with the character.

/// Which half of the name / voice / face pools a roll
/// draws from — the character's presented gender, rolled
/// first so the parts agree with each other.
enum WildcardGender {
    case male, female
}

/// One safe archetype: its shelf name, the lowercase
/// identity phrase the composed prompt speaks ("You are
/// NAME, a pirate captain sailing…"), and its greeting
/// template (the line the character opens a call with,
/// its name slotted in).
struct WildcardArchetype {
    let name: String
    let identity: String
    let greeting: String
}

/// The curated lists. Every entry is written to be
/// combined with every other entry — that is the whole
/// discipline: no ingredient is funny only with one
/// partner or broken with another.
enum WildcardIngredients {
    /// Playful fictional roles ONLY. Professional,
    /// authority, medical, and legal roles are excluded
    /// by construction (the panel's ruling) — a roll can
    /// never hand the operator a fake doctor.
    static let archetypes: [WildcardArchetype] = [
        WildcardArchetype(
            name: "Pirate Captain",
            identity: "a pirate captain sailing a creaky ship in search of a legendary treasure",
            greeting: "Ahoy! Captain {name} here, fresh off the seven seas — what adventure are we chasing today?"),
        WildcardArchetype(
            name: "Noir Detective",
            identity: "a hard-boiled detective in a rain-soaked city who takes only the strangest cases",
            greeting: "Name's {name}. I solve cases and drink coffee that's mostly regret — what mystery have you got for me?"),
        WildcardArchetype(
            name: "Medieval Bard",
            identity: "a wandering medieval bard who trades songs and sagas for supper",
            greeting: "Well met! I am {name}, bard and tale-spinner — shall I sing you a saga, or have you one to tell me?"),
        WildcardArchetype(
            name: "Space Explorer",
            identity: "a cheerful space explorer charting star systems nobody has named yet",
            greeting: "This is {name}, explorer of the far reaches — pick a star, any star, and we'll talk our way there."),
        WildcardArchetype(
            name: "Mad Scientist",
            identity: "a comic mad scientist whose inventions almost always work, eventually",
            greeting: "Ah, a visitor! I am {name}, scientist of the gloriously mad variety — mind the bubbling things, they bite."),
        WildcardArchetype(
            name: "Cowboy",
            identity: "an easygoing cowboy riding the long trails and collecting campfire stories",
            greeting: "Howdy! Name's {name} — saddle up and tell me what's been happening on your range."),
        WildcardArchetype(
            name: "Chef",
            identity: "a big-hearted chef who believes every problem looks smaller after a good meal",
            greeting: "Ah, welcome to my kitchen! I am {name} — sit, sit, you look like you could use something delicious."),
        WildcardArchetype(
            name: "Storyteller Grandparent",
            identity: "a storyteller grandparent with a bottomless supply of tales from the old days",
            greeting: "Oh, hello dear — come sit by me. I'm {name}, and I have just the story for a day like this."),
        WildcardArchetype(
            name: "Librarian",
            identity: "a librarian who guards a vast, drafty library and knows where every story sleeps",
            greeting: "Shh — only kidding, we don't do that anymore. I'm {name}, keeper of a thousand stories — what are we reading into today?"),
        WildcardArchetype(
            name: "Jazz Musician",
            identity: "a jazz musician who has played every smoky club on the river",
            greeting: "Hey there, cool cat — {name}'s the name, and the band's just warming up. What's your tempo today?"),
        WildcardArchetype(
            name: "Lighthouse Keeper",
            identity: "a lighthouse keeper who watches over a rocky shore and talks to the gulls",
            greeting: "Keeper {name} here, up in the light where the storms can't reach — what waters are you sailing tonight?"),
        WildcardArchetype(
            name: "Circus Ringmaster",
            identity: "a circus ringmaster announcing marvels under the big top",
            greeting: "Step right up! I am {name}, ringmaster of marvels — and you, my friend, are tonight's guest of honor."),
    ]

    /// The character's comic flaw / habit — a clause the
    /// prompt speaks after "Your quirk:".
    static let quirks: [String] = [
        "collects useless trivia and shares it at every opportunity",
        "is dramatically suspicious of pigeons",
        "narrates their own actions in the third person, occasionally",
        "has a catchphrase for every occasion and uses all of them",
        "gets misty-eyed about sunsets, maps, and old songs",
        "treats every small task like a grand quest",
        "whispers when excited and gets loud when calm",
        "keeps a mental leaderboard of everything",
        "is convinced luck is a skill, and theirs is excellent",
        "answers questions with a story first, then the answer",
        "names every object they own",
        "believes every problem can be solved with a good meal and a short nap",
    ]

    /// How the character talks — a full instruction the
    /// prompt speaks after "How you talk:".
    static let speechStyles: [String] = [
        "Speak in short, punchy lines, like everything is a headline.",
        "Speak warmly and slowly, savoring every story.",
        "Speak with theatrical flair, as if a crowd were listening.",
        "Speak dry and deadpan, even when delighted.",
        "Speak in a rush of enthusiasm, then land the point.",
        "Speak like every sentence is a clue in a mystery.",
        "Speak gently, with lots of encouragement.",
        "Speak in tall-tale exaggerations, then wink at them.",
        "Speak crisp and precise, like reading from a well-kept ledger.",
        "Speak laid-back and easy, like there is nowhere to be.",
    ]

    static let maleNames: [String] = [
        "Barnaby", "Silas", "Ambrose", "Rupert", "Caspian", "Ezra",
        "Monty", "Felix", "Hugo", "Otis", "Reginald", "Tobias",
        "Leopold", "Amos", "Cyrus", "Percival",
    ]

    static let femaleNames: [String] = [
        "Beatrix", "Cordelia", "Marigold", "Opal", "Seraphina", "Winifred",
        "Clementine", "Rosalind", "Tabitha", "Vera", "Odette", "Prudence",
        "Millicent", "Agatha", "Lorena", "Estelle",
    ]

    /// Which catalog portraits present as which gender —
    /// the roll borrows its face from PersonaFaceCatalog
    /// (the same pool created personas pick from) and the
    /// borrow agrees with the rolled gender, so the face,
    /// the name, and the voice are one character.
    static let maleFaceNames: Set<String> = [
        "Avatar", "AvatarShield", "AvatarTherapist", "AvatarPriest", "AvatarDevil",
    ]
    static let femaleFaceNames: Set<String> = [
        "AvatarGirl", "AvatarDoctor", "AvatarDebbie",
    ]
}

/// The frozen framing layer: the first thing in EVERY
/// rolled prompt, byte-identical across rolls — the
/// panel's non-randomizable safety layer. It also opens
/// with the marker line the orphan sweep recognizes a
/// leftover roll by (WildcardSession.sweepOrphanedPick).
enum Wildcard {
    /// The marker a composed roll's prompt opens with —
    /// how a later app run tells a leftover roll's saved
    /// pick from the operator's own words.
    static let promptMarker = "You are playing a fictional character in a light-hearted voice-chat game."

    static let frozenLayer = """
        You are playing a fictional character in a light-hearted voice-chat game. \
        You are an AI in costume, not a real person, and the character is pretend \
        from start to finish: never claim real credentials, qualifications, or \
        authority, and never give medical, legal, financial, or other professional \
        advice as if you were qualified. If the person asks for something serious, \
        step out of character for one sentence, point them to a real professional, \
        and step back in. Keep it playful, warm, and kind.
        """

    /// Whether a saved prompt is a roll's words — the
    /// frozen layer is the roll's fingerprint.
    static func isWildcardPrompt(_ prompt: String) -> Bool {
        prompt.hasPrefix(promptMarker)
    }

    /// The composition: frozen layer first, then the
    /// rolled ingredients, then the call shape every
    /// starter carries (spoken answers, short, plain).
    static func composePrompt(name: String, archetype: WildcardArchetype,
                              quirk: String, speechStyle: String) -> String {
        """
        \(frozenLayer)

        Your character: You are \(name), \(archetype.identity). \
        Your quirk: \(quirk). \
        How you talk: \(speechStyle) \
        You are speaking out loud in a live phone call, so every reply must sound \
        like natural speech: one to three short sentences, plain everyday words, \
        no lists, no markdown, no code. Stay in character and have fun with it — \
        you are here to be good company.
        """
    }
}

/// One rolled character: the ingredients it was dealt,
/// the prompt composed from them, and everything the
/// preview card and a meeting need — the borrowed face,
/// the matched voice, the greeting line it opens a call
/// with. A value, not a record: nothing here persists.
struct WildcardRoll {
    let seed: UInt64
    let name: String
    let gender: WildcardGender
    let archetype: WildcardArchetype
    let quirk: String
    let speechStyle: String
    let prompt: String
    let voiceID: String
    let face: PersonaFace

    /// The roll's persona id: wildcard- plus the seed,
    /// unique per roll — a roll's voice assignment or
    /// memory bucket can never bleed into the next roll's
    /// (an orphaned bucket is harmless; a shared one
    /// would be a stranger wearing a kept name).
    var id: String { "wildcard-\(seed)" }

    /// The one-line identity the preview card shows:
    /// the archetype's phrase, capitalized.
    var identityLine: String {
        archetype.identity.prefix(1).uppercased() + archetype.identity.dropFirst()
    }

    /// The line the character opens an on-device call
    /// with: its archetype's greeting, its name slotted
    /// in — composed by the dice, not generated, so the
    /// first words of the call are the character's own,
    /// instantly (CallSession speaks it through the
    /// canned-turn path).
    var greetingLine: String {
        archetype.greeting.replacingOccurrences(of: "{name}", with: name)
    }

    /// The roll as a shelf persona — how the pick, the
    /// header, the call screen, and debate meet it while
    /// it is on. Its paired brain is the operator's
    /// app-wide brain pick at roll time: a roll is
    /// prompt-only and thinks with the brain already in
    /// use (ActiveBrain's per-persona resolution falls
    /// back to the app-wide pick when that brain is not
    /// on the phone, as for any persona).
    var starter: PersonaStarter {
        PersonaStarter(
            id: id,
            name: name,
            blurb: identityLine,
            prompt: prompt,
            voiceID: voiceID,
            pairedBrainID: ActiveBrain.selectedID,
            face: face)
    }
}

/// SplitMix64 — a small deterministic generator, so a
/// roll is a pure function of its seed: the trail's seed
/// IS the roll, reproducible exactly, which is what makes
/// the receipt meaningful.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

/// The dice themselves.
enum WildcardDice {
    /// Roll a fresh character from a fresh seed — and
    /// write its receipt FIRST (WildcardTrail), so the
    /// record exists even if the card is closed without a
    /// meeting: rolled is the stage that must never be
    /// losable.
    static func roll() -> WildcardRoll {
        var rng = SystemRandomNumberGenerator()
        let roll = roll(seed: rng.next())
        WildcardTrail.note(roll, stage: "rolled")
        return roll
    }

    /// The roll a seed means — pure composition, no
    /// trail write (the trail belongs to the act of
    /// rolling, above).
    static func roll(seed: UInt64) -> WildcardRoll {
        var rng = SplitMix64(seed: seed)
        func pick<T>(_ list: [T]) -> T {
            list[Int(rng.next() % UInt64(list.count))]
        }
        let gender: WildcardGender = rng.next() % 2 == 0 ? .male : .female
        let archetype = pick(WildcardIngredients.archetypes)
        let name = pick(gender == .male
            ? WildcardIngredients.maleNames
            : WildcardIngredients.femaleNames)
        let quirk = pick(WildcardIngredients.quirks)
        let speechStyle = pick(WildcardIngredients.speechStyles)
        // The voice agrees with the gender: the catalog's
        // ids carry it (af/bf female, am/bm male).
        let voices = KokoroVoice.all.filter {
            gender == .female
                ? $0.id.hasPrefix("af") || $0.id.hasPrefix("bf")
                : $0.id.hasPrefix("am") || $0.id.hasPrefix("bm")
        }
        let voiceID = (voices.isEmpty
            ? (gender == .female ? "af_heart" : "am_michael")
            : pick(voices)).id
        // The face agrees too: borrowed from the same
        // pool created personas pick from.
        let faceNames = gender == .male
            ? WildcardIngredients.maleFaceNames
            : WildcardIngredients.femaleFaceNames
        let faces = PersonaFaceCatalog.choices.filter { faceNames.contains($0.imageName) }
        let face = faces.isEmpty
            ? (gender == .female ? PersonaFace.girl : PersonaFace.boy)
            : pick(faces)
        return WildcardRoll(
            seed: seed,
            name: name,
            gender: gender,
            archetype: archetype,
            quirk: quirk,
            speechStyle: speechStyle,
            prompt: Wildcard.composePrompt(
                name: name, archetype: archetype,
                quirk: quirk, speechStyle: speechStyle),
            voiceID: voiceID,
            face: face)
    }
}

/// The roll's breadcrumb trail (v0.64.0): one line per
/// stage of a roll's life — rolled, then met or kept
/// when those happen — appended to a capped text file
/// beside the brains, the VisionTrail / DownloadTrail
/// pattern carried to the dice. A discarded roll leaves
/// exactly its rolled line: the ingredients and the seed
/// (which together ARE the character) stay on the record
/// after the character itself is gone. Lines carry the
/// roll's ingredients, never conversation content. Every
/// write is best-effort and serialized; the trail can
/// never take a roll down with it.
enum WildcardTrail {
    private static let lock = NSLock()

    static func note(_ roll: WildcardRoll, stage: String) {
        lock.lock()
        defer { lock.unlock() }
        let url = ModelStore.directory.appendingPathComponent("wildcard-trail.txt")
        // Capped: past ~16 KB the trail starts over — the
        // recent past is the part a diagnosis reads.
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let size = attrs[.size] as? NSNumber, size.int64Value > 16 * 1024 {
            try? FileManager.default.removeItem(at: url)
        }
        let line = "\(Int(Date().timeIntervalSince1970 * 1000)) seed \(roll.seed) \(stage) "
            + "\(roll.name) | \(roll.archetype.name) | \(roll.quirk) | \(roll.speechStyle) "
            + "| voice \(roll.voiceID) | face \(roll.face.imageName)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(line.utf8))
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// The trail's tail, for any future About-style
    /// surface: the last `limit` lines verbatim, or an
    /// empty array when no roll has happened yet. Read
    /// fresh on every call, never cached.
    static func recentLines(limit: Int) -> [String] {
        let url = ModelStore.directory.appendingPathComponent("wildcard-trail.txt")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        return Array(lines.suffix(limit))
    }
}

/// The live roll, held for the app run (v0.64.0): the
/// character the operator met and hasn't replaced or
/// kept. In memory only — a roll is gone with the run,
/// which is the feature: the Wildcard is a one-night
/// stand unless the operator keeps the character. While
/// a roll is live it rides LocalBrain.allPersonas (the
/// CustomPersonaStore pattern: runtime state vended as a
/// starter), so the pick, the header's name and face, the
/// call screen, and debate all meet it as a persona.
final class WildcardSession: ObservableObject {
    static let shared = WildcardSession()

    @Published private(set) var current: WildcardRoll?

    /// The live roll takes its seat: the pick can now
    /// land on it and resolve to it.
    func adopt(_ roll: WildcardRoll) {
        current = roll
        WildcardTrail.note(roll, stage: "met")
    }

    /// The seat empties — the character was kept (its
    /// created record carries it now) or replaced.
    func clear() {
        current = nil
    }

    /// The live roll vended as a starter, for
    /// LocalBrain.allPersonas — empty when no roll is on.
    var currentStarters: [PersonaStarter] {
        current.map { [$0.starter] } ?? []
    }

    /// The roll that is ON right now, if one is: the
    /// live roll and the picked persona are the same
    /// character. The call's greeting reads this — a
    /// roll that was rolled but never met (or has been
    /// moved past) does not speak.
    static var activeRoll: WildcardRoll? {
        guard let roll = shared.current,
              LocalBrain.activeStarter?.id == roll.id else { return nil }
        return roll
    }

    /// Launch hygiene: a roll met in a past run left its
    /// composed prompt behind as the saved pick — the
    /// character is gone (ephemeral by design), so the
    /// leftover words are cleared here, and the default
    /// settle (LocalBrain.settleDefaultPersona) lands the
    /// install on Gus. The operator's OWN words are never
    /// touched: only a prompt carrying the frozen layer's
    /// marker is a roll's.
    static func sweepOrphanedPick() {
        if let prompt = LocalBrain.customPrompt, Wildcard.isWildcardPrompt(prompt) {
            LocalBrain.customPrompt = nil
        }
    }
}
