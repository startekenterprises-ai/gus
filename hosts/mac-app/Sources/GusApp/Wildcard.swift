import Combine
import Foundation

// The Wildcard on the Mac (v0.71.0) — the Mac mirror of
// the iPhone's dice persona (apps/ios/Shared/Wildcard
// .swift, v0.64.0; deal presentation v0.67.0). Through
// v0.70.x the Mac carried only the roster data the dice
// borrow from; the mechanism itself — the roll, the
// preview card, the trail — was iPhone-only. This file
// is that mechanism, mirrored under the same discipline
// as the roster (Persona.swift): the ingredient lists,
// the frozen framing layer, the composition, and the
// dice are the SAME texts and the same arithmetic as
// the iPhone's, kept in sync by a test that reads BOTH
// sources and fails when they diverge
// (test/unit/mac-wildcard.test.ts). A seed dealt on
// either device means the same character on both.
//
// The Mac surface differences, stated plainly:
//   - The pick is the saved prompt (MacPersona's store),
//     so the live roll and kept rolls resolve through
//     MacPersona.allStarters — the Mac's allPersonas.
//   - A roll thinks with whatever brain the core is
//     using: there is no per-persona brain pairing on
//     the Mac (the roster's standing omission), so the
//     starter carries no paired brain.
//   - The trail lives in the state dir this Mac's GUS
//     already keeps (~/.gus/state/wildcard-trail.txt) —
//     the Mac's equivalent of the iPhone's models-dir
//     trail, readable by the same diagnostic habits.
//   - A Mac call opens with the control plane's own
//     greeting, as it does for every persona: there is
//     no Mac-side canned-turn path, so the roll's
//     greeting line is carried as data (it is the
//     character's preview-line family) but no Mac call
//     speaks it the way the iPhone's CallSession does.
//   - "Keep this one" saves through MacCustomPersonaStore
//     below — the Mac's mirror of the iPhone's created-
//     persona store, with the same record shape and the
//     same defaults key in this app's own defaults. In
//     this build the store's only writer is the keep
//     door (the Mac has no persona editor), and there is
//     no delete door for a kept roll yet — the record,
//     its memory bucket, and its voice assignment stand
//     until one is built.

/// Which half of the name / voice / face pools a roll
/// draws from — the character's presented gender, rolled
/// first so the parts agree with each other.
enum MacWildcardGender {
    case male, female
}

/// One safe archetype: its shelf name, the lowercase
/// identity phrase the composed prompt speaks, and its
/// greeting template (the line the character opens a
/// call with, its name slotted in).
struct MacWildcardArchetype {
    let name: String
    let identity: String
    let greeting: String
}

