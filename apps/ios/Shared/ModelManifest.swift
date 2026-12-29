import Foundation

// On-device model delivery (v0.15.0 chunk 2, R4 M1).
//
// Model weights are NEVER in git and never in the app bundle
// (the push path is text-only, and 2.8 GB of weights has no
// business in either). The repo carries the manifest of record
// (apps/ios/Models/manifest.json: pinned HTTPS URL + sha256 +
// byte size per file); this file embeds the entries the APP
// itself downloads and verifies. test/unit/ios-ondevice-models
// .test.ts keeps the two in sync — edit the manifest first,
// then this file, and the suite will say if they drift.
//
// Two delivery classes, named honestly:
//   - downloads: fetched by ModelLibrary (ModelDownloader.swift)
//     into Application Support, sha256-verified before use.
//     Nine entries. Since v0.90.8 the SIMPLE lineup is
//     the Basics cards (see basicsEntries): Everyday —
//     the vision brain (v0.48.0), a PAIR entry whose model
//     file travels with a vision projector file (see
//     ProjectorFile), now the required entry and the
//     first-launch download because it chats AND sees —
//     Smarter vision and Smarter uncensored vision (the
//     8B seeing brains, v0.92.11), and Smartest. The older brains
//     (the text-only Standard and Smarter, Most open
//     Smarter, the Open brain) stay downloadable and
//     usable under Advanced — nothing already downloaded
//     stops working; they are simply out of the simple
//     lineup. Any of them may sit on disk at once;
//     ActiveBrain (below) says which one loads.
//   - sdkManaged: the Kokoro CoreML assets are fetched and
//     hash-verified by the pinned FluidAudio SDK against its
//     own pinned manifest (KokoroTTS.swift). They are listed
//     in manifest.json for the record; the app does not
//     re-download what the SDK already verifies.

/// The vision projector half of a PAIR entry (v0.48.0): a
/// vision brain is two files — the language model and the
/// mmproj that turns pixels into tokens the model can read.
/// The pair downloads together, verifies together, and the
/// entry counts as present only when BOTH files are on disk
/// at their pinned sizes (ModelStore.isPresent). Only the
/// curated vision entry carries one; brain SEARCH never
/// pairs (a searched repo's mmproj still only earns the
/// Vision badge in the search results — see BrainSearch).
struct ProjectorFile: Equatable {
    let fileName: String
    let url: URL
    let bytes: Int64
    let sha256: String
}

struct ModelDownloadEntry: Equatable {
    let id: String
    let fileName: String
    let url: URL
    let bytes: Int64
    /// The sha256 the download is verified against before
    /// use. Curated entries always carry one (the manifest
    /// pins it). A custom entry (BrainSearch.swift) carries
    /// the repo-published hash when Hugging Face has one —
    /// and nil when the repo publishes none, in which case
    /// verification is by size alone and the entry's own
    /// description says so (v0.38.0).
    let sha256: String?
    /// The name a person sees in the library and the setup
    /// prompt — plain words, never a repo name or a file name.
    let plainName: String
    /// One honest line about this brain's character, in the
    /// same plain words. Describes; never moralizes.
    let plainDescription: String
    /// The ACTUAL model this entry is (v0.58.0, Glenn's
    /// ask): the plain name stays the headline, and this
    /// small-print line under it names the real model and
    /// its quant, so a person picking a brain — or later
    /// swapping which model fills a role — sees what they
    /// actually have. Curated entries always carry one. A
    /// custom entry (BrainSearch.swift) carries none — its
    /// name already says what it is — and the card renders
    /// this line only when it is non-empty.
    let modelLabel: String
    /// The vision projector this entry pairs with (v0.48.0),
    /// or nil for an ordinary single-file brain. The
    /// default lives on the explicit initializer's last
    /// parameter (below), so every existing construction
    /// site (the manifest entries above, the custom-brain
    /// builder in BrainSearch.swift) reads unchanged.
    let projector: ProjectorFile?

    /// Written out rather than left to the synthesized
    /// memberwise initializer (v0.48.1): the Xcode 26.2
    /// toolchain refused the `projector:` argument through
    /// the memberwise door — "extra argument 'projector'
    /// in call" at the vision entry was the one error in
    /// the v0.48.0 archive. The default sits on the LAST
    /// parameter, so the sites that omit it (the three
    /// text brains, the projector leg's own dressing in
    /// projectorLegEntry(), the custom-brain builder) read
    /// exactly as they did. (v0.58.0: modelLabel joins the
    /// defaulted parameters, ahead of projector — every
    /// site that omits it, the custom-brain builder above
    /// all, reads unchanged and carries no label.)
    init(id: String, fileName: String, url: URL, bytes: Int64,
         sha256: String?, plainName: String, plainDescription: String,
         modelLabel: String = "",
         projector: ProjectorFile? = nil) {
        self.id = id
        self.fileName = fileName
        self.url = url
        self.bytes = bytes
        self.sha256 = sha256
        self.plainName = plainName
        self.plainDescription = plainDescription
        self.modelLabel = modelLabel
        self.projector = projector
    }

    /// The size as a person would say it ("2.5 GB"). For a
    /// pair entry this is the COMBINED size — the download
    /// the person is actually agreeing to is both files.
    var sizeText: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }

    /// Model + projector combined (just the model for a
    /// single-file entry). The BrainFit gate judges a pair
    /// by this number: the two files load together, so the
    /// cap that keeps one brain from crowding the phone's
    /// memory must see them together too.
    var totalBytes: Int64 { bytes + (projector?.bytes ?? 0) }

    /// Vision-capable (v0.92.10): an entry sees photos
    /// exactly when it carries a projector pair — Everyday
    /// vision, both Smarter vision brains, and the smaller
    /// uncensored vision brain today. Every
    /// photo/Watching gate asks THIS, never a hard-coded
    /// entry id, so a seeing brain in use looks with its
    /// own pair.
    var canSeePhotos: Bool { projector != nil }

    /// Suffix marking a pair's projector leg in the
    /// download machinery (ModelLibrary keys its tasks,
    /// records, and per-leg states by leg id: the entry's
    /// own id for the model leg, id + this suffix for the
    /// projector leg).
    static let projectorLegSuffix = "#mmproj"

    /// This entry's projector-leg id (meaningful only when
    /// projector != nil).
    var projectorLegID: String { id + Self.projectorLegSuffix }

    /// The projector file dressed as a download entry of
    /// its own, so ModelLibrary's existing per-file
    /// machinery (background task, verify-before-use,
    /// launch reconciliation) carries the second leg
    /// unchanged. Nil for a single-file entry.
    func projectorLegEntry() -> ModelDownloadEntry? {
        guard let projector else { return nil }
        return ModelDownloadEntry(
            id: projectorLegID,
            fileName: projector.fileName,
            url: projector.url,
            bytes: projector.bytes,
            sha256: projector.sha256,
            plainName: plainName,
            plainDescription: plainDescription)
    }
}

