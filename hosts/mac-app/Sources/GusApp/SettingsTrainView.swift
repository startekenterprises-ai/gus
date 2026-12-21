import SwiftUI

/// Train Your GUS (v0.98.0 redesign) — a dataset builder, not a
/// manual Q/A form. Glenn's screenshot verdict 2026-12-21: build
/// the dataset from what GUS already did. Receipts carry metadata
/// only (verdict, topic, hash — never the words); the exchanges
/// live in the local chat transcript. So: filter the receipt/chat
/// index, consent to resolve content, preview it redacted,
/// approve the batch, export Unsloth-ready JSONL to Downloads.
/// Manual examples remain as a small secondary path. No Terminal.
struct SettingsTrainView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsPaneTitle(text: "Train Your GUS")
            Text("Build a training dataset from what GUS already did — its receipts and chats on this Mac. Receipts hold metadata only, never the words; with your consent, matching exchanges are pulled from the local transcript, identifiers are salted out, and you approve the redacted batch before anything exports. Train anywhere (Unsloth on a GPU machine), then load the model back.")
                .font(.callout).foregroundColor(.secondary)
            builderSection
            Divider()
            countsSection
            Divider()
            addSection
            Divider()
            exportSection
            Divider()
            recentSection
            Divider()
            runsSection
        }
    }

    private var training: PanelSettingsDetail.TrainingStatus? {
        model.detail?.training
    }

    // MARK: Dataset builder (primary path)

    @ViewBuilder
    private var builderSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Build dataset from receipts & chats").font(.headline)
            if let b = training?.builder {
                let c = model.buildCounts
                HStack(spacing: 16) {
                    Label("\(c?.matched ?? b.matched) matched", systemImage: "doc.text.magnifyingglass")
                    Label("\(c?.resolvable ?? b.resolvable) resolvable", systemImage: "text.bubble")
                    Label("\(c?.metadataOnly ?? b.metadataOnly) metadata-only", systemImage: "receipt")
                }
                .font(.callout)
                Text("Metadata-only receipts are counted honestly — an example is never fabricated from a receipt.")
                    .font(.caption).foregroundColor(.secondary)
            } else {
                Text("Loading the receipt index…")
                    .font(.callout).foregroundColor(.secondary)
            }
            HStack(spacing: 10) {
                Picker("Source", selection: $model.buildSource) {
                    Text("All sources").tag("")
                    Text("Chats").tag("chat")
                    Text("Shield receipts").tag("gate")
                    Text("Settlement receipts").tag("receipts")
                }
                .frame(maxWidth: 220)
                Picker("Use case", selection: $model.buildUseCase) {
                    Text("All use cases").tag("")
                    ForEach(training?.builder?.useCases ?? [], id: \.self) { uc in
                        Text(uc).tag(uc)
                    }
                }
                .frame(maxWidth: 220)
                Picker("Verdict", selection: $model.buildVerdict) {
                    Text("All verdicts").tag("")
                    ForEach(training?.builder?.verdicts ?? [], id: \.self) { v in
                        Text(v).tag(v)
                    }
                }
                .frame(maxWidth: 200)
                HStack(spacing: 4) {
                    Text("Last").foregroundColor(.secondary)
                    TextField("any", text: $model.buildDays)
                        .textFieldStyle(.roundedBorder).frame(width: 52)
                    Text("days").foregroundColor(.secondary)
                }
            }
            Toggle("Consent — resolve matching receipts/chats to their local exchanges, redacted",
                   isOn: $model.buildConsent)
            HStack(spacing: 10) {
                Button("Preview redacted examples") {
                    model.trainingBuild(previewOnly: true, approved: false)
                }
                .disabled(!model.buildConsent)
                Button("Approve batch & export dataset") {
                    model.trainingBuild(previewOnly: false, approved: true)
                }
                .disabled(!model.buildConsent || model.buildPreview.isEmpty)
                Button("Counts only") {
                    model.trainingBuild(previewOnly: false, approved: false)
                }
            }
            if !model.buildPreview.isEmpty {
                Text("Redacted preview (identifiers salted, secrets refused whole):")
                    .font(.caption).fontWeight(.medium)
                ForEach(model.buildPreview.prefix(5)) { ex in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ex.useCase).font(.caption).fontWeight(.medium)
                        Text("Q: \(ex.user)").font(.caption).foregroundColor(.secondary)
                        Text("A: \(ex.assistant)").font(.caption).foregroundColor(.secondary)
                    }
                }
            }
            Text("Export writes dataset.jsonl (Unsloth SFT messages), dataset-dpo.jsonl when preference pairs exist, and manifest.json with filters, counts, redaction report, and hash — into Downloads.")
                .font(.caption).foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private var countsSection: some View {
        if let t = training {
            HStack(spacing: 16) {
                Label("\(t.total) vault examples", systemImage: "list.bullet")
                Label("\(t.approved) approved", systemImage: "checkmark.circle")
                Label("\(t.exportable) ready to export", systemImage: "square.and.arrow.up")
            }
            .font(.callout)
        }
    }

    // MARK: Manual example (secondary path)

    @ViewBuilder
    private var addSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add an example by hand").font(.headline)
            Text("One question and the answer you want GUS to learn, in your own words.")
                .font(.callout).foregroundColor(.secondary)
            HStack {
                Text("Use case").foregroundColor(.secondary)
                TextField("general", text: $model.trainUseCase)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                Text("a short label, like support-inbox")
                    .font(.caption).foregroundColor(.secondary)
            }
            Text("Question").font(.caption).foregroundColor(.secondary)
            TextEditor(text: $model.trainQuestion)
                .frame(minHeight: 44)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            Text("Answer GUS should learn").font(.caption).foregroundColor(.secondary)
            TextEditor(text: $model.trainAnswer)
                .frame(minHeight: 44)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.3)))
            Toggle("Approved — this example is good to learn from", isOn: $model.trainApproved)
            Toggle("Consent — I agree this example may be used for training", isOn: $model.trainConsent)
            Text("Only examples with both switches on are ever exported. Never put secrets (keys or passwords) in an example — those are refused.")
                .font(.caption).foregroundColor(.secondary)
            Button("Add example") { model.trainingAdd() }
                .disabled(model.trainQuestion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    || model.trainAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    @ViewBuilder
    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Export vault examples").font(.headline)
            Text("Writes dataset.jsonl and manifest.json into a new GUS-Training-Export folder in your Downloads.")
                .font(.callout).foregroundColor(.secondary)
            Button("Export training data") { model.trainingExport() }
                .disabled((training?.exportable ?? 0) == 0)
            if let last = training?.lastExport {
                Text("Last export: \(last.count) example(s) to \(last.path) — dataset hash \(String(last.hash.prefix(12)))…")
                    .font(.caption).foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
        }
    }

    @ViewBuilder
    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Recent examples").font(.headline)
            if let recent = training?.recent, !recent.isEmpty {
                ForEach(recent) { ex in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(ex.useCase) · \(ex.approved && ex.consent ? "ready to export" : "draft")\(ex.shieldScan == "block" ? " · blocked by secret check" : "")")
                            .font(.caption).fontWeight(.medium)
                        Text(ex.question).font(.caption).foregroundColor(.secondary)
                    }
                }
            } else {
                Text("No vault examples yet — build a dataset above, or add one by hand.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    @ViewBuilder
    private var runsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Trained models").font(.headline)
            if let runs = training?.runs, !runs.isEmpty {
                ForEach(runs) { run in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(run.outputModel) · \(run.useCase)\(run.promoted ? " · in use" : "")")
                            .font(.caption).fontWeight(.medium)
                        Text(runDetail(run)).font(.caption).foregroundColor(.secondary)
                    }
                }
            } else {
                Text("No trained models yet. Export a dataset, train a model, and its results will be compared here against the model it came from.")
                    .font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func runDetail(_ run: PanelSettingsDetail.TrainingStatus.Run) -> String {
        var parts = ["trained from \(run.baseModel)"]
        if let eval = run.evalScore, let base = run.baseScore {
            parts.append(String(format: "score %.2f vs %.2f before", eval, base))
        }
        if let improvement = run.improvement {
            parts.append(String(format: "%+.2f improvement", improvement))
        }
        return parts.joined(separator: " · ")
    }
}