/// The curated lists — the iPhone's WildcardIngredients,
/// mirrored entry for entry (the parity test compares
/// the two lists whole). Every entry is written to be
/// combined with every other entry — that is the whole
/// discipline: no ingredient is funny only with one
/// partner or broken with another.
enum MacWildcardIngredients {
    /// Playful fictional roles ONLY. Professional,
    /// authority, medical, and legal roles are excluded
    /// by construction (the panel's ruling) — a roll can
    /// never hand the operator a fake doctor.
    static let archetypes: [MacWildcardArchetype] = [
        MacWildcardArchetype(
            name: "Pirate Captain",
            identity: "a pirate captain sailing a creaky ship in search of a legendary treasure",
            greeting: "Ahoy! Captain {name} here, fresh off the seven seas — what adventure are we chasing today?"),
        MacWildcardArchetype(
            name: "Noir Detective",
            identity: "a hard-boiled detective in a rain-soaked city who takes only the strangest cases",
            greeting: "Name's {name}. I solve cases and drink coffee that's mostly regret — what mystery have you got for me?"),
        MacWildcardArchetype(
            name: "Medieval Bard",
            identity: "a wandering medieval bard who trades songs and sagas for supper",
            greeting: "Well met! I am {name}, bard and tale-spinner — shall I sing you a saga, or have you one to tell me?"),
        MacWildcardArchetype(
            name: "Space Explorer",
            identity: "a cheerful space explorer charting star systems nobody has named yet",
            greeting: "This is {name}, explorer of the far reaches — pick a star, any star, and we'll talk our way there."),
        MacWildcardArchetype(
            name: "Mad Scientist",
            identity: "a comic mad scientist whose inventions almost always work, eventually",
            greeting: "Ah, a visitor! I am {name}, scientist of the gloriously mad variety — mind the bubbling things, they bite."),
        MacWildcardArchetype(
            name: "Cowboy",
            identity: "an easygoing cowboy riding the long trails and collecting campfire stories",
            greeting: "Howdy! Name's {name} — saddle up and tell me what's been happening on your range."),
        MacWildcardArchetype(
            name: "Chef",
            identity: "a big-hearted chef who believes every problem looks smaller after a good meal",
            greeting: "Ah, welcome to my kitchen! I am {name} — sit, sit, you look like you could use something delicious."),
        MacWildcardArchetype(
            name: "Storyteller Grandparent",
            identity: "a storyteller grandparent with a bottomless supply of tales from the old days",
            greeting: "Oh, hello dear — come sit by me. I'm {name}, and I have just the story for a day like this."),
        MacWildcardArchetype(
            name: "Librarian",
            identity: "a librarian who guards a vast, drafty library and knows where every story sleeps",
            greeting: "Shh — only kidding, we don't do that anymore. I'm {name}, keeper of a thousand stories — what are we reading into today?"),
        MacWildcardArchetype(
            name: "Jazz Musician",
            identity: "a jazz musician who has played every smoky club on the river",
            greeting: "Hey there, cool cat — {name}'s the name, and the band's just warming up. What's your tempo today?"),
        MacWildcardArchetype(
            name: "Lighthouse Keeper",
            identity: "a lighthouse keeper who watches over a rocky shore and talks to the gulls",
            greeting: "Keeper {name} here, up in the light where the storms can't reach — what waters are you sailing tonight?"),
        MacWildcardArchetype(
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
    /// the roll borrows its face from MacWildcardFaces
    /// (the Mac's mirror of the iPhone's
    /// PersonaFaceCatalog pool) and the borrow agrees
    /// with the rolled gender, so the face, the name, and
    /// the voice are one character. The names are the
    /// iPhone catalog's — the Mac catalog below is keyed
    /// by them, so the pools read identically in both
    /// apps (the parity test pins the two together).
    static let maleFaceNames: Set<String> = [
        "Avatar", "AvatarShield", "AvatarTherapist", "AvatarPriest", "AvatarDevil",
    ]
    static let femaleFaceNames: Set<String> = [
        "AvatarGirl", "AvatarDoctor", "AvatarDebbie",
    ]
}

/// One borrowable face, keyed by the iPhone catalog's
/// image name: the Mac portrait that wears the same art
/// (byte-identical masters — see Persona.swift) framed
/// by the same crop window the iPhone's PersonaFace
/// carries (the mouth values are the iPhone call face's
/// business; the Mac's faces are strips and circles, so
/// they are not carried — the roster's standing rule).
struct MacWildcardFaceChoice {
    let catalogName: String
    let face: MacPersonaFace
}

/// The faces a roll (or a kept roll) may wear — the Mac
/// mirror of the iPhone's PersonaFaceCatalog.choices:
/// the stock pair first, then every starter's portrait,
/// in shelf order, deduped by image (Gus wears the stock
/// boy, so he contributes no second copy). No uploads: a
/// face is borrowed livery in this build, never new art.
enum MacWildcardFaces {
    static let choices: [MacWildcardFaceChoice] = [
        MacWildcardFaceChoice(
            catalogName: "Avatar",
            face: MacPersonaFace(
                imageName: "DefaultAvatar",
                cropOriginX: 0.14, cropOriginY: 0.193, cropSide: 0.72)),
        MacWildcardFaceChoice(
            catalogName: "AvatarGirl",
            face: MacPersonaFace(
                imageName: "DefaultAvatarGirl",
                cropOriginX: 0.225, cropOriginY: 0.215, cropSide: 0.55)),
        MacWildcardFaceChoice(
            catalogName: "AvatarSanta",
            face: MacPersonaFace(
                imageName: "PersonaSanta",
                cropOriginX: 0.19, cropOriginY: 0.16, cropSide: 0.68)),
        MacWildcardFaceChoice(
            catalogName: "AvatarShield",
            face: MacPersonaFace(
                imageName: "PersonaShield",
                cropOriginX: 0.16, cropOriginY: 0.05, cropSide: 0.68)),
        MacWildcardFaceChoice(
            catalogName: "AvatarDoctor",
            face: MacPersonaFace(
                imageName: "PersonaDoctor",
                cropOriginX: 0.22, cropOriginY: 0.13, cropSide: 0.60)),
        MacWildcardFaceChoice(
            catalogName: "AvatarTherapist",
            face: MacPersonaFace(
                imageName: "PersonaTherapist",
                cropOriginX: 0.185, cropOriginY: 0.11, cropSide: 0.62)),
        MacWildcardFaceChoice(
            catalogName: "AvatarPriest",
            face: MacPersonaFace(
                imageName: "PersonaPriest",
                cropOriginX: 0.175, cropOriginY: 0.10, cropSide: 0.66)),
        MacWildcardFaceChoice(
            catalogName: "AvatarDebbie",
            face: MacPersonaFace(
                imageName: "PersonaDebbie",
                cropOriginX: 0.21, cropOriginY: 0.15, cropSide: 0.58)),
        MacWildcardFaceChoice(
            catalogName: "AvatarNicole",
            face: MacPersonaFace(
                imageName: "PersonaNicole",
                cropOriginX: 0.125, cropOriginY: 0.04, cropSide: 0.70)),
        MacWildcardFaceChoice(
            catalogName: "AvatarDevil",
            face: MacPersonaFace(
                imageName: "PersonaDevil",
                cropOriginX: 0.164, cropOriginY: 0.105, cropSide: 0.66)),
    ]

    /// The stock boy — the fallback face, as on the
    /// iPhone (PersonaFace.boy's Mac portrait).
    static var boy: MacPersonaFace {
        choices.first { $0.catalogName == "Avatar" }!.face
    }

    /// The stock girl — the female fallback, as on the
    /// iPhone (PersonaFace.girl's Mac portrait).
    static var girl: MacPersonaFace {
        choices.first { $0.catalogName == "AvatarGirl" }!.face
    }

    /// The face a catalog name means; a name the catalog
    /// no longer carries falls back to the stock boy
    /// rather than a blank.
    static func face(forCatalogName name: String) -> MacPersonaFace {
        choices.first { $0.catalogName == name }?.face ?? boy
    }

    /// The face a saved record's Mac image name means —
    /// the kept store's resolution, same fallback.
    static func face(forImageName name: String) -> MacPersonaFace {
        choices.first { $0.face.imageName == name }?.face ?? boy
    }
}

/// The frozen framing layer: the first thing in EVERY
/// rolled prompt, byte-identical across rolls and across
/// apps — the panel's non-randomizable safety layer. It
/// also opens with the marker line the orphan sweep
/// recognizes a leftover roll by
/// (MacWildcardSession.sweepOrphanedPick).
enum MacWildcard {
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
    /// starter carries (spoken answers, short, plain) —
    /// the iPhone's composition, word for word.
    static func composePrompt(name: String, archetype: MacWildcardArchetype,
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
struct MacWildcardRoll {
    let seed: UInt64
    let name: String
    let gender: MacWildcardGender
    let archetype: MacWildcardArchetype
    let quirk: String
    let speechStyle: String
    let prompt: String
    let voiceID: String
    let face: MacPersonaFace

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

    /// The line the character opens a call with on the
    /// iPhone: its archetype's greeting, its name slotted
    /// in. Carried on the Mac as the character's own
    /// words (the header names why no Mac call speaks
    /// it), and the seed of its preview line's family.
    var greetingLine: String {
        archetype.greeting.replacingOccurrences(of: "{name}", with: name)
    }

    /// The roll as a shelf persona — how the pick, the
    /// strip, the Identity block, and the call meet it
    /// while it is on. Its voice is the rolled voice; its
    /// preview line is the shelf's default word for a
    /// persona with no shipped line (the iPhone's
    /// PersonaStarter.previewLine default, which a roll
    /// hits there too); it thinks with whatever brain the
    /// core is using, as every Mac persona does.
    var starter: MacPersonaStarter {
        MacPersonaStarter(
            id: id,
            name: name,
            blurb: identityLine,
            prompt: prompt,
            voiceID: voiceID,
            previewLine: "Hi, I'm \(name). This is my voice.",
            face: face)
    }
}

/// SplitMix64 — a small deterministic generator, so a
/// roll is a pure function of its seed: the trail's seed
/// IS the roll, reproducible exactly, which is what makes
/// the receipt meaningful. The iPhone's arithmetic,
/// constant for constant.
struct MacSplitMix64: RandomNumberGenerator {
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
enum MacWildcardDice {
    /// Roll a fresh character from a fresh seed — and
    /// write its receipt FIRST (MacWildcardTrail), so the
    /// record exists even if the card is closed without a
    /// meeting: rolled is the stage that must never be
    /// losable.
    static func roll() -> MacWildcardRoll {
        var rng = SystemRandomNumberGenerator()
        let roll = roll(seed: rng.next())
        MacWildcardTrail.note(roll, stage: "rolled")
        return roll
    }

    /// The roll a seed means — pure composition, no
    /// trail write (the trail belongs to the act of
    /// rolling, above).
    static func roll(seed: UInt64) -> MacWildcardRoll {
        var rng = MacSplitMix64(seed: seed)
        func pick<T>(_ list: [T]) -> T {
            list[Int(rng.next() % UInt64(list.count))]
        }
        let gender: MacWildcardGender = rng.next() % 2 == 0 ? .male : .female
        let archetype = pick(MacWildcardIngredients.archetypes)
        let name = pick(gender == .male
            ? MacWildcardIngredients.maleNames
            : MacWildcardIngredients.femaleNames)
        let quirk = pick(MacWildcardIngredients.quirks)
        let speechStyle = pick(MacWildcardIngredients.speechStyles)
        // The voice agrees with the gender: the catalog's
        // ids carry it (af/bf female, am/bm male).
        let voices = MacKokoroVoices.all.filter {
            gender == .female
                ? $0.id.hasPrefix("af") || $0.id.hasPrefix("bf")
                : $0.id.hasPrefix("am") || $0.id.hasPrefix("bm")
        }
        let voiceID = voices.isEmpty
            ? (gender == .female ? "af_heart" : "am_michael")
            : pick(voices).id
        // The face agrees too: borrowed from the same
        // pool created personas pick from, resolved
        // through the Mac's catalog mirror.
        let faceNames = gender == .male
            ? MacWildcardIngredients.maleFaceNames
            : MacWildcardIngredients.femaleFaceNames
        let faces = MacWildcardFaces.choices.filter { faceNames.contains($0.catalogName) }
        let face = faces.isEmpty
            ? (gender == .female ? MacWildcardFaces.girl : MacWildcardFaces.boy)
            : pick(faces).face
        return MacWildcardRoll(
            seed: seed,
            name: name,
            gender: gender,
            archetype: archetype,
            quirk: quirk,
            speechStyle: speechStyle,
            prompt: MacWildcard.composePrompt(
                name: name, archetype: archetype,
                quirk: quirk, speechStyle: speechStyle),
            voiceID: voiceID,
            face: face)
    }
}

/// The roll's breadcrumb trail: one line per stage of a
/// roll's life — rolled, then met or kept when those
/// happen — appended to a capped text file in the state
/// dir (~/.gus/state/wildcard-trail.txt), the Mac's
/// equivalent of the iPhone's models-dir trail. A
/// discarded roll leaves exactly its rolled line: the
/// ingredients and the seed (which together ARE the
/// character) stay on the record after the character
/// itself is gone. Lines carry the roll's ingredients,
/// never conversation content. Every write is best-effort
/// and serialized; the trail can never take a roll down
/// with it.
enum MacWildcardTrail {
    private static let lock = NSLock()

    /// The trail's home: the state dir this Mac's GUS
    /// keeps (the core's liveness beat and the desktop
    /// avatar slot live there too).
    static var fileURL: URL {
        URL(fileURLWithPath: NSHomeDirectory() + "/.gus/state/wildcard-trail.txt")
    }

    static func note(_ roll: MacWildcardRoll, stage: String) {
        lock.lock()
        defer { lock.unlock() }
        let url = fileURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true)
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
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        return Array(lines.suffix(limit))
    }
}

/// The live roll, held for the app run: the character
/// the operator met and hasn't replaced or kept. In
/// memory only — a roll is gone with the run, which is
/// the feature: the Wildcard is a one-night stand unless
/// the operator keeps the character. While a roll is
/// live it rides MacPersona.allStarters (the
/// MacCustomPersonaStore pattern: runtime state vended
/// as a starter), so the pick, the strip's name and face,
/// the Identity block, and the call all meet it as a
/// persona.
final class MacWildcardSession: ObservableObject {
    static let shared = MacWildcardSession()

    @Published private(set) var current: MacWildcardRoll?

    /// The live roll takes its seat: the pick can now
    /// land on it and resolve to it.
    func adopt(_ roll: MacWildcardRoll) {
        current = roll
        MacWildcardTrail.note(roll, stage: "met")
    }

    /// The seat empties — the character was kept (its
    /// created record carries it now) or replaced.
    func clear() {
        current = nil
    }

    /// The live roll vended as a starter, for
    /// MacPersona.allStarters — empty when no roll is on.
    var currentStarters: [MacPersonaStarter] {
        current.map { [$0.starter] } ?? []
    }

    /// The roll that is ON right now, if one is: the
    /// live roll and the picked persona are the same
    /// character.
    static var activeRoll: MacWildcardRoll? {
        guard let roll = shared.current,
              MacPersona.activeStarter(for: MacPersona.savedPrompt)?.id == roll.id
        else { return nil }
        return roll
    }

    /// Launch hygiene: a roll met in a past run left its
    /// composed prompt behind as the saved pick — the
    /// character is gone (ephemeral by design), so the
    /// leftover words are cleared here, and the Mac's
    /// pick lands on General, its no-persona state (the
    /// iPhone sweeps and then settles on Gus; the Mac
    /// never retired General, so clearing IS its settle).
    /// The operator's OWN words are never touched: only a
    /// prompt carrying the frozen layer's marker is a
    /// roll's.
    static func sweepOrphanedPick() {
        if let prompt = MacPersona.savedPrompt, MacWildcard.isWildcardPrompt(prompt) {
            MacPersona.savedPrompt = nil
        }
    }
}

/// One created persona, as saved — the iPhone's
/// CustomPersona record, same fields: the face is named,
/// not framed (the framing belongs to the portrait, and
/// the record only says which portrait it wears —
/// resolved through MacWildcardFaces every time it is
/// vended). On the Mac the name is the Mac portrait's
/// own (PersonaShield, DefaultAvatarGirl, …).
struct MacCustomPersona: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var prompt: String
    var voiceID: String
    var faceImageName: String
}

/// The created personas, kept — the Mac mirror of the
/// iPhone's CustomPersonaStore, in MacPersonaMemoryStore's
/// shape: a lock-guarded store with a published mirror
/// the strip observes, persisted as Codable JSON under
/// the same defaults key the iPhone uses, in this app's
/// own defaults. In this build the store's only writer
/// is the Wildcard's keep door — the Mac has no persona
/// editor — but a kept roll is a created persona in
/// every way that matters: the strip, the pick, the
/// voice card, and the memory page all treat it exactly
/// like a shipped starter, because it is vended as one.
final class MacCustomPersonaStore: ObservableObject {
    static let shared = MacCustomPersonaStore()

    static let defaultsKey = "gus.personas.custom"

    @Published private(set) var personas: [MacCustomPersona] = []

    private let lock = NSLock()
    private var storage: [MacCustomPersona] = []

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let decoded = try? JSONDecoder().decode([MacCustomPersona].self, from: data) {
            storage = decoded
            personas = decoded
        }
    }

    private func persist() {
        if storage.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.defaultsKey)
        } else if let data = try? JSONEncoder().encode(storage) {
            UserDefaults.standard.set(data, forKey: Self.defaultsKey)
        }
    }