enum GUSModelManifest {
    /// The on-device brain: Qwen3-4B-Instruct-2507 at Q4_K_M
    /// (Apache-2.0; unsloth's GGUF of Qwen's official weights).
    /// A 4B-class model is the largest that RUNS WELL on a Pro
    /// Max (spec: RAM and thermals bind, not the store cap).
    /// Non-thinking instruct build: voice wants direct spoken
    /// answers, not visible reasoning.
    static let brain = ModelDownloadEntry(
        id: "brain-qwen3-4b-instruct-2507-q4km",
        fileName: "Qwen3-4B-Instruct-2507-Q4_K_M.gguf",
        url: URL(string: "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen3-4B-Instruct-2507-Q4_K_M.gguf")!,
        bytes: 2_497_281_120,
        sha256: "3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597",
        plainName: "Standard",
        plainDescription: "Text only. Older standard brain, kept under Advanced for anyone who has it.",
        modelLabel: "Qwen3 4B Instruct 2507 — Q4_K_M"
    )

    /// The first ALTERNATIVE brain (v0.15.4): huihui-ai's
    /// abliterated Qwen3-4B-Instruct-2507 — the same base
    /// model with its refusal direction removed
    /// ("uncensored-style") — in mradermacher's GGUF
    /// conversion, at the same Q4_K_M. It exists because the
    /// library's point is CHOICE of character (Glenn,
    /// 2026-11-20: an uncensored model is one example flavor
    /// an operator may want on their own phone). Pins
    /// verified against the Hugging Face API (siblings/lfs)
    /// on 2026-11-20. Wired as a real library choice in
    /// v0.21.0 — downloadable, deletable, selectable.
    static let brainAbliterated = ModelDownloadEntry(
        id: "brain-qwen3-4b-instruct-2507-abliterated-q4km",
        fileName: "Huihui-Qwen3-4B-Instruct-2507-abliterated.Q4_K_M.gguf",
        url: URL(string: "https://huggingface.co/mradermacher/Huihui-Qwen3-4B-Instruct-2507-abliterated-GGUF/resolve/main/Huihui-Qwen3-4B-Instruct-2507-abliterated.Q4_K_M.gguf")!,
        bytes: 2_497_281_312,
        sha256: "b1324e2f1bd2e0610d591f54f93e38d90b187f69d1f215f4cace349eade678d7",
        plainName: "Open brain",
        plainDescription: "The milder of the two uncensored brains — the standard brain with its built-in refusals removed.",
        modelLabel: "Qwen3 4B Instruct 2507, abliterated — Q4_K_M"
    )

    /// The second alternative (v0.21.0): HauhauCS's
    /// "Aggressive" uncensored build of the same
    /// Qwen3-4B-Instruct-2507, at the same Q4_K_M — the
    /// least filtered of the standard-size brains. Pins verified against
    /// the Hugging Face repo itself (tree API: the Q4_K_M
    /// file's LFS oid IS its sha256, and its LFS size) on
    /// 2026-11-27 — repo HauhauCS/Qwen3-4B-2507-Instruct-
    /// Uncensored-HauhauCS-Aggressive, Apache-2.0.
    static let brainAggressive = ModelDownloadEntry(
        id: "brain-qwen3-4b-instruct-2507-hauhaucs-aggressive-q4km",
        fileName: "Qwen3-4B-2507-Instruct-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf",
        url: URL(string: "https://huggingface.co/HauhauCS/Qwen3-4B-2507-Instruct-Uncensored-HauhauCS-Aggressive/resolve/main/Qwen3-4B-2507-Instruct-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf")!,
        bytes: 2_497_278_912,
        sha256: "6615b7b5184931e4df9c6d0ae9cd29ca9319b73908d4423283d4cc401a12a1cd",
        plainName: "Most open (text only)",
        plainDescription: "The uncensored text-only one — tuned to almost never refuse. Cannot see photos; kept under Advanced.",
        modelLabel: "Qwen3 4B Instruct 2507, uncensored (HauhauCS Aggressive) — Q4_K_M"
    )

    /// The vision brain (v0.48.0): Qwen2.5-VL-3B-Instruct
    /// at Q4_K_M, in the llama.cpp project's own GGUF
    /// conversion (ggml-org) — the same project's pins the
    /// runtime already trusts — paired with its Q8_0 vision
    /// projector. Pins verified against the Hugging Face
    /// tree API (each file's LFS oid is its sha256, its LFS
    /// size the byte count) on 2026-11-28. Combined
    /// 2,774,658,784 bytes: inside the 40%-of-RAM BrainFit
    /// cap on an 8 GB phone, outside it on a 6 GB one — the
    /// fit gate in the library is what keeps the offer off
    /// phones the pair cannot fit. Photo turns reach it
    /// through the isolated vision engine (VisionEngine
    /// .swift); as a text brain it loads through the
    /// ordinary text path like the other three.
    static let brainVisionLegacy = ModelDownloadEntry(
        id: "brain-qwen25-vl-3b-instruct-q4km",
        fileName: "Qwen2.5-VL-3B-Instruct-Q4_K_M.gguf",
        url: URL(string: "https://huggingface.co/ggml-org/Qwen2.5-VL-3B-Instruct-GGUF/resolve/main/Qwen2.5-VL-3B-Instruct-Q4_K_M.gguf")!,
        bytes: 1_929_901_056,
        sha256: "d02fe9b69ad8cadbbd228e387667af66612c44bed29ffc8eb1e7caf9ac486c12",
        plainName: "Everyday vision — older (3B)",
        plainDescription: "The older everyday brain, kept for existing downloads. The new Everyday vision is smaller and faster; this one can be deleted once the new one is downloaded.",
        modelLabel: "Qwen2.5-VL 3B Instruct — Q4_K_M",
        projector: ProjectorFile(
            fileName: "mmproj-Qwen2.5-VL-3B-Instruct-Q8_0.gguf",
            url: URL(string: "https://huggingface.co/ggml-org/Qwen2.5-VL-3B-Instruct-GGUF/resolve/main/mmproj-Qwen2.5-VL-3B-Instruct-Q8_0.gguf")!,
            bytes: 844_757_728,
            sha256: "980c9b2f78c04e6cff93d277ada09e768394f112d75db3b4e9dea8a69f9fb904")
    )


