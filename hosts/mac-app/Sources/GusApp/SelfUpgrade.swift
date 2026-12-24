import AppKit
import CryptoKit
import Foundation
import SwiftUI

/// Self-upgrade seam (v0.100.10): GUS can check the remote
/// release tag, and — only on a human's one click — pull
/// its own source checkout, run the test gate, build with
/// the existing build scripts, verify, swap the app, and
/// relaunch, with a receipted outcome log (the RSI record:
/// every attempt, what it did, how it ended).
///
/// Honest limits, also stated in Settings:
/// - Mode `off`: no automatic checks. `ask` (default):
///   checks on launch and when Settings opens, reports,
///   changes nothing. `auto`: checks and PREPARES only —
///   fetches tags and verifies the checkout is clean, then
///   logs "prepared". Auto never pulls, builds, swaps or
///   relaunches unattended: signing prompts, a dirty tree
///   or a red test gate all need a human, so the install
///   step is always the one click below.
/// - The pull is fast-forward only. A dirty checkout or a
///   diverged branch refuses loudly; nothing is stashed,
///   merged, rebased or discarded to make it fit.
/// - This path NEVER publishes: no git push, no release
///   upload, no tag. Publishing stays behind the operator.
/// - Rollback: the running app is backed up before anything
///   moves, and the swap happens only after tests + build +
///   checksum pass — a failure before the swap leaves the
///   previous app running untouched, and a failure during
///   the swap restores the backup. The source checkout can
///   be rolled back to the pre-upgrade commit from Settings
///   (explicit click; it discards uncommitted changes in
///   that checkout, and the button says so).
/// - The existing GitHub-Releases DMG updater (AppDelegate)
///   is unchanged; this seam is for a machine that carries
///   the source checkout.
final class SelfUpgradeModel: ObservableObject {
    static let shared = SelfUpgradeModel()

    @Published var busy = false
    @Published var statusLine = "Not checked yet this launch."
    @Published var remoteVersion: String?
    @Published var localHead: String?
    @Published var logTail = ""