    private func mutate(_ change: (inout [MacCustomPersona]) -> Void) {
        lock.lock()
        change(&storage)
        persist()
        let snapshot = storage
        lock.unlock()
        let apply = { self.personas = snapshot }
        if Thread.isMainThread {
            apply()
        } else {
            DispatchQueue.main.async(execute: apply)
        }
    }

    // MARK: - Reading

    /// Every record, in the order they were made — the
    /// order the strip shows them in.
    func all() -> [MacCustomPersona] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func record(id: String) -> MacCustomPersona? {
        all().first { $0.id == id }
    }

    /// The records as shelf cells: a created persona IS a
    /// MacPersonaStarter to every consumer — its own
    /// words, its own voice (the record's voice is its
    /// base; MacPersonaVoiceAssignment overlays it exactly
    /// as it overlays a shipped voice), and the borrowed
    /// face resolved from the catalog mirror. Its preview
    /// line is the shelf's default word, as on the iPhone.
    var starters: [MacPersonaStarter] {
        all().map { record in
            MacPersonaStarter(
                id: record.id,
                name: record.name,
                blurb: "Your own persona.",
                prompt: record.prompt,
                voiceID: record.voiceID,
                previewLine: "Hi, I'm \(record.name). This is my voice.",
                face: MacWildcardFaces.face(forImageName: record.faceImageName))
        }
    }