    /// Uncensored vision — smaller, faster (the Basics
    /// "Smarter uncensored vision" card in v0.92.10;
    /// demoted to Advanced in v0.92.11 when the 8B pair
    /// below took the slot — same stable id, so existing
    /// downloads and persona assignments keep resolving):
    /// huihui-ai's abliterated Qwen3-VL-4B-
    /// Instruct — refusal direction removed, vision kept —
    /// in mradermacher's GGUF conversion at Q4_K_M, paired
    /// with its Q8_0 projector. It replaced the text-only
    /// Most open card in Basics for one build; that brain
    /// (brainAggressive) stays downloadable under Advanced.
    /// Pins read from the Hugging Face API (siblings/lfs
    /// sha256 + size) on 2026-12-14: model 2,497,282,496
    /// bytes, projector 453,974,624, combined 2,951,257,120
    /// — inside the 40%-of-RAM BrainFit cap on an 8 GB
    /// phone. Architecture is qwen3vl (HF gguf metadata);
    /// the pinned llama.cpp b10068 (LLM.swift 3.0.3) is far
    /// past b6907, where llama.cpp added Qwen3-VL support,
    /// and its mtmd API is the same door Everyday uses.
    /// On-device load is Glenn's field-test gate, not
    /// claimed here. Apache-2.0.
    static let brainUncensoredVision = ModelDownloadEntry(
        id: "brain-qwen3-vl-4b-instruct-abliterated-q4km",
        fileName: "Huihui-Qwen3-VL-4B-Instruct-abliterated.Q4_K_M.gguf",
        url: URL(string: "https://huggingface.co/mradermacher/Huihui-Qwen3-VL-4B-Instruct-abliterated-GGUF/resolve/main/Huihui-Qwen3-VL-4B-Instruct-abliterated.Q4_K_M.gguf")!,
        bytes: 2_497_282_496,
        sha256: "20d58872549c13f5476622d2385027e1b346298558822eca8aa33cb8846d5765",
        plainName: "Smarter uncensored vision",
        plainDescription: "Uncensored brain — almost never refuses, chats and sees photos. Requires download.",
        modelLabel: "Qwen3-VL 4B Instruct, abliterated — Q4_K_M",
        projector: ProjectorFile(
            fileName: "Huihui-Qwen3-VL-4B-Instruct-abliterated.mmproj-Q8_0.gguf",
            url: URL(string: "https://huggingface.co/mradermacher/Huihui-Qwen3-VL-4B-Instruct-abliterated-GGUF/resolve/main/Huihui-Qwen3-VL-4B-Instruct-abliterated.mmproj-Q8_0.gguf")!,
            bytes: 453_974_624,
            sha256: "cd4503cef5b48c55da5f04edd06e88f3c10344129f19bd9ebffdab32d0590a02")
    )

    /// Smarter vision (v0.92.11): Qwen3-VL-8B-Instruct
    /// in mradermacher's i1 GGUF conversion at IQ3_M,
    /// paired with its Q8_0 projector. This replaces the
    /// 5.5 GB Qwen2.5-VL-7B card the iPhone could not
    /// offer (that model stays the Mac's Smarter vision
    /// through Ollama — local-models.ts; honest per-
    /// platform copy). IQ3_M is the fit gate's choice,
    /// not a preference: lower precision is what squeezes
    /// an 8B pair to 4,648,911,808 bytes combined, under
    /// the 40%-of-RAM BrainFit cap on a 12 GB phone
    /// (4,800,000,000) — the same class as Smartest.
    /// On an 8 GB phone (cap ~3.2 GB) the gate refuses
    /// the offer in plain words, exactly as it does for
    /// Smartest. Pins verified against Hugging Face on
    /// 2026-12-14. Architecture qwen3vl; pinned llama.cpp
    /// b10068 is past b6907 (Qwen3-VL support) — on-device
    /// load is Glenn's field-test gate, not claimed here.
    /// Apache-2.0.
    static let brainSmarterVisionBigger = ModelDownloadEntry(
        id: "brain-qwen3-vl-8b-instruct-iq3m",
        fileName: "Qwen3-VL-8B-Instruct.i1-IQ3_M.gguf",
        url: URL(string: "https://huggingface.co/mradermacher/Qwen3-VL-8B-Instruct-i1-GGUF/resolve/main/Qwen3-VL-8B-Instruct.i1-IQ3_M.gguf")!,
        bytes: 3_896_621_984,
        sha256: "c44e15b3bd896afe54f8e61d6269da39ac2767c5896c8fc1b1cd7cde47f70c3c",
        plainName: "Smarter vision — bigger (8B)",
        plainDescription: "Bigger 8B brain — chats and sees, thinks harder. Squeezed to fit, so less precise; slower, warmer, best on 12 GB phones. Not recommended for most people. Requires download.",
        modelLabel: "Qwen3-VL 8B Instruct — IQ3_M",
        projector: ProjectorFile(
            fileName: "Qwen3-VL-8B-Instruct.mmproj-Q8_0.gguf",
            url: URL(string: "https://huggingface.co/mradermacher/Qwen3-VL-8B-Instruct-GGUF/resolve/main/Qwen3-VL-8B-Instruct.mmproj-Q8_0.gguf")!,
            bytes: 752_289_824,
            sha256: "7e848608a42de7e514803662b922f3835ce4191cde2709af1a2882d682c67718")
    )

    /// Smarter uncensored vision (v0.92.11, Glenn's label):
    /// huihui-ai's abliterated Qwen3-VL-8B-Instruct —
    /// refusal direction removed, vision kept — in
    /// mradermacher's i1 GGUF conversion at IQ3_M, paired
    /// with its Q8_0 projector. It takes the Basics slot
    /// from the 4B pair above, which stays downloadable
    /// under Advanced by its stable id. Combined
    /// 4,648,912,544 bytes: under the BrainFit cap on a
    /// 12 GB phone, refused in plain words on smaller
    /// phones, same as Smarter vision. Pins verified
    /// against Hugging Face on 2026-12-14; architecture
    /// qwen3vl, llama.cpp b10068 past b6907 — on-device
    /// load is Glenn's field-test gate. Apache-2.0.
    static let brainSmarterUncensoredVisionBigger = ModelDownloadEntry(
        id: "brain-qwen3-vl-8b-instruct-abliterated-iq3m",
        fileName: "Huihui-Qwen3-VL-8B-Instruct-abliterated.i1-IQ3_M.gguf",
        url: URL(string: "https://huggingface.co/mradermacher/Huihui-Qwen3-VL-8B-Instruct-abliterated-i1-GGUF/resolve/main/Huihui-Qwen3-VL-8B-Instruct-abliterated.i1-IQ3_M.gguf")!,
        bytes: 3_896_622_368,
        sha256: "393db40086e0b3b5802586c9bf93c92500590bbd1c58d387674c8be8dd532891",
        plainName: "Smarter uncensored vision — bigger (8B)",
        plainDescription: "Uncensored bigger 8B brain — almost never refuses, chats and sees. Squeezed to fit; slower, warmer, best on 12 GB phones. Not recommended for most people.",
        modelLabel: "Qwen3-VL 8B Instruct, abliterated — IQ3_M",
        projector: ProjectorFile(
            fileName: "Huihui-Qwen3-VL-8B-Instruct-abliterated.mmproj-Q8_0.gguf",
            url: URL(string: "https://huggingface.co/mradermacher/Huihui-Qwen3-VL-8B-Instruct-abliterated-GGUF/resolve/main/Huihui-Qwen3-VL-8B-Instruct-abliterated.mmproj-Q8_0.gguf")!,
            bytes: 752_290_176,
            sha256: "8083b2ccf0351ce673fca1dd5667ad1fd49861c72dccebb16f3dd32aa6c42fb6")
    )