    private var launchChecked = false

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
            as? String ?? "?"
    }

    var mode: String {
        UserDefaults.standard.string(forKey: "gus.selfUpgrade.mode") ?? "ask"
    }

    private var stateDir: URL {
        URL(fileURLWithPath: NSHomeDirectory() + "/.gus/state/self-upgrade",
            isDirectory: true)
    }

    /// The source checkout: the operator's stored path, else
    /// the first standard location that really looks like the
    /// GUS repo (build script + .git). Never guessed past
    /// that — Settings carries the editable path.
    func resolvedRepo() -> String? {
        let fm = FileManager.default
        func looksLikeRepo(_ path: String) -> Bool {
            fm.fileExists(atPath: path + "/hosts/mac-app/build-dmg.sh")
                && fm.fileExists(atPath: path + "/.git")
        }
        let stored = (UserDefaults.standard.string(
            forKey: "gus.selfUpgrade.repoPath") ?? "")
            .trimmingCharacters(in: .whitespaces)
        if !stored.isEmpty {
            let expanded = (stored as NSString).expandingTildeInPath
            return looksLikeRepo(expanded) ? expanded : nil
        }
        for candidate in ["/workspace/gus", "/gus", "/Documents/gus",
                          "/Developer/gus"] {
            let path = NSHomeDirectory() + candidate
            if looksLikeRepo(path) { return path }
        }
        return nil
    }

    /// Launch hook (RootView): off = nothing; ask = check and
    /// report; auto = check and prepare (fetch + clean-tree
    /// verification + outcome log). Neither installs.
    func checkOnLaunchIfEnabled() {
        guard !launchChecked else { return }
        launchChecked = true
        guard mode != "off" else { return }
        check(prepare: mode == "auto")
    }

    func refreshLocal() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let head = self.resolvedRepo().flatMap {
                self.git($0, ["rev-parse", "--short", "HEAD"]).output
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            DispatchQueue.main.async { self.localHead = head }
        }
    }

    /// Check the remote release tag against the running
    /// version. `prepare` (auto mode) additionally fetches
    /// tags into the checkout and verifies it is clean, so
    /// the one click later is known-good — and stops there.
    func check(prepare: Bool) {
        guard !busy else { return }
        guard let url = URL(string:
            "https://api.github.com/repos/startekenterprises-ai/gus/releases/latest")
        else { return }
        var req = URLRequest(url: url)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: req) { [weak self] data, _, error in
            guard let self else { return }
            var tag: String?
            if error == nil, let data,
               let obj = (try? JSONSerialization.jsonObject(with: data))
                   as? [String: Any],
               let raw = obj["tag_name"] as? String {
                tag = raw.hasPrefix("v") ? String(raw.dropFirst()) : raw
            }
            DispatchQueue.global(qos: .utility).async { [weak self] in
                guard let self else { return }
                self.refreshLocal()
                guard let tag else {
                    self.finishCheck(
                        status: "Couldn't check the remote tag — GitHub didn't answer. Nothing was changed.",
                        outcome: "check-failed", remote: nil)
                    return
                }
                let newer = self.isNewer(tag, than: self.appVersion)
                if !newer {
                    self.finishCheck(
                        status: "Up to date: running GUS \(self.appVersion), latest release tag v\(tag).",
                        outcome: "up-to-date", remote: tag)
                    return
                }
                if prepare {
                    self.prepare(repo: self.resolvedRepo(), remote: tag)
                } else {
                    self.finishCheck(
                        status: "GUS v\(tag) is available (running \(self.appVersion)). Nothing pulled or built — use Pull, build & reload when you're ready.",
                        outcome: "newer-available", remote: tag)
                }
            }
        }.resume()
    }

    private func prepare(repo: String?, remote: String) {
        guard let repo else {
            finishCheck(
                status: "GUS v\(remote) is available, but no source checkout was found to prepare — set its path in Settings → General. Nothing was changed.",
                outcome: "prepared-no-repo", remote: remote)
            return
        }
        let dirty = git(repo, ["status", "--porcelain"]).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard dirty.isEmpty else {
            finishCheck(
                status: "GUS v\(remote) is available. Auto-prepare stopped: the checkout at \(repo) has uncommitted changes, and self-upgrade never stashes or discards your work.",
                outcome: "refused-dirty", remote: remote)
            return
        }
        let fetched = git(repo, ["fetch", "--tags", "origin"])
        if fetched.status == 0 {
            finishCheck(
                status: "GUS v\(remote) is available and prepared: tags fetched, checkout clean. Auto mode stops here — the pull/build/install click is yours.",
                outcome: "prepared", remote: remote)
        } else {
            finishCheck(
                status: "GUS v\(remote) is available, but fetching tags failed. Nothing was changed.",
                outcome: "prepare-failed", remote: remote)
        }
    }

    private func finishCheck(status: String, outcome: String, remote: String?) {
        // Up-to-date checks are not attempts; logging every
        // one would push real upgrade outcomes out of the cap.
        if outcome != "up-to-date" {
            appendOutcome(outcome: outcome, remote: remote, detail: status, log: nil)
        }
        DispatchQueue.main.async { [weak self] in
            self?.remoteVersion = remote
            self?.statusLine = status
        }
    }

    /// The one click: pull (fast-forward only) → npm test →
    /// build-dmg.sh (→ build-ipa.sh if opted in) → verify
    /// checksum → back up + swap → relaunch. Every step is
    /// logged; any failure leaves the previous app running.
    func pullBuildReload() {
        guard !busy else { return }
        busy = true
        statusLine = "Self-upgrade started…"
        let alsoIPA = UserDefaults.standard.bool(
            forKey: "gus.selfUpgrade.alsoBuildIPA")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.runUpgrade(alsoIPA: alsoIPA)
        }
    }

    private func runUpgrade(alsoIPA: Bool) {
        let stamp = Int(Date().timeIntervalSince1970)
        let logURL = stateDir.appendingPathComponent("upgrade-\(stamp).log")
        try? FileManager.default.createDirectory(
            at: stateDir, withIntermediateDirectories: true)
        func log(_ text: String) {
            let line = text.hasSuffix("\n") ? text : text + "\n"
            if let handle = try? FileHandle(forWritingTo: logURL) {
                handle.seekToEndOfFile()
                handle.write(Data(line.utf8))
                try? handle.close()
            } else {
                try? line.write(to: logURL, atomically: true, encoding: .utf8)
            }
            let tail = String(line.suffix(4000))
            DispatchQueue.main.async { [weak self] in
                self?.logTail = String(((self?.logTail ?? "") + tail).suffix(6000))
            }
        }
        func fail(_ outcome: String, _ status: String, remote: String? = nil) {
            log("OUTCOME \(outcome): \(status)")
            appendOutcome(outcome: outcome, remote: remote,
                          detail: status, log: logURL.path)
            DispatchQueue.main.async { [weak self] in
                self?.busy = false
                self?.statusLine = status
            }
        }
        func step(_ status: String) {
            log("== \(status)")
            DispatchQueue.main.async { [weak self] in
                self?.statusLine = status
            }
        }

        guard let repo = resolvedRepo() else {
            fail("refused-no-repo",
                 "No GUS source checkout found — set its path in Settings → General. Nothing was changed.")
            return
        }
        log("repo: \(repo) · running GUS \(appVersion) · mode \(mode)")
        let dirty = git(repo, ["status", "--porcelain"]).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard dirty.isEmpty else {
            fail("refused-dirty",
                 "The checkout has uncommitted changes — self-upgrade never stashes or discards your work. Commit or set them aside, then try again. Nothing was changed.")
            return
        }
        let prevHead = git(repo, ["rev-parse", "HEAD"]).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        UserDefaults.standard.set(prevHead, forKey: "gus.selfUpgrade.prevHead")
        UserDefaults.standard.set(repo, forKey: "gus.selfUpgrade.prevRepo")

        // Back up the running app before anything moves.
        let backup = stateDir.appendingPathComponent(
            "backup-\(appVersion)-\(stamp).app", isDirectory: true)
        do {
            try FileManager.default.copyItem(
                at: URL(fileURLWithPath: Bundle.main.bundlePath), to: backup)
            log("backup: \(backup.path)")
        } catch {
            fail("refused-no-backup",
                 "Couldn't back up the running app (\(error.localizedDescription)) — no backup, no upgrade. Nothing was changed.")
            return
        }

        step("Fetching and pulling (fast-forward only)…")
        let fetched = git(repo, ["fetch", "--tags", "origin"])
        log(fetched.output)
        guard fetched.status == 0 else {
            fail("failed-fetch", "git fetch failed — see the upgrade log. The previous app is untouched.")
            return
        }
        let pulled = git(repo, ["pull", "--ff-only"])
        log(pulled.output)
        guard pulled.status == 0 else {
            fail("failed-pull",
                 "git pull --ff-only refused (diverged or no upstream) — self-upgrade never merges or rebases for you. The previous app is untouched.")
            return
        }
        let newHead = git(repo, ["rev-parse", "--short", "HEAD"]).output
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let version = repoVersion(repo) ?? appVersion
        log("source now at \(newHead), package version \(version)")

        step("Running the test gate (npm test)…")
        let tested = shell(repo, "npm test")
        log(String(tested.output.suffix(20000)))
        guard tested.status == 0 else {
            fail("failed-tests",
                 "Tests failed on the pulled source — the previous app (GUS \(appVersion)) is still running untouched. Source is at \(newHead); roll it back from Settings if you want the old checkout back.",
                 remote: version)
            return
        }

        step("Building the Mac app (hosts/mac-app/build-dmg.sh)…")
        let built = shell(repo, "sh hosts/mac-app/build-dmg.sh")
        log(String(built.output.suffix(20000)))
        guard built.status == 0 else {
            fail("failed-build",
                 "build-dmg.sh failed — the previous app (GUS \(appVersion)) is still running untouched. See the upgrade log.",
                 remote: version)
            return
        }
        var ipaNote = ""
        if alsoIPA {
            step("Building the iPhone app (hosts/ios-app/build-ipa.sh)…")
            let ipa = shell(repo, "sh hosts/ios-app/build-ipa.sh")
            log(String(ipa.output.suffix(20000)))
            if ipa.status != 0 {
                ipaNote = " The iPhone IPA build failed (see log); the Mac upgrade still installed."
                log("IPA build failed; continuing with the Mac install.")
            }
        }

        let dmg = URL(fileURLWithPath:
            repo + "/hosts/mac-app/dist/GUS-\(version).dmg")
        guard verifyDMG(dmg) else {
            fail("failed-verify",
                 "The built DMG is missing or its checksum doesn't match its .sha256 — refusing to install. The previous app is untouched.",
                 remote: version)
            return
        }

        step("Installing GUS \(version) and relaunching…")
        if let failure = swapIn(dmg: dmg, version: version, backup: backup) {
            fail("rolled-back",
                 "\(failure) The previous app was restored from backup and is still the installed GUS \(appVersion).",
                 remote: version)
            return
        }
        let status = "Installed GUS \(version) from source \(newHead); relaunching.\(ipaNote)"
        log("OUTCOME installed: \(status)")
        appendOutcome(outcome: "installed", remote: version,
                      detail: status, log: logURL.path)
        for label in ["com.startekenterprises.gus.control-plane",
                      "com.startekenterprises.gus.runtime"] {
            _ = run("/bin/launchctl", ["bootout", "gui/\(getuid())/\(label)"], cwd: nil)
        }
        DispatchQueue.main.async { [weak self] in
            self?.busy = false
            self?.statusLine = status
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "sleep 1; open \"\(Bundle.main.bundlePath)\""]
            try? relaunch.run()
            NSApp.terminate(nil)
        }
    }

    /// Roll the source checkout back to the commit recorded
    /// before the last upgrade attempt. Explicit click only;
    /// discards uncommitted changes in that checkout (the
    /// Settings button says so). The installed app is not
    /// touched — reinstalling the old build is the backup
    /// copy under ~/.gus/state/self-upgrade.
    func rollbackSource() {
        guard !busy,
              let prev = UserDefaults.standard.string(
                  forKey: "gus.selfUpgrade.prevHead"),
              let repo = UserDefaults.standard.string(
                  forKey: "gus.selfUpgrade.prevRepo") else { return }
        busy = true
        statusLine = "Rolling the source checkout back…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let result = self.git(repo, ["reset", "--hard", prev])
            let ok = result.status == 0
            let status = ok
                ? "Source checkout rolled back to \(String(prev.prefix(7))). The installed app was not changed."
                : "Source rollback failed — see Settings log. Nothing else was changed."
            self.appendOutcome(outcome: ok ? "source-rolled-back" : "source-rollback-failed",
                               remote: nil, detail: status, log: nil)
            DispatchQueue.main.async {
                self.busy = false
                self.statusLine = status
                self.refreshLocal()
            }
        }
    }

    var hasRollbackPoint: Bool {
        UserDefaults.standard.string(forKey: "gus.selfUpgrade.prevHead") != nil
    }

    func openLogFolder() {
        try? FileManager.default.createDirectory(
            at: stateDir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(stateDir)
    }

    // MARK: Mechanics (patterns mirrored from AppDelegate's
    // release updater: checksum first, stage beside, swap,
    // restore on failure, relaunch detached.)

    private func verifyDMG(_ dmg: URL) -> Bool {
        let shaFile = URL(fileURLWithPath: dmg.path + ".sha256")
        guard let shaText = try? String(contentsOf: shaFile, encoding: .utf8),
              let expected = shaText.split(separator: " ").first
                  .map(String.init)?.lowercased(),
              let data = try? Data(contentsOf: dmg) else { return false }
        let digest = SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }.joined()
        return digest == expected
    }

    /// Mount the verified DMG, stage the new app, swap it in.
    /// Returns nil on success or the failure in words; on
    /// failure the backup app is restored in place.
    private func swapIn(dmg: URL, version: String, backup: URL) -> String? {
        let fm = FileManager.default
        let work = fm.temporaryDirectory
            .appendingPathComponent("gus-self-upgrade-\(version)")
        try? fm.removeItem(at: work)
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
        } catch {
            return "Couldn't create a work folder: \(error.localizedDescription)."
        }
        let mount = work.appendingPathComponent("mount")
        try? fm.createDirectory(at: mount, withIntermediateDirectories: true)
        let attach = run("/usr/bin/hdiutil",
                         ["attach", "-nobrowse", "-readonly",
                          "-mountpoint", mount.path, dmg.path], cwd: nil)
        guard attach.status == 0 else { return "Couldn't open the built disk image." }
        defer { _ = run("/usr/bin/hdiutil", ["detach", mount.path, "-force"], cwd: nil) }
        let newApp = mount.appendingPathComponent("GUS.app")
        guard fm.fileExists(atPath: newApp.path) else {
            return "The built disk image doesn't contain GUS.app."
        }
        let target = URL(fileURLWithPath: Bundle.main.bundlePath)
        let staged = work.appendingPathComponent("GUS.app")
        do {
            try fm.copyItem(at: newApp, to: staged)
            try fm.removeItem(at: target)
            do {
                try fm.moveItem(at: staged, to: target)
            } catch {
                if fm.fileExists(atPath: backup.path) {
                    try? fm.copyItem(at: backup, to: target)
                }
                throw error
            }
        } catch {
            return "Couldn't swap in the new app: \(error.localizedDescription)."
        }
        return nil
    }

    private func repoVersion(_ repo: String) -> String? {
        guard let data = FileManager.default.contents(
                atPath: repo + "/package.json"),
              let obj = (try? JSONSerialization.jsonObject(with: data))
                  as? [String: Any] else { return nil }
        return obj["version"] as? String
    }

    /// The RSI outcome log: one JSON line per check, prepare,
    /// attempt and rollback, capped at the newest 200.
    private func appendOutcome(outcome: String, remote: String?,
                               detail: String, log: String?) {
        try? FileManager.default.createDirectory(
            at: stateDir, withIntermediateDirectories: true)
        var record: [String: Any] = [
            "ts": Int(Date().timeIntervalSince1970 * 1000),
            "outcome": outcome,
            "fromVersion": appVersion,
            "mode": mode,
            "detail": detail,
        ]
        if let remote { record["remoteVersion"] = remote }
        if let log { record["log"] = log }
        guard let data = try? JSONSerialization.data(withJSONObject: record),
              let line = String(data: data, encoding: .utf8) else { return }
        let file = stateDir.appendingPathComponent("outcomes.jsonl")
        let existing = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        var lines = existing.split(separator: "\n").map(String.init)
        lines.append(line)
        if lines.count > 200 { lines = Array(lines.suffix(200)) }
        try? (lines.joined(separator: "\n") + "\n")
            .write(to: file, atomically: true, encoding: .utf8)
    }

    private func git(_ repo: String, _ args: [String])
        -> (status: Int32, output: String) {
        run("/usr/bin/git", ["-C", repo] + args, cwd: nil)
    }

    private func shell(_ repo: String, _ command: String)
        -> (status: Int32, output: String) {
        run("/bin/sh", ["-c", command], cwd: repo)
    }

    private func run(_ path: String, _ args: [String], cwd: String?)
        -> (status: Int32, output: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = args
        if let cwd {
            process.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }
        // A GUI app's PATH is minimal; the build scripts need
        // node/npm/swift where a login shell would find them.
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:"
            + (env["PATH"] ?? "")
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus,
                    String(data: data, encoding: .utf8) ?? "")
        } catch {
            return (-1, error.localizedDescription)
        }
    }

    private func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}

