import Combine
import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Avatar library (v0.94.2, Glenn 2026-12-18:
/// "users could make and store or save many avatars
/// like they can with models and then have the option
/// to put a different avatar on every persona").
///
/// Every made or imported avatar is kept by name in
/// the app container (CustomAvatar/library/<id>.vrm,
/// index in library.json) — like downloaded brains,
/// kept until deleted. One can be the default for
/// everyone; each persona can carry its own pick,
/// which wins over the default; no pick anywhere
/// falls back to the stock pair. The pre-library
/// custom.vrm migrates in as the first entry, so
/// nobody loses the avatar they already wear.
/// Nothing here leaves this iPhone.
struct AvatarLibraryEntry: Codable, Identifiable,
    Equatable {
    let id: String
    var name: String
    let createdAt: Date
}

final class AvatarLibraryStore: ObservableObject {
    static let shared = AvatarLibraryStore()

    @Published private(set) var entries:
        [AvatarLibraryEntry] = []
    @Published private(set) var defaultID: String?
    /// Bumped on every change; folded into stage file
    /// names so no cache serves a stale model.
    @Published private(set) var revision: Int

    private static let defaultKey =
        "gus.avatar.library.defaultID"
    private static let revisionKey =
        "gus.avatar.library.revision"
    private static func personaKey(_ personaID: String)
        -> String {
        "gus.avatar.persona.\(personaID)"
    }

    private init() {
        revision = UserDefaults.standard
            .integer(forKey: Self.revisionKey)
        defaultID = UserDefaults.standard
            .string(forKey: Self.defaultKey)
        loadIndex()
        migrateLegacyCustomIfNeeded()
    }

    static var libraryDir: URL {
        CustomAvatarStore.fileURL
            .deletingLastPathComponent()
            .appendingPathComponent("library",
                                    isDirectory: true)
    }

    private static var indexURL: URL {
        libraryDir.appendingPathComponent("library.json")
    }

    static func fileURL(for id: String) -> URL {
        // v0.94.5: ids come from library.json — keep
        // only path-safe characters so a damaged or
        // hostile index can never point outside the
        // library folder.
        let safe = id.filter {
            $0.isLetter || $0.isNumber || $0 == "-"
        }
        return libraryDir.appendingPathComponent(
            "\(safe.isEmpty ? "unknown" : safe).vrm")
    }

    /// Stage name for a library avatar — the scheme
    /// handler serves avatar-<id>.vrm from the library.
    static func stageFileName(for id: String,
                              revision: Int) -> String {
        "avatar-\(id).vrm?v=\(revision)"
    }

    func entry(id: String?) -> AvatarLibraryEntry? {
        guard let id else { return nil }
        return entries.first { $0.id == id }
    }

    func fileSize(of entry: AvatarLibraryEntry) -> Int64 {
        let attrs = try? FileManager.default
            .attributesOfItem(
                atPath: Self.fileURL(for: entry.id).path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    /// The avatar a persona wears: its own pick, else
    /// the library default, else nil (stock pair).
    func avatarID(forPersona personaID: String?) -> String? {
        if let personaID,
           let picked = UserDefaults.standard
               .string(forKey: Self.personaKey(personaID)),
           entry(id: picked) != nil {
            return picked
        }
        // v0.100.32: the library default is Gus's face
        // only — it leaked onto Secret Agent's call
        // stage. Other personas wear their own face
        // unless the operator picked one for them.
        guard personaID == nil || personaID == "gus" else { return nil }
        return entry(id: defaultID)?.id
    }

    func personaAvatarID(_ personaID: String) -> String? {
        UserDefaults.standard
            .string(forKey: Self.personaKey(personaID))
    }

    func setPersonaAvatar(_ avatarID: String?,
                          forPersona personaID: String) {
        if let avatarID {
            UserDefaults.standard.set(
                avatarID,
                forKey: Self.personaKey(personaID))
        } else {
            UserDefaults.standard.removeObject(
                forKey: Self.personaKey(personaID))
        }
        bump()
    }

    func setDefault(_ avatarID: String?) {
        defaultID = avatarID
        if let avatarID {
            UserDefaults.standard.set(
                avatarID, forKey: Self.defaultKey)
            UserDefaults.standard.set(
                true, forKey: "gus.avatar.vrm3d")
        } else {
            UserDefaults.standard.removeObject(
                forKey: Self.defaultKey)
        }
        bump()
    }

    /// Save model bytes as a new named library entry.
    /// Returns the entry, or nil with the problem in
    /// plain words.
    @discardableResult
    func add(data: Data, name: String)
        -> (entry: AvatarLibraryEntry?, problem: String?) {
        if let problem =
            CustomAvatarStore.validationProblem(in: data) {
            return (nil, problem)
        }
        let entry = AvatarLibraryEntry(
            id: UUID().uuidString.lowercased(),
            name: uniqueName(name),
            createdAt: Date())
        do {
            try FileManager.default.createDirectory(
                at: Self.libraryDir,
                withIntermediateDirectories: true)
            try data.write(to: Self.fileURL(for: entry.id),
                           options: .atomic)
        } catch {
            return (nil, "The avatar couldn't be saved on this iPhone: \(error.localizedDescription)")
        }
        entries.append(entry)
        saveIndex()
        bump()
        return (entry, nil)
    }

    /// Import a picked .vrm file straight into the
    /// library (v0.99.1), named from its filename.
    /// Deliberately does NOT become the default and
    /// does not touch the current avatar — assigning
    /// it (to personas, or as default) is a separate,
    /// explicit step. Returns the entry, or nil with
    /// the problem in plain words.
    @discardableResult
    func importFile(from url: URL)
        -> (entry: AvatarLibraryEntry?, problem: String?) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            return (nil, "That file couldn't be read — try picking it again from Files.")
        }
        let name = url.deletingPathExtension()
            .lastPathComponent
        return add(data: data, name: name)
    }

    func rename(_ entry: AvatarLibraryEntry,
                to name: String) {
        let trimmed = name.trimmingCharacters(
            in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let index = entries.firstIndex(
                  where: { $0.id == entry.id })
        else { return }
        entries[index].name = trimmed
        saveIndex()
        bump()
    }

    func delete(_ entry: AvatarLibraryEntry) {
        try? FileManager.default.removeItem(
            at: Self.fileURL(for: entry.id))
        entries.removeAll { $0.id == entry.id }
        if defaultID == entry.id { setDefault(nil) }
        saveIndex()
        bump()
    }

    private func uniqueName(_ name: String) -> String {
        let base = name.trimmingCharacters(
            in: .whitespacesAndNewlines)
        let wanted = base.isEmpty ? "My avatar" : base
        if !entries.contains(where: { $0.name == wanted }) {
            return wanted
        }
        var n = 2
        while entries.contains(
            where: { $0.name == "\(wanted) \(n)" }) {
            n += 1
        }
        return "\(wanted) \(n)"
    }

    private func bump() {
        revision += 1
        UserDefaults.standard.set(
            revision, forKey: Self.revisionKey)
        objectWillChange.send()
    }

    private func loadIndex() {
        guard let data = try? Data(
                contentsOf: Self.indexURL),
              let decoded = try? JSONDecoder()
                  .decode([AvatarLibraryEntry].self,
                          from: data)
        else { return }
        // Entries whose file vanished drop out quietly;
        // the stage must never be pointed at a hole.
        entries = decoded.filter {
            FileManager.default.fileExists(
                atPath: Self.fileURL(for: $0.id).path)
        }
    }

    private func saveIndex() {
        guard let data = try? JSONEncoder()
            .encode(entries) else { return }
        try? FileManager.default.createDirectory(
            at: Self.libraryDir,
            withIntermediateDirectories: true)
        try? data.write(to: Self.indexURL,
                        options: .atomic)
    }

    /// The pre-library custom avatar becomes the
    /// first library entry and the default, once.
    private func migrateLegacyCustomIfNeeded() {
        guard entries.isEmpty,
              FileManager.default.fileExists(
                  atPath: CustomAvatarStore.fileURL.path),
              let data = try? Data(
                  contentsOf: CustomAvatarStore.fileURL),
              CustomAvatarStore
                  .validationProblem(in: data) == nil
        else { return }
        let (entry, _) = add(data: data, name: "My avatar")
        if let entry, defaultID == nil {
            setDefault(entry.id)
        }
    }
}

/// Settings → Voice & Avatar: the library list —
/// every saved avatar by name, default pick, rename,
/// delete. Per-persona picks live in the persona
/// editor.
struct AvatarLibrarySection: View {
    @ObservedObject private var library =
        AvatarLibraryStore.shared
    @State private var renaming: AvatarLibraryEntry?
    @State private var renameText = ""
    @State private var importPicker = false
    @State private var importError: String?
    @State private var assigning: AvatarLibraryEntry?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("My avatars").font(.headline)
            if library.entries.isEmpty {
                Text("Avatars you create or import are saved here, like downloaded brains — keep as many as you like, and give any persona its own in the Personas picker (tap the avatar in Chat).")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            ForEach(library.entries) { entry in
                entryRow(entry)
            }
            // v0.99.1: import lands in the library only
            // — named from its file, not made default,
            // current avatar untouched. Assign it from
            // its menu, to as many personas as you like.
            Button("Import avatar (.vrm)…") {
                importPicker = true
            }
            Text("Imported avatars are saved here as-is, named from their file. They don't replace your current avatar until you assign them to personas or make one the default.")
                .font(.caption)
                .foregroundColor(.secondary)
            if let importError {
                Text(importError)
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .fileImporter(
            isPresented: $importPicker,
            // Same door as Settings' custom avatar
            // picker: .vrm has no system type, so accept
            // generic data too and let validation refuse
            // anything that is not a VRM, in plain words.
            allowedContentTypes: [
                UTType(filenameExtension: "vrm") ?? .data,
                .data,
            ],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    importError = library
                        .importFile(from: url).problem
                }
            case .failure:
                importError =
                    "That file couldn't be picked — try again from Files."
            }
        }
        .sheet(item: $assigning) { entry in
            AvatarAssignSheet(entry: entry)
        }
        .alert("Rename avatar",
               isPresented: Binding(
                   get: { renaming != nil },
                   set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") {
                if let renaming {
                    library.rename(renaming,
                                   to: renameText)
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) {
                renaming = nil
            }
        }
    }

    private func entryRow(_ entry: AvatarLibraryEntry)
        -> some View {
        HStack(spacing: 10) {
            Image(systemName: "person.crop.circle")
                .foregroundColor(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                Text(ByteCountFormatter.string(
                    fromByteCount: library.fileSize(of: entry),
                    countStyle: .file)
                     + (library.defaultID == entry.id
                        ? " · default for everyone" : ""))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Menu {
                Button("Use as default") {
                    library.setDefault(entry.id)
                }
                Button("Assign to personas…") {
                    assigning = entry
                }
                Button("Rename…") {
                    renameText = entry.name
                    renaming = entry
                }
                Button("Delete", role: .destructive) {
                    library.delete(entry)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("Avatar \(entry.name) options")
        }
    }
}

/// Persona editor: this persona's own avatar pick —
/// a library avatar, or the default/stock fallback.
struct PersonaAvatarPicker: View {
    let personaID: String
    let personaName: String
    @ObservedObject private var library =
        AvatarLibraryStore.shared
    @State private var pickCount = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Avatar").font(.headline)
            let _ = pickCount
            Picker("Avatar for \(personaName)",
                   selection: Binding(
                       get: {
                           library.personaAvatarID(personaID)
                               ?? ""
                       },
                       set: { newValue in
                           library.setPersonaAvatar(
                               newValue.isEmpty
                                   ? nil : newValue,
                               forPersona: personaID)
                           pickCount += 1
                       })) {
                Text("Default avatar").tag("")
                ForEach(library.entries) { entry in
                    Text(entry.name).tag(entry.id)
                }
            }
            Text(library.entries.isEmpty
                 ? "No saved avatars yet — create one in Settings → Voice & Avatar, then it can stand here for \(personaName) alone."
                 : "A pick here stands on the call stage for \(personaName) only. Default avatar follows Settings.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }
}

/// Assign one library avatar to personas (v0.99.1):
/// a checklist over every persona — one avatar can
/// serve many personas, so this is many independent
/// toggles, not a single pick. Checking a persona
/// sets its own avatar to this entry; unchecking
/// clears its pick back to the default/stock fallback.
struct AvatarAssignSheet: View {
    let entry: AvatarLibraryEntry
    @ObservedObject private var library =
        AvatarLibraryStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pickCount = 0

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("One avatar can serve many personas — check every persona who should wear \(entry.name). Unchecked personas keep their own pick, or the default.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Section("Personas") {
                    let _ = pickCount
                    ForEach(LocalBrain.allPersonas) { starter in
                        let assigned = library
                            .personaAvatarID(starter.id)
                            == entry.id
                        Button {
                            library.setPersonaAvatar(
                                assigned ? nil : entry.id,
                                forPersona: starter.id)
                            pickCount += 1
                        } label: {
                            HStack {
                                Text(starter.name)
                                    .foregroundColor(.primary)
                                Spacer()
                                if assigned {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.accentColor)
                                }
                            }
                        }
                        .accessibilityLabel(
                            "\(starter.name)\(assigned ? ", wears \(entry.name)" : "")")
                        .accessibilityAddTraits(
                            assigned ? [.isSelected] : [])
                    }
                }
            }
            .navigationTitle("Assign \(entry.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