    /// The smarter-tier brain (v0.53.0, roadmap item 30):
    /// Meta Llama 3.1 8B Instruct — the same brain SerenAI
    /// runs — in bartowski's GGUF conversion, at Q4_K_S.
    /// The quant is the fit gate's choice, not a preference:
    /// Q4_K_M is 4,920,739,232 bytes, OVER the 40%-of-RAM
    /// BrainFit cap on a 12 GB phone (cap 4,800,000,000),
    /// while Q4_K_S is 4,692,673,952 bytes and fits with
    /// ~107 MB to spare; on smaller phones the tier is not
    /// offered at all (the picker's fit line). Pins verified
    /// against the Hugging Face LFS pointer files (the oid
    /// is the sha256, the size the byte count) on 2026-12-03.
    /// License is Meta's Llama 3.1 Community License, not
    /// Apache — the manifest records it.
    static let brainSmarterBigger = ModelDownloadEntry(
        id: "brain-llama-31-8b-instruct-q4ks",
        fileName: "Meta-Llama-3.1-8B-Instruct-Q4_K_S.gguf",
        url: URL(string: "https://huggingface.co/bartowski/Meta-Llama-3.1-8B-Instruct-GGUF/resolve/main/Meta-Llama-3.1-8B-Instruct-Q4_K_S.gguf")!,
        bytes: 4_692_673_952,
        sha256: "7b04439ae150b98bb52c219bcbbd6838d0e8d796d5295560d7d9c1f3fa836578",
        plainName: "Smartest — bigger (8B, text only)",
        plainDescription: "The larger 8B text brain — thinks harder, slower and warmer, best on 12 GB phones. Text only, cannot see photos. Not recommended for most people.",
        modelLabel: "Llama 3.1 8B Instruct — Q4_K_S"
    )

    /// The most-open smarter brain (v0.58.0): the Smarter
    /// brain's uncensored twin — Meta Llama 3.1 8B Instruct
    /// with its refusal direction removed (abliterated),
    /// mlabonne's canonical abliteration of the same base
    /// model the Smarter brain runs, in mradermacher's
    /// GGUF conversion, at the same Q4_K_S. It exists for
    /// the same reason the Open brain does — choice of
    /// character — one size up, and it is the Devil's
    /// shipped brain from this build on: his pairing was
    /// the standard-size Most open brain through v0.57.0,
    /// and the least filtered of the LARGER brains is the
    /// one that argues the tempting side. The fit gate
    /// treats it exactly as it treats Smarter — there is
    /// no special case anywhere: at 4,692,669,632 bytes it
    /// is slightly SMALLER than Smarter's 4,692,673,952,
    /// so it fits wherever Smarter fits and is offered on
    /// exactly the same phones. Pins read from Hugging
    /// Face's own file records on 2026-12-04 — the byte
    /// size and the sha256 each confirmed in two places.
    /// License is Meta's Llama 3.1 Community License, not
    /// Apache — the manifest records it, like Smarter's.
    static let brainMostOpenSmarter = ModelDownloadEntry(
        id: "brain-llama-31-8b-instruct-abliterated-q4ks",
        fileName: "Meta-Llama-3.1-8B-Instruct-abliterated.Q4_K_S.gguf",
        url: URL(string: "https://huggingface.co/mradermacher/Meta-Llama-3.1-8B-Instruct-abliterated-GGUF/resolve/main/Meta-Llama-3.1-8B-Instruct-abliterated.Q4_K_S.gguf")!,
        bytes: 4_692_669_632,
        sha256: "3099c080610574ce930829fa7b5f8c8aa9386f512aa6f5d8b45ee80d3dc2848c",
        plainName: "Most open, larger (text only)",
        plainDescription: "The uncensored one at the larger 8B size — almost never refuses; slower and warmer, best on 12 GB phones. Text only. Not recommended for most people.",
        modelLabel: "Llama 3.1 8B Instruct, abliterated — Q4_K_S"
    )