/// Settings → General self-upgrade controls: mode, checkout
/// path, check, the one-click pull/build/reload, rollback,
/// and the outcome log — with the limits in plain words.
struct SettingsSelfUpgradeView: View {
    @ObservedObject var model = SelfUpgradeModel.shared
    @AppStorage("gus.selfUpgrade.mode") private var mode = "ask"
    @AppStorage("gus.selfUpgrade.repoPath") private var repoPath = ""
    @AppStorage("gus.selfUpgrade.alsoBuildIPA") private var alsoBuildIPA = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Self-upgrade (source checkout)").font(.headline)
            Text("For a Mac that carries the GUS source: check the remote release tag, then one click pulls (fast-forward only), runs the tests, builds with the existing build scripts, verifies the checksum, backs up the running app, swaps and relaunches. Every attempt lands in the outcome log (~/.gus/state/self-upgrade). This never pushes or publishes anything.")
                .font(.caption).foregroundColor(.secondary)
            Picker("Update mode", selection: $mode) {
                Text("Off — no automatic checks").tag("off")
                Text("Ask — check and report").tag("ask")
                Text("Auto — check and prepare only").tag("auto")
            }
            Text("Auto checks and prepares only: it fetches tags and verifies the checkout is clean, then stops. It never pulls, builds or installs unattended — signing prompts, a dirty tree or a red test gate need you, so installing is always the click below.")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 8) {
                Text("Source checkout")
                TextField("~/workspace/gus (auto-detected if blank)", text: $repoPath)
                    .frame(maxWidth: 320)
            }
            .font(.caption)
            Toggle("Also build the iPhone IPA (build-ipa.sh) during self-upgrade",
                   isOn: $alsoBuildIPA)
                .font(.caption)
            HStack(spacing: 10) {
                Button("Check remote version") {
                    model.check(prepare: mode == "auto")
                }
                .disabled(model.busy || mode == "off")
                Button("Pull, build & reload") { model.pullBuildReload() }
                    .disabled(model.busy)
                if model.hasRollbackPoint {
                    Button("Roll back source checkout") { model.rollbackSource() }
                        .disabled(model.busy)
                        .help("Reset the source checkout to the commit from before the last upgrade attempt. This discards uncommitted changes in that checkout; the installed app is not changed.")
                }
                Button("Open outcome log") { model.openLogFolder() }
                if model.busy { ProgressView().controlSize(.small) }
            }
            Text(model.statusLine).font(.caption).foregroundColor(.secondary)
            if let head = model.localHead {
                Text("Checkout at \(head) · running GUS \(model.appVersion)")
                    .font(.caption2).foregroundColor(.secondary)
            }
            if !model.logTail.isEmpty {
                ScrollView {
                    Text(model.logTail)
                        .font(.system(.caption2, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 120)
            }
        }
        .onAppear {
            model.refreshLocal()
            if mode != "off" { model.check(prepare: mode == "auto") }
        }
    }
}