    // MARK: - Writing

    /// Create a persona. The id is minted here — custom-
    /// plus a UUID, the iPhone's shape — so a created
    /// persona's memory bucket and voice assignment can
    /// never collide with a shipped id or with each other.
    /// Name and words are stored trimmed: identity is a
    /// text match against the stored pick
    /// (MacPersona.activeStarter), and the pick's own
    /// store trims on read — a record kept untrimmed would
    /// never match its own pick.
    @discardableResult
    func create(name: String, prompt: String, voiceID: String,
                faceImageName: String) -> MacCustomPersona {
        let record = MacCustomPersona(
            id: "custom-" + UUID().uuidString.lowercased(),
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines),
            voiceID: voiceID,
            faceImageName: faceImageName)
        mutate { $0.append(record) }
        return record
    }

    /// Save an edit to a created persona, in place — the
    /// id (and with it the memory bucket and the voice
    /// assignment) survives the edit untouched. Words are
    /// trimmed on the way in, for the same match reason
    /// as create. (No Mac surface calls this yet — the
    /// store carries the iPhone's full write shape so a
    /// future editor lands on a finished store.)
    func update(_ record: MacCustomPersona) {
        var record = record
        record.name = record.name.trimmingCharacters(in: .whitespacesAndNewlines)
        record.prompt = record.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        mutate {
            guard let index = $0.firstIndex(where: { $0.id == record.id }) else { return }
            $0[index] = record
        }
    }

    /// Delete a created persona — and what was ITS OWN
    /// goes with it: its memory bucket is forgotten and
    /// its voice assignment cleared, so no orphaned state
    /// outlives the persona it belonged to. (No Mac
    /// surface calls this yet — see update.)
    func delete(id: String) {
        mutate { $0.removeAll { $0.id == id } }
        MacPersonaMemoryStore.shared.removeAll(for: id)
        MacPersonaVoiceAssignment.setVoiceID(nil, forPersona: id)
    }
}