    /// Everyday vision (v0.93.0 streamline): Qwen3-VL-2B-
    /// Instruct Q4_K_M + Q8_0 projector, official Qwen GGUF,
    /// Apache-2.0 — replacing Qwen2.5-VL-3B, whose research
    /// (non-commercial) license cannot ship in a paid app.
    /// Combined 1,552,463,168 bytes. Pins verified against
    /// the Hugging Face API 2026-12-17. On-device load and
    /// chat quality are the field-test gate.
    static let brainVision = ModelDownloadEntry(
        id: "brain-qwen3-vl-2b-instruct-q4km",
        fileName: "Qwen3VL-2B-Instruct-Q4_K_M.gguf",
        url: URL(string: "https://huggingface.co/Qwen/Qwen3-VL-2B-Instruct-GGUF/resolve/main/Qwen3VL-2B-Instruct-Q4_K_M.gguf")!,
        bytes: 1_107_409_952,
        sha256: "089d75c52f4b7ffc56ba998ffc50aae89fcafc755f9e7208aacca281dca6c2ae",
        plainName: "Everyday vision",
        plainDescription: "The everyday brain — fast, chats with you and can see photos, right here on this iPhone.",
        modelLabel: "Qwen3-VL 2B Instruct — Q4_K_M",
        projector: ProjectorFile(
            fileName: "mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen3-VL-2B-Instruct-GGUF/resolve/main/mmproj-Qwen3VL-2B-Instruct-Q8_0.gguf")!,
            bytes: 445_053_216,
            sha256: "f9a68fabba69c3b81e153367b2c7521030b0fa8bb0de400c9599c8e6725f9c82")
    )

    /// Smarter vision (v0.93.0): Qwen3-VL-4B-Instruct
    /// Q4_K_M + Q8_0 projector, official Qwen GGUF,
    /// Apache-2.0. Combined 2,951,255,968 bytes — fits the
    /// BrainFit cap on 8 GB phones, unlike the 8B pair it
    /// replaces in Basics (kept in Advanced as bigger).
    /// Pins verified against Hugging Face 2026-12-17.
    static let brainSmarterVision = ModelDownloadEntry(
        id: "brain-qwen3-vl-4b-instruct-q4km",
        fileName: "Qwen3VL-4B-Instruct-Q4_K_M.gguf",
        url: URL(string: "https://huggingface.co/Qwen/Qwen3-VL-4B-Instruct-GGUF/resolve/main/Qwen3VL-4B-Instruct-Q4_K_M.gguf")!,
        bytes: 2_497_281_664,
        sha256: "66358cb18bb6b3b1b6675aa412c7a88ef01d228f481184d13668e5201c730a0a",
        plainName: "Smarter vision",
        plainDescription: "Bigger brain — chats and sees photos, thinks harder than Everyday. Requires download.",
        modelLabel: "Qwen3-VL 4B Instruct — Q4_K_M",
        projector: ProjectorFile(
            fileName: "mmproj-Qwen3VL-4B-Instruct-Q8_0.gguf",
            url: URL(string: "https://huggingface.co/Qwen/Qwen3-VL-4B-Instruct-GGUF/resolve/main/mmproj-Qwen3VL-4B-Instruct-Q8_0.gguf")!,
            bytes: 453_974_304,
            sha256: "30ba2c7dd3127a4561b6cba9d13d0f711c91bdb38742e2f56d73c8cb596bd06d")
    )

    /// Smartest (v0.93.0): Qwen3-4B-Instruct-2507 at
    /// Q5_K_M (unsloth GGUF, Apache-2.0), 2,889,514,080
    /// bytes. Same class as Smarter vision with no
    /// projector eating memory and higher precision —
    /// copy says so honestly. The Llama 8B it replaces
    /// stays in Advanced as bigger. Pins verified
    /// against Hugging Face 2026-12-17.
    static let brainSmarter = ModelDownloadEntry(
        id: "brain-qwen3-4b-instruct-2507-q5km",
        fileName: "Qwen3-4B-Instruct-2507-Q5_K_M.gguf",
        url: URL(string: "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/Qwen3-4B-Instruct-2507-Q5_K_M.gguf")!,
        bytes: 2_889_514_080,
        sha256: "5bde5e9d883622acb02bf77fe7dcbc56a8b9a9ad4be78a72ca23a532658b4ecb",
        plainName: "Smartest (text only)",
        plainDescription: "All its memory goes to thinking — text only, cannot see photos. Requires download.",
        modelLabel: "Qwen3 4B Instruct 2507 — Q5_K_M"
    )

    /// Medical knowledge (v0.93.0, Advanced only):
    /// MedGemma 1.5 4B-it Q4_K_M + Q8_0 projector
    /// (mradermacher GGUF), combined 3,081,272,512 bytes.
    /// The Doctor persona's optional specialist brain —
    /// a second opinion, never a diagnosis. License is
    /// Google's Health AI Developer Foundations terms
    /// (not Apache): commercial use permitted with the
    /// Notice and use restrictions shown in Settings
    /// credits; keep this entry removable. Pins verified
    /// against Hugging Face 2026-12-17; on-device load
    /// is the field-test gate.
    static let brainMedGemma = ModelDownloadEntry(
        id: "brain-medgemma-15-4b-it-q4km",
        fileName: "medgemma-1.5-4b-it.Q4_K_M.gguf",
        url: URL(string: "https://huggingface.co/mradermacher/medgemma-1.5-4b-it-GGUF/resolve/main/medgemma-1.5-4b-it.Q4_K_M.gguf")!,
        bytes: 2_489_894_624,
        sha256: "ee5121f1b6ffda000f65bcf14b86a653f1beae2438663381f61980e3cf639454",
        plainName: "Medical knowledge (Doctor)",
        plainDescription: "Medical knowledge for the Doctor persona — general information and a second opinion only, not a doctor and not a diagnosis. Chats and sees photos. Requires download.",
        modelLabel: "MedGemma 1.5 4B-it — Q4_K_M",
        projector: ProjectorFile(
            fileName: "medgemma-1.5-4b-it.mmproj-Q8_0.gguf",
            url: URL(string: "https://huggingface.co/mradermacher/medgemma-1.5-4b-it-GGUF/resolve/main/medgemma-1.5-4b-it.mmproj-Q8_0.gguf")!,
            bytes: 591_377_888,
            sha256: "51b3afea721c89e03e83abe7e80a536271016554aaf853ed5c587230c4dc0cf0")
    )

    /// Manifest order is also ActiveBrain's fallback
    /// order (v0.90.8): the Basics brains first — Everyday,
    /// Smarter vision, Smarter uncensored vision, Smartest
    /// — then the older brains, so a phone holding several
    /// resolves to the simple lineup before any legacy entry.
    static let downloads: [ModelDownloadEntry] = [brainVision, brainSmarterVision, brainUncensoredVision, brainSmarter, brainVisionLegacy, brainSmarterVisionBigger, brainSmarterUncensoredVisionBigger, brainSmarterBigger, brainMostOpenSmarter, brainMedGemma, brain, brainAggressive, brainAbliterated]

    /// The Basics cards (v0.90.8): the ONE simple model
    /// surface, in the order a person meets them —
    /// Everyday (chats and sees; the shipped default),
    /// Smarter vision and Smarter uncensored vision (the
    /// 8B seeing brains, downloadable on iPhone since
    /// v0.92.11 where the phone's memory can hold them),
    /// and Smartest (text only). The cards ARE the
    /// manifest entries, not a layer over them, so card,
    /// download records, and ActiveBrain can never
    /// disagree.
    static let basicsEntries: [ModelDownloadEntry] = [brainVision, brainSmarterVision, brainUncensoredVision]

    // MARK: Device-tier lineup (v0.94.4)

    /// Glenn 2026-12-18: "the models seem a bit weak
    /// and perhaps we can move up a notch for iPhone
    /// Pro Max's to use the 4b models as the standards
    /// and 7 billion for smarter." His earlier guard
    /// stands: 7B is the soft limit for bigger, nothing
    /// over 8 GB shown, heavy brains stay Advanced and
    /// not-recommended so nobody earns a bad review
    /// from a hot, slow phone.
    ///
    /// Tier is read off physical memory, not model
    /// name: the 12 GB class (Pro Max) reports well
    /// above the 8 GB class, and 10.5 GB separates
    /// them with room on both sides. On the high tier
    /// the 4B vision pair IS Everyday; the 2B leaves
    /// Basics (still downloaded/kept, still in Manage
    /// brains). There is no verified 7B iPhone entry
    /// in this manifest yet — no invented URLs, sizes,
    /// or licenses — so Smarter on the high tier is
    /// the 4B Q5 Smartest plus the Advanced 8B pair
    /// under its not-recommended framing, and the
    /// Basics copy says the 7B is still to come.
    static func isHighMemoryTier(
        physicalMemory: UInt64) -> Bool {
        physicalMemory >= 10_500_000_000
    }

    static var isHighMemoryTierOnThisDevice: Bool {
        isHighMemoryTier(
            physicalMemory:
                ProcessInfo.processInfo.physicalMemory)
    }

    /// The Everyday brain for this tier: 4B vision on
    /// Pro Max-class memory, 2B vision elsewhere.
    static func everydayEntry(
        physicalMemory: UInt64) -> ModelDownloadEntry {
        isHighMemoryTier(physicalMemory: physicalMemory)
            ? brainSmarterVision : brainVision
    }

    static var everydayEntryOnThisDevice:
        ModelDownloadEntry {
        everydayEntry(
            physicalMemory:
                ProcessInfo.processInfo.physicalMemory)
    }

    static func basicsEntries(
        physicalMemory: UInt64) -> [ModelDownloadEntry] {
        isHighMemoryTier(physicalMemory: physicalMemory)
            ? [brainSmarterVision, brainSmarterVisionBigger,
               brainUncensoredVision]
            : basicsEntries
    }

    static var basicsEntriesOnThisDevice:
        [ModelDownloadEntry] {
        basicsEntries(
            physicalMemory:
                ProcessInfo.processInfo.physicalMemory)
    }

    /// Tier-aware plain name: the 4B vision pair is
    /// "Smarter vision" on smaller phones and
    /// "Everyday vision" where it is the standard.
    static func displayName(
        for entry: ModelDownloadEntry,
        physicalMemory: UInt64) -> String {
        if entry.id == brainSmarterVision.id,
           isHighMemoryTier(
               physicalMemory: physicalMemory) {
            return "Everyday vision"
        }
        if entry.id == brainVision.id,
           isHighMemoryTier(
               physicalMemory: physicalMemory) {
            return "Everyday vision — smaller (2B)"
        }
        // v0.94.20: on the high tier the bigger 8B
        // seeing brain IS the Smarter slot (three
        // recommended, all vision — Glenn).
        if entry.id == brainSmarterVisionBigger.id,
           isHighMemoryTier(
               physicalMemory: physicalMemory) {
            return "Smarter vision"
        }
        return entry.plainName
    }

    static func displayNameOnThisDevice(
        for entry: ModelDownloadEntry) -> String {
        displayName(
            for: entry,
            physicalMemory:
                ProcessInfo.processInfo.physicalMemory)
    }

    static func displayDescription(
        for entry: ModelDownloadEntry,
        physicalMemory: UInt64) -> String {
        if entry.id == brainSmarterVision.id,
           isHighMemoryTier(
               physicalMemory: physicalMemory) {
            return "The everyday brain on this iPhone — the bigger 4B, chats and sees photos, right here on the phone. This phone has the memory for it."
        }
        if entry.id == brainSmarterVisionBigger.id,
           isHighMemoryTier(
               physicalMemory: physicalMemory) {
            return "The smarter seeing brain on this iPhone — bigger 8B, thinks harder, slower and warmer. Requires download."
        }
        return entry.plainDescription
    }

    /// The Advanced list (v0.90.8): every older curated
    /// brain, still downloadable and usable — the smaller
    /// uncensored vision brain first (it still sees), then
    /// the text-only brains — for anyone who already has
    /// one, and for techies. Manage brains shows these
    /// under "Advanced — download other models", above
    /// the Hugging Face search that can pull any GGUF.
    static let advancedEntries: [ModelDownloadEntry] = [brainSmarter, brainVisionLegacy, brainSmarterVisionBigger, brainSmarterUncensoredVisionBigger, brainSmarterBigger, brainMostOpenSmarter, brainMedGemma, brain, brainAggressive, brainAbliterated]

    // The Mac's Smarter vision is a different model —
    // Qwen2.5-VL-7B through Ollama (qwen2.5vl:7b, ~5.5 GB
    // pair, pins unverified) — recorded in manifest.json's
    // lineup.smarterVision and local-models.ts. It was the
    // iPhone's not-offered card through v0.92.10; the 8B
    // IQ3_M pair above is the iPhone's Smarter vision now.
    // Same plain name, honest per-platform small print.

    static func entry(id: String) -> ModelDownloadEntry? {
        // The curated manifest first; a custom brain the
        // person found through search (v0.38.0) resolves
        // through the same door, so every holder of an id —
        // the library, the download delegate, ActiveBrain —
        // sees one library, not two.
        // A pair's projector leg (v0.48.0) resolves to the
        // projector dressed as an entry, so the download
        // delegate and launch reconciliation — which only
        // ever hold a task's id string — can carry the
        // second file through the same per-file path.
        let curatedOrLeg = downloads.first(where: { $0.id == id })
            ?? downloads.first(where: { $0.projectorLegID == id })?.projectorLegEntry()
        return curatedOrLeg ?? CustomBrainStore.shared.entry(id: id)
    }
}

