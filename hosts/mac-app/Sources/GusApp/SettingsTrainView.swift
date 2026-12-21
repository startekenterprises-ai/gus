import SwiftUI

/// Train Your GUS (v0.97.1) — buttons and a plain form, no
/// Terminal. Glenn's direction 2026-12-21: the CLI is too
/// technical for the average person, and GUS does not grow a
/// terminal UI. The vault lives on this Mac; export writes a
/// dataset file to Downloads that can train a model anywhere,
/// and GUS can load the trained model back.
struct SettingsTrainView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsPaneTitle(text: "Train Your GUS")
            Text("Teach GUS your way of answering. Add examples below, then export them as one training file — train a model anywhere (for example Unsloth on a GPU machine), and GUS can load the trained model back. Your examples stay on this Mac until you export.")
                .font(.callout).foregroundColor(.secondary)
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

    @ViewBuilder
    private var countsSection: some View {
        if let t = training {
            HStack(spacing: 16) {
                Label("\(t.total) examples", systemImage: "list.bullet")
                Label("\(t.approved) approved", systemImage: "checkmark.circle")
                Label("\(t.exportable) ready to export", systemImage: "square.and.arrow.up")
            }
            .font(.callout)
        } else {
            Text("Loading your training examples…")
                .font(.callout).foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private var addSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add an example").font(.headline)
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
            Text("Export training data").font(.headline)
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
                Text("No examples yet — add your first one above.")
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
                Text("No trained models yet. Export your examples, train a model, and its results will be compared here against the model it came from.")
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