/// One persona's own brain (v0.57.0): the operator may give
/// any persona any brain (the Personas tab's brain card),
/// and the assignment persists per persona, keyed by the
/// starter's stable id — the brain mirror of
/// PersonaVoiceAssignment (KokoroTTS.swift). The store
/// holds ONLY the id string: the weights live once on disk
/// (ModelStore) and every persona pointing at the same
/// brain shares the one file. Absent an assignment, the
/// starter's shipped default is the persona's brain
/// (PersonaStarter.assignedBrainID) — this store only ever
/// holds the operator's own overrides, so a future build's
/// rebalanced defaults still reach everyone who never
/// overrode them. A stored id that no longer names a
/// manifest entry reads as no assignment, never as a brain
/// the library doesn't have.
enum PersonaBrainAssignment {
    private static func key(forPersona id: String) -> String {
        "gus.brain.persona.\(id)"
    }

    static func brainID(forPersona id: String) -> String? {
        let raw = UserDefaults.standard.string(forKey: key(forPersona: id)) ?? ""
        return GUSModelManifest.entry(id: raw) != nil ? raw : nil
    }

    static func setBrainID(_ brainID: String?, forPersona id: String) {
        if let brainID, GUSModelManifest.entry(id: brainID) != nil {
            UserDefaults.standard.set(brainID, forKey: key(forPersona: id))
        } else {
            UserDefaults.standard.removeObject(forKey: key(forPersona: id))
        }
    }
}

/// Whether Chat's header names the brain under a
/// persona's name (v0.62.0): the muted line under the
/// face — the brain in use and its actual model — so
/// which brain a persona is thinking with stops being
/// something the operator has to remember. The toggle
/// lives in the persona's brain card (PersonaPickerView)
/// and defaults ON: the store holds only an explicit
/// OFF, so a persona the operator never touched shows
/// its line. A display preference, not an assignment —
/// it is deliberately NOT one of PersonaAssignmentRestore's
/// three families (voice, brain, answer style), the way
/// the stock-avatar pick isn't either. A nil persona id
/// (the unsettled no-pick state, a hand-edited prompt)
/// has no card and no store: its line shows, as it does
/// for every persona never toggled off.
enum PersonaBrainLine {
    private static func key(forPersona id: String) -> String {
        "gus.brainline.persona.\(id)"
    }

    static func showsLine(forPersona id: String?) -> Bool {
        guard let id else { return true }
        return UserDefaults.standard.object(forKey: key(forPersona: id)) as? Bool ?? true
    }

    static func setShowsLine(_ on: Bool, forPersona id: String) {
        if on {
            UserDefaults.standard.removeObject(forKey: key(forPersona: id))
        } else {
            UserDefaults.standard.set(false, forKey: key(forPersona: id))
        }
    }
}

/// Which brain the call and the chat load (v0.21.0). The
/// person's pick persists as a manifest id; RESOLUTION is
/// presence-aware, so the answer is always a brain that is
/// actually on the phone: the pick if it is downloaded, else
/// the standard brain if it is, else the first downloaded
/// entry in manifest order, else nil (no brain at all — the
/// first-launch setup prompt's cue). Deleting the picked
/// brain therefore falls back on its own, with no stale
/// pointer to clean up, and an install that has never picked
/// resolves exactly as it did before the library existed:
/// the standard brain.
enum ActiveBrain {
    static let defaultsKey = "gus.brain.activeID"

    /// Temporary Vision borrow (v0.86.0): accepting
    /// the Watching offer switches the SESSION to the
    /// Vision brain without touching any saved pick
    /// or assignment — resolution answers Vision
    /// while this stands, and the call's end clears
    /// it, restoring exactly what was there before.
    /// Memory only; never persisted.
    static var temporaryVisionOverride = false

    /// Brains that failed to LOAD this launch (v0.94.21,
    /// Glenn's demo field report: intermittent crashes,
    /// restarting sometimes worked). Presence on disk is
    /// not loadability — an 8B pair beside avatar, watch
    /// and voice can fail under memory pressure while a
    /// smaller downloaded brain loads fine. A failed id
    /// is skipped by resolution for the rest of the
    /// launch only; nothing persisted, no assignment or
    /// pick is ever rewritten, and the next launch tries
    /// the saved brain again first.
    static var sessionFailedIDs: Set<String> = []

    static func noteLoadFailure(_ entry: ModelDownloadEntry) {
        sessionFailedIDs.insert(entry.id)
    }

    /// Transient memory pressure must not poison a
    /// brain for the whole launch (v0.100.32): the
    /// loader retries once with failures cleared
    /// after other holders release theirs.
    static func clearSessionFailures() {
        sessionFailedIDs.removeAll()
    }

    private static func usable(_ entry: ModelDownloadEntry) -> Bool {
        ModelStore.isPresent(entry) && !sessionFailedIDs.contains(entry.id)
    }

    /// The best seeing brain actually on this phone
    /// (v0.94.21): tier Everyday first, then the 2B,
    /// then the recommended lineup, then any downloaded
    /// pair. The Vision borrow used to know only the 2B
    /// brainVision — on a Pro Max holding the 4B Everyday
    /// and no 2B, the borrow silently resolved nowhere.
    static func bestVisionEntry() -> ModelDownloadEntry? {
        let ordered = [GUSModelManifest.everydayEntryOnThisDevice,
                       GUSModelManifest.brainVision]
            + GUSModelManifest.basicsEntriesOnThisDevice
            + GUSModelManifest.downloads
        var seen = Set<String>()
        for entry in ordered where entry.canSeePhotos && usable(entry) {
            if seen.insert(entry.id).inserted { return entry }
        }
        return nil
    }

    /// Every downloaded brain worth trying, best first
    /// (v0.94.21): the persona's own, the saved pick,
    /// tier Everyday, the 2B, the recommended lineup,
    /// then manifest order, then custom brains. The
    /// loader walks this list until one loads; a brain
    /// that is missing or unloadable never dead-ends a
    /// call, chat, or watch reply while another brain
    /// is on the phone.
    static func fallbackCandidates(
        forPersonaID personaID: String?) -> [ModelDownloadEntry] {
        var ordered: [ModelDownloadEntry] = []
        if temporaryVisionOverride, let vision = bestVisionEntry() {
            ordered.append(vision)
        }
        if let personaID,
           let starter = LocalBrain.starter(id: personaID),
           let entry = GUSModelManifest.entry(id: starter.assignedBrainID) {
            ordered.append(entry)
        }
        if let id = selectedID, let picked = GUSModelManifest.entry(id: id) {
            ordered.append(picked)
        }
        ordered.append(GUSModelManifest.everydayEntryOnThisDevice)
        ordered.append(GUSModelManifest.brainVision)
        ordered += GUSModelManifest.basicsEntriesOnThisDevice
        ordered += GUSModelManifest.downloads
        ordered += CustomBrainStore.shared.entries
        var seen = Set<String>()
        return ordered.filter { usable($0) && seen.insert($0.id).inserted }
    }

    /// The brain the operator MEANT (persona assignment
    /// or saved pick), downloaded or not — the receipt
    /// names it when a fallback stands in.
    static func intendedEntry(
        forPersonaID personaID: String?) -> ModelDownloadEntry? {
        if let personaID,
           let starter = LocalBrain.starter(id: personaID),
           let entry = GUSModelManifest.entry(id: starter.assignedBrainID) {
            return entry
        }
        if let id = selectedID { return GUSModelManifest.entry(id: id) }
        return GUSModelManifest.everydayEntryOnThisDevice
    }

    static var selectedID: String? {
        get { UserDefaults.standard.string(forKey: defaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    static func select(_ entry: ModelDownloadEntry) {
        selectedID = entry.id
    }

    static func resolved() -> ModelDownloadEntry? {
        if let id = selectedID,
           let picked = GUSModelManifest.entry(id: id),
           usable(picked) {
            return picked
        }
        // v0.90.8 migration: with no pick saved, the
        // Everyday vision brain is the default when it is on the
        // phone; a phone holding only an older brain
        // keeps resolving to it below — nobody is forced
        // into a download by the lineup change, and a
        // saved pick above still wins exactly as before.
        // v0.94.4: on Pro Max-class memory the 4B
        // Everyday wins when downloaded; a phone
        // holding only the 2B keeps resolving to it —
        // nobody is forced into a new download.
        let tierEveryday =
            GUSModelManifest.everydayEntryOnThisDevice
        if usable(tierEveryday) {
            return tierEveryday
        }
        if usable(GUSModelManifest.brainVision) {
            return GUSModelManifest.brainVision
        }
        // v0.93.0 migration: a phone holding only the
        // older Everyday keeps resolving to it until the
        // new Everyday is downloaded.
        if usable(GUSModelManifest.brainVisionLegacy) {
            return GUSModelManifest.brainVisionLegacy
        }
        if usable(GUSModelManifest.brain) {
            return GUSModelManifest.brain
        }
        if let curated = GUSModelManifest.downloads.first(where: { usable($0) }) {
            return curated
        }
        // Last resort (v0.38.0): a custom brain the person
        // found through search, when no curated brain is on
        // the phone at all — its presence is a real brain,
        // and the setup prompt must not claim otherwise.
        return CustomBrainStore.shared.entries.first(where: { usable($0) })
    }

    /// The brain a PERSONA runs on (v0.57.0): the persona's
    /// own brain — the operator's assignment when one is
    /// saved, else the brain the persona ships with
    /// (PersonaStarter.assignedBrainID) — when that entry
    /// is on the phone; else the app-wide resolution above,
    /// unchanged. A persona whose brain isn't downloaded
    /// falls back; resolution NEVER downloads (the picker
    /// offers the download, and the fallback is said out
    /// loud where it matters — the debate header note). A
    /// nil persona id (no persona picked — the unsettled
    /// state, a hand-edited prompt) resolves exactly as
    /// resolved() always has, as does an id the shelf
    /// doesn't carry.
    static func resolved(forPersonaID personaID: String?) -> ModelDownloadEntry? {
        if temporaryVisionOverride, let vision = bestVisionEntry() {
            return vision
        }
        if let personaID,
           let starter = LocalBrain.starter(id: personaID),
           let entry = GUSModelManifest.entry(id: starter.assignedBrainID),
           usable(entry) {
            return entry
        }
        return resolved()
    }

    /// ONE brain truth (v0.100.13, Glenn field: picker
    /// said Everyday checked, bottom bar said Smarter —
    /// same 4B, two names, two resolutions). Every
    /// surface reads these three and labels them the
    /// same words: Running now (loaded in memory),
    /// Next turn (this persona's pick), Default
    /// (app-wide fallback). Display name is ALWAYS the
    /// tier-aware one — plainName never reaches a screen.
    static func displayName(_ entry: ModelDownloadEntry?) -> String {
        entry.map { GUSModelManifest.displayNameOnThisDevice(for: $0) }
            ?? "none downloaded"
    }
    static func nextTurnEntry() -> ModelDownloadEntry? {
        resolved(forPersonaID: LocalBrain.activeStarter?.id)
    }
    static func defaultEntry() -> ModelDownloadEntry? { resolved() }
    static func runningNowEntry() -> ModelDownloadEntry? {
        if let id = LocalBrain.loadedEntryID,
           let entry = GUSModelManifest.entry(id: id) { return entry }
        return nextTurnEntry()
    }
    /// "Running now: Everyday vision" plus, only when
    /// they differ, " · Next turn: Smarter vision".
    static var runningNowLine: String {
        let running = displayName(runningNowEntry())
        let next = nextTurnEntry()
        if let next, next.id != runningNowEntry()?.id {
            return "Running now: \(running) · Next turn: \(displayName(next))"
        }
        return "Running now: \(running)"
    }

    /// Any brain at all on this phone — the first-launch
    /// prompt shows exactly when this is false.
    static var anyPresent: Bool {
        // Presence, not loadability: a phone whose brains
        // all failed this launch still HAS brains — the
        // setup prompt must not claim otherwise.
        GUSModelManifest.downloads.contains(where: ModelStore.isPresent)
            || CustomBrainStore.shared.entries.contains(where: ModelStore.isPresent)
    }
}

/// Where downloaded models live: Application Support/GUSModels.
/// Application Support (not Caches — iOS may purge Caches under
/// storage pressure, and a 2.5 GB brain should not vanish
/// silently; not Documents — these are not user documents).
enum ModelStore {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var dir = base.appendingPathComponent("GUSModels", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Re-downloadable, so keep multi-GB brains out of
        // iCloud backup — but Application Support is never
        // purgeable, so they stay until the person deletes
        // them (v0.92.10, Glenn: downloads once, persists).
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    /// Adopt model files left in purgeable/legacy spots
    /// (Caches, Documents, tmp) by older builds or an
    /// interrupted landing: move any file whose name and
    /// pinned size match a manifest entry into Application
    /// Support, so an update rediscovers it instead of
    /// asking for a multi-GB redownload (v0.92.10).
    static func adoptLegacyDownloads() {
        let fm = FileManager.default
        let legacyBases = [
            fm.urls(for: .cachesDirectory, in: .userDomainMask).first,
            fm.urls(for: .documentDirectory, in: .userDomainMask).first,
            fm.temporaryDirectory,
        ].compactMap { $0 }
        for entry in GUSModelManifest.downloads {
            var legs = [(entry.fileName, entry.bytes)]
            if let projector = entry.projector {
                legs.append((projector.fileName, projector.bytes))
            }
            for (fileName, bytes) in legs
            where !filePresent(fileName: fileName, bytes: bytes) {
                for base in legacyBases {
                    for candidate in [
                        base.appendingPathComponent("GUSModels").appendingPathComponent(fileName),
                        base.appendingPathComponent(fileName),
                    ] {
                        guard let attrs = try? fm.attributesOfItem(atPath: candidate.path),
                              (attrs[.size] as? NSNumber)?.int64Value == bytes
                        else { continue }
                        let dest = directory.appendingPathComponent(fileName)
                        try? fm.removeItem(at: dest)
                        if (try? fm.moveItem(at: candidate, to: dest)) != nil { break }
                    }
                    if filePresent(fileName: fileName, bytes: bytes) { break }
                }
            }
        }
    }

    /// On-disk health, derived from the files themselves
    /// (v0.92.10): ready, never downloaded, or damaged —
    /// a partial file or half a pair. Damaged is said out
    /// loud with a repair path, never silently shown as
    /// "not downloaded" after a multi-GB download.
    enum Health: Equatable { case ready, missing, damaged(String) }

    static func health(of entry: ModelDownloadEntry) -> Health {
        func leg(_ fileName: String, _ bytes: Int64) -> Int {
            let url = directory.appendingPathComponent(fileName)
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let size = (attrs[.size] as? NSNumber)?.int64Value
            else { return 0 } // absent
            return size == bytes ? 2 : 1 // whole : partial
        }
        let main = leg(entry.fileName, entry.bytes)
        let proj = entry.projector.map { leg($0.fileName, $0.bytes) } ?? 2
        if main == 2 && proj == 2 { return .ready }
        if main == 0 && proj == (entry.projector == nil ? 2 : 0) { return .missing }
        if main == 1 || proj == 1 {
            return .damaged("Part of this brain's download is damaged or incomplete. Tap Try again — only the missing part downloads.")
        }
        return .damaged("Half of this brain is on this iPhone and half is missing. Tap Try again — only the missing part downloads.")
    }

    static func fileURL(for entry: ModelDownloadEntry) -> URL {
        directory.appendingPathComponent(entry.fileName)
    }

    /// Where a pair entry's projector file lives (v0.48.0).
    static func projectorURL(for entry: ModelDownloadEntry) -> URL? {
        guard let projector = entry.projector else { return nil }
        return directory.appendingPathComponent(projector.fileName)
    }

    /// One file's presence: it exists AND is the pinned
    /// byte size. (Full sha256 verification happens at download
    /// time and on demand in Settings; size is the cheap gate
    /// the call path uses, and a truncated file fails it.)
    static func filePresent(fileName: String, bytes: Int64) -> Bool {
        let url = directory.appendingPathComponent(fileName)
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = attrs[.size] as? NSNumber else { return false }
        return size.int64Value == bytes
    }

    /// Present means every file the entry needs is present:
    /// the model file, and — for a pair entry (v0.48.0) —
    /// its projector too. A vision brain with only half its
    /// pair on disk is NOT present: ActiveBrain never
    /// resolves to it, so no surface can promise seeing
    /// with half an engine.
    static func isPresent(_ entry: ModelDownloadEntry) -> Bool {
        guard filePresent(fileName: entry.fileName, bytes: entry.bytes) else { return false }
        if let projector = entry.projector {
            return filePresent(fileName: projector.fileName, bytes: projector.bytes)
        }
        return true
    }

    static func remove(_ entry: ModelDownloadEntry) {
        try? FileManager.default.removeItem(at: fileURL(for: entry))
        if let projectorURL = projectorURL(for: entry) {
            try? FileManager.default.removeItem(at: projectorURL)
        }
    }
}
