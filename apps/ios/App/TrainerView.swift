import SwiftUI

/// Personal Trainer locked mode + intake (v0.100.53, Glenn
/// 2026-12-31): the Caretaker pattern for fitness.
/// Settings → Locked personas holds Caretaker and
/// Personal Trainer, each Locked / Permissive / Full.
/// Home is face + six big buttons max; Talk and
/// workouts open the full-avatar call. The avatar
/// demos the top-9 exercises (procedural VRM moves;
/// curls and presses are mimed — no dumbbell props
/// yet, said plainly). Camera form check is a
/// snapshot check through the existing Watching
/// vision path — never real-time, never diagnosis.
/// Pain, chest pain, dizziness or trouble breathing:
/// stop and seek help, 911 for urgent symptoms.
/// Check-ins and workout logs save on this device
/// first and post to the configured endeavor board
/// row when connected; the end words say which.

enum TrainerSettings {
    static let enabledKey = "gus.trainer.enabled"
    static let controlLevelKey = "gus.trainer.controlLevel"
    static let trainerNameKey = "gus.trainer.trainerName"
    static let trainerPhoneKey = "gus.trainer.trainerPhone"
    static let trainerFaceTimeKey = "gus.trainer.trainerFaceTime"
    static let boardRowKey = "gus.trainer.boardRowID"
    static let priorPromptKey = "gus.trainer.priorPrompt"
    static let checkInsKey = "gus.trainer.checkIns"
    static let workoutLogsKey = "gus.trainer.workoutLogs"
    static let formCheckKey = "gus.trainer.formCheckConsent"
    static let intakeKey = "gus.trainer.intakeLog"
    static let intakeDoneKey = "gus.trainer.intakeDone"
    /// Coaching style (v0.100.55, Glenn): trainee
    /// picks "pat" (Pat on the back, warm) or "kick"
    /// (Kick in the butt, tough-love funny, drill-
    /// sergeant-lite). Never abusive or shaming;
    /// safety stops are identical in both styles.
    /// Admin can lock the style in Settings.
    static let coachingStyleKey = "gus.trainer.coachingStyle"
    static let coachingStyleLockedKey =
        "gus.trainer.coachingStyleLocked"
    static var coachingStyle: String {
        UserDefaults.standard.string(
            forKey: coachingStyleKey) == "kick" ? "kick" : "pat"
    }
    static var isKickStyle: Bool { coachingStyle == "kick" }
    static var coachingStyleLocked: Bool {
        UserDefaults.standard.bool(
            forKey: coachingStyleLockedKey)
    }
    static var coachingStyleLabel: String {
        isKickStyle ? "Kick in the butt" : "Pat on the back"
    }
    /// Intake answer sets the style, unless the
    /// admin locked it — then the lock wins.
    static func applyIntakeStyle(_ answer: String?) {
        guard !coachingStyleLocked, let answer else { return }
        UserDefaults.standard.set(
            answer.hasPrefix("Kick") ? "kick" : "pat",
            forKey: coachingStyleKey)
    }
    static func encouragementLine(_ index: Int) -> String {
        let lines = isKickStyle
            ? TrainerExercise.kickEncouragement
            : TrainerExercise.encouragement
        return lines[abs(index) % lines.count]
    }
    static func repCheer(_ count: Int) -> String {
        isKickStyle
            ? "\(count). The couch just filed a missing-person report. Keep moving — I'm doing them with you."
            : "\(count) — that's it, keep going, I'm doing them with you."
    }
    static var restLine: String {
        isKickStyle
            ? "Rest. Even drill sergeants hydrate. Breathe — next round when you're ready."
            : "Nice work. Rest a moment — breathe. You've earned it."
    }
    static func workoutStartLine(_ title: String) -> String {
        isKickStyle
            ? "Alright, \(title). Warm up easy, then we work. Your watch may think you're in danger — tell it you're just getting started."
            : "Let's go — \(title). Warm up easy, and remember: you've got this, one rep at a time."
    }
    static var workoutFinishLine: String {
        isKickStyle
            ? "Workout complete. Somewhere, a staircase just got nervous. Great work today."
            : "Workout complete — great work today. Steady steps, that's how progress happens."
    }
    static var checkInDoneLine: String {
        isKickStyle
            ? "Check-in logged. No excuses were harmed in the making of this report."
            : "Check-in logged — thank you for showing up for yourself today."
    }
    static func intakeFieldKey(_ id: String) -> String {
        "gus.trainer.intake.\(id)"
    }
    static func intakeValue(_ id: String) -> String {
        UserDefaults.standard.string(forKey: intakeFieldKey(id)) ?? ""
    }
    static var intakeDone: Bool {
        UserDefaults.standard.bool(forKey: intakeDoneKey)
    }

    static var controlLevel: String {
        UserDefaults.standard.string(forKey: controlLevelKey) ?? "locked"
    }
    static var isFullControl: Bool { controlLevel == "full" }
    static var isPermissive: Bool { controlLevel == "permissive" }
    static var isEnabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }
    /// Admin button toggles (v0.100.54, Glenn):
    /// Caretaker parity — admin enables/disables
    /// each home button; respected on home and on
    /// the in-call pills. Exit always shows.
    static func buttonKey(_ id: String) -> String {
        "gus.trainer.button.\(id).enabled"
    }
    static func buttonEnabled(_ id: String) -> Bool {
        UserDefaults.standard.object(forKey: buttonKey(id)) as? Bool ?? true
    }

    static let questions: [(id: String, text: String, options: [String])] = [
        ("soreness", "How sore are you today?",
         ["Not sore", "A little sore", "Very sore"]),
        ("sleep", "How did you sleep?",
         ["Great", "Okay", "Poorly"]),
        ("energy", "How is your energy?",
         ["High", "Okay", "Low"]),
        ("pain", "Any pain anywhere?",
         ["No pain", "A little", "Yes, it hurts"]),
        ("ready", "Ready to train today?",
         ["Ready", "Easy day please", "Rest day"]),
        ("supplements", "Did you take your supplements?",
         ["Yes", "Not yet", "I don't take supplements"]),
        ("workedOut", "Did you work out today?",
         ["Yes, done", "Not yet", "Rest day today"]),
        ("ateHealthy", "Did you eat healthy today?",
         ["Yes", "Mostly", "Not really"]),
        ("workoutType", "Strength or cardio today?",
         ["Strength", "Cardio", "Both", "Rest day"]),
    ]

    /// Basics only (Glenn): if today's workout was
    /// done through GUS, we already know — don't
    /// re-ask Did you work out today?
    static var gusWorkoutToday: Bool {
        let today = ISO8601DateFormatter().string(from: Date())
            .prefix(10)
        let logs = UserDefaults.standard.stringArray(
            forKey: workoutLogsKey) ?? []
        return logs.contains { $0.hasPrefix(String(today)) }
    }
    static var visibleQuestions:
        [(id: String, text: String, options: [String])] {
        gusWorkoutToday
            ? questions.filter { $0.id != "workedOut" }
            : questions
    }

    /// Trainer intake (Glenn 2026-12-31): the
    /// Caretaker intake/check-in pattern guided to
    /// trainer questions. Choice-first big buttons,
    /// editable later in Settings. Red flags stop
    /// training talk — see a doctor, no diagnosis.
    static let intakeQuestions:
        [(id: String, text: String, options: [String])] = [
        ("goal", "What's your main goal?",
         ["Get stronger", "Lose weight", "Build muscle",
          "Move better / general fitness", "Sport performance"]),
        ("bodyWeight", "Your body weight today (about)?",
         ["Under 130 lb", "130–170 lb", "170–210 lb",
          "210–250 lb", "Over 250 lb", "Prefer not to say"]),
        ("injuries", "Any injuries or pain limits?",
         ["None", "Knees", "Back", "Shoulders",
          "Other — go easy"]),
        ("equipment", "What equipment do you have?",
         ["Bodyweight only", "Dumbbells at home",
          "Home gym", "Full gym"]),
        ("daysAvailable", "How many days a week can you train?",
         ["2 days", "3 days", "4 days", "5 days", "6 days"]),
        ("sessionTime", "How long per session?",
         ["20 minutes", "30–45 minutes", "About an hour",
          "Over an hour"]),
        ("experience", "Your training experience?",
         ["New to this", "Some experience",
          "Experienced", "Returning after a break"]),
        ("redFlags",
         "Any chest pain, dizziness, or trouble breathing when you exert yourself?",
         ["No", "Yes"]),
        ("coachingStyle",
         "How should I coach you — a pat on the back, or a kick in the butt?",
         ["Pat on the back — warm encouragement",
          "Kick in the butt — tough love, make me laugh"]),
        ("supplements", "Do you take supplements?",
         ["Yes, daily", "Sometimes", "No"]),
    ]

    /// Seed the weekly plan from intake answers.
    /// Keyword-safe plan lines so exercise picking
    /// keeps working; red flags seed rest + doctor.
    static func seedPlan(from answers: [String: String]) {
        let days = answers["daysAvailable"] ?? "3 days"
        let equip = answers["equipment"] == "Bodyweight only"
            ? " (bodyweight)" : ""
        var plan: [String: String] = [:]
        for day in weekdays { plan[day] = "Rest" }
        if answers["redFlags"] == "Yes" {
            for day in weekdays {
                plan[day] = "Rest — see your doctor first"
            }
        } else if days.hasPrefix("2") {
            plan["Tuesday"] = "Total body\(equip)"
            plan["Friday"] = "Total body\(equip)"
        } else if days.hasPrefix("4") {
            plan["Monday"] = "Chest and triceps\(equip)"
            plan["Tuesday"] = "Back and biceps\(equip)"
            plan["Thursday"] = "Total body\(equip)"
            plan["Friday"] = "Cardio"
        } else if days.hasPrefix("5") || days.hasPrefix("6") {
            plan = defaultPlan
            if days.hasPrefix("6") { plan["Sunday"] = "Cardio" }
        } else {
            plan["Monday"] = "Total body\(equip)"
            plan["Wednesday"] = "Total body\(equip)"
            plan["Friday"] = "Total body\(equip)"
            plan["Saturday"] = "Cardio"
        }
        for day in weekdays {
            UserDefaults.standard.set(plan[day] ?? "Rest",
                                      forKey: planKey(day))
        }
    }

    /// Weekly plan: one editable line per weekday.
    /// Defaults are Glenn's examples; the trainer (or
    /// the person, direct-to-consumer) edits them in
    /// Settings → Locked personas → Personal Trainer.
    static let weekdays = ["Monday", "Tuesday", "Wednesday",
                           "Thursday", "Friday", "Saturday", "Sunday"]
    static let defaultPlan: [String: String] = [
        "Monday": "Total body",
        "Tuesday": "Back and biceps",
        "Wednesday": "Total body",
        "Thursday": "Back and biceps",
        "Friday": "Chest and triceps",
        "Saturday": "Cardio",
        "Sunday": "Rest",
    ]
    static func planKey(_ day: String) -> String {
        "gus.trainer.plan.\(day.lowercased())"
    }
    static func plan(for day: String) -> String {
        let saved = UserDefaults.standard.string(forKey: planKey(day)) ?? ""
        return saved.isEmpty ? (defaultPlan[day] ?? "Rest") : saved
    }
    static var todayName: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEEE"
        return f.string(from: Date())
    }
    static var todayPlan: String { plan(for: todayName) }

    /// Exercises for a plan line, by keyword; anything
    /// unrecognized gets the total-body set.
    static func exercises(forPlan plan: String) -> [TrainerExercise] {
        let p = plan.lowercased()
        let ids: [String]
        if p.contains("rest") {
            ids = []
        } else if p.contains("cardio") {
            ids = ["jumpingJack", "squat", "lunge", "plank"]
        } else if p.contains("chest") || p.contains("tricep") {
            ids = ["pushUp", "overheadPress", "plank", "bicepCurl"]
        } else if p.contains("back") || p.contains("bicep") {
            ids = ["bicepCurl", "lunge", "gluteBridge", "sitUp"]
        } else {
            ids = ["squat", "pushUp", "lunge", "sitUp", "plank"]
        }
        return ids.compactMap { TrainerExercise.byID($0) }
    }
}

struct TrainerExercise: Identifiable {
    let id: String
    let name: String
    let symbol: String
    let sayPhrase: String
    let formCue: String
    let reps: String

    static let all: [TrainerExercise] = [
        .init(id: "squat", name: "Squat", symbol: "figure.strengthtraining.traditional",
              sayPhrase: "show me a squat",
              formCue: "Feet shoulder-width, sit back like a chair, chest up, knees track over toes.",
              reps: "8–12 reps"),
        .init(id: "pushUp", name: "Push-up", symbol: "figure.strengthtraining.functional",
              sayPhrase: "show me a push-up",
              formCue: "Straight line head to heels, lower with control, press the floor away.",
              reps: "6–12 reps"),
        .init(id: "sitUp", name: "Sit-up / crunch", symbol: "figure.core.training",
              sayPhrase: "show me a sit-up",
              formCue: "Curl all the way up, then lower slowly — no yanking on your neck.",
              reps: "8–15 reps"),
        .init(id: "lunge", name: "Lunge", symbol: "figure.step.training",
              sayPhrase: "show me a lunge",
              formCue: "Long step, both knees bend, torso tall, push through the front heel.",
              reps: "6–10 each side"),
        .init(id: "jumpingJack", name: "Jumping jack", symbol: "figure.jumprope",
              sayPhrase: "show me jumping jacks",
              formCue: "Soft landings, arms all the way up, steady rhythm.",
              reps: "20–30 seconds"),
        .init(id: "plank", name: "Plank", symbol: "figure.pilates",
              sayPhrase: "show me a plank",
              formCue: "Elbows under shoulders, ribs down, straight line, breathe.",
              reps: "20–40 seconds"),
        .init(id: "bicepCurl", name: "Bicep curl", symbol: "dumbbell.fill",
              sayPhrase: "show me a bicep curl",
              formCue: "Elbows pinned to your sides, curl slow, lower slower. (Avatar mimes it — no dumbbell props yet.)",
              reps: "8–12 reps"),
        .init(id: "overheadPress", name: "Overhead press", symbol: "figure.arms.open",
              sayPhrase: "show me an overhead press",
              formCue: "Brace your core, press straight up, don't arch your back. (Avatar mimes it — no dumbbell props yet.)",
              reps: "8–12 reps"),
        .init(id: "gluteBridge", name: "Glute bridge", symbol: "figure.flexibility",
              sayPhrase: "show me a glute bridge",
              formCue: "Drive through your heels, squeeze at the top, lower with control.",
              reps: "10–15 reps"),
    ]
    static func byID(_ id: String) -> TrainerExercise? {
        all.first { $0.id == id }
    }

    /// Motivating coaching (Glenn addendum): warm,
    /// specific, never shaming — the Dog Companion
    /// encouragement pattern for people.
    static let encouragement: [String] = [
        "You've got this — one rep at a time.",
        "Strong work. Steady beats fast.",
        "That's it — nice form, keep breathing.",
        "Halfway there. I'm right here with you.",
        "Great effort. Small steps add up.",
        "Looking strong — finish tall.",
        "Your watch may think you're in danger; I know you're just warming up.",
        "Future you is already grateful. One more rep.",
    ]

    /// Kick-in-the-butt lines (v0.100.55): tough
    /// love with a sense of humor, original lines.
    /// Drill-sergeant-lite — pushes effort, never
    /// shames the person, never abusive.
    static let kickEncouragement: [String] = [
        "Come on — that rep isn't going to do itself. I checked.",
        "Your couch misses you. It can wait.",
        "That was so pretty the mirror asked for an autograph. Again.",
        "Sweat is just your body applauding. Keep going.",
        "One more. Yes, that one. The one you're thinking about skipping.",
        "Legs shaking? Good — that's the sound of progress loading.",
        "Nobody ever regretted the workout they finished. Move.",
        "Your watch thinks you're in danger. Prove it's just cardio.",
    ]
}

enum TrainerStore {
    static func saveLocal(key: String, summary: String) {
        var all = UserDefaults.standard.stringArray(forKey: key) ?? []
        all.append("\(ISO8601DateFormatter().string(from: Date())) \(summary)")
        UserDefaults.standard.set(Array(all.suffix(200)), forKey: key)
    }

    /// Save locally first, then board-post when a row
    /// is configured and connected. Plain words either
    /// way — never faked, never blocking.
    static func record(key: String, summary: String,
                       label: String) async -> String {
        saveLocal(key: key, summary: summary)
        var parts = ["\(label) saved on this device."]
        let rowID = UserDefaults.standard.integer(
            forKey: TrainerSettings.boardRowKey)
        if rowID > 0, BoardSettings.isConnected {
            do {
                _ = try await BoardClient().write(
                    "/post_update",
                    body: ["id": rowID, "text": summary])
                parts.append("Also posted to your endeavor board row, so your trainer can see it.")
            } catch {
                parts.append("The board row did not answer, so it was not posted there yet.")
            }
        } else if rowID > 0 {
            parts.append("The board is not connected, so it was not posted to the board row yet.")
        } else {
            parts.append("No board row is set up, so your trainer can't see it yet — set one in Settings, Locked personas.")
        }
        return parts.joined(separator: " ")
    }
}

struct TrainerView: View {
    @AppStorage(TrainerSettings.enabledKey) private var enabled = false
    @AppStorage(TrainerSettings.trainerNameKey) private var trainerName = ""
    @AppStorage(TrainerSettings.trainerPhoneKey) private var trainerPhone = ""
    @AppStorage(TrainerSettings.trainerFaceTimeKey) private var trainerFaceTime = ""
    @AppStorage(TrainerSettings.coachingStyleKey) private var coachingStyle = "pat"
    @State private var step = -1 // -1 home, -2 workout choice, -3 plan, -4 exercises, 0..<q check-in
    @State private var answers: [String: String] = [:]
    @State private var statusLine = ""
    @State private var showCall = false
    @State private var callWorkoutTitle = ""
    @State private var callWorkoutIDs: [String] = []
    @State private var confirmExit = false
    @State private var showPINEntry = false
    @State private var confirmFailsafe = false
    @State private var intakeStep: Int? = nil
    @State private var intakeAnswers: [String: String] = [:]

    private var trainerLabel: String {
        trainerName.trimmingCharacters(in: .whitespaces).isEmpty
            ? "my trainer" : trainerName
    }
    private var hasTrainerContact: Bool {
        !trainerPhone.trimmingCharacters(in: .whitespaces).isEmpty
            || !trainerFaceTime.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        GeometryReader { geo in
            let portrait = geo.size.height > geo.size.width
            let compact = geo.size.height < 760 || geo.size.width < 500
            let avatarH = portrait ? geo.size.height * 0.28 : 0
            ZStack {
                PersonaAvatarView(
                    face: .boy,
                    side: portrait
                        ? min(geo.size.width * 0.62,
                              geo.size.height * 0.28)
                        : min(geo.size.width, geo.size.height) * 0.92)
                    .frame(width: geo.size.width,
                           height: portrait ? avatarH : geo.size.height,
                           alignment: .top)
                    .frame(width: geo.size.width,
                           height: geo.size.height,
                           alignment: .top)
                    .accessibilityHidden(true)
                Color.black.opacity(0.18).ignoresSafeArea()
                VStack(spacing: compact ? 8 : 16) {
                    if portrait { Color.clear.frame(height: avatarH) }
                    Text("Hi, I'm your AI personal trainer.")
                        .font(.system(size: compact ? 25 : 38, weight: .bold))
                        .foregroundColor(.white).shadow(radius: 6)
                        .multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.7)
                    if let iStep = intakeStep {
                        intakeStepView(iStep, compact: compact)
                    } else if step == -2 {
                        workoutChoice(compact: compact)
                    } else if step == -3 {
                        planStep(compact: compact)
                    } else if step == -4 {
                        exerciseStep(compact: compact)
                    } else if step < 0 {
                        homeButtons(compact: compact)
                    } else if step < TrainerSettings.visibleQuestions.count {
                        checkInStep(compact: compact)
                    } else {
                        doneStep(compact: compact)
                    }
                    if !statusLine.isEmpty {
                        Text(statusLine)
                            .font(.system(size: compact ? 18 : 22))
                            .foregroundColor(.white).shadow(radius: 4)
                            .multilineTextAlignment(.center)
                            .lineLimit(6).minimumScaleFactor(0.7)
                    }
                    Spacer(minLength: 0)
                    Text("General fitness encouragement, not medical advice. Pain, chest pain, dizziness or trouble breathing: stop and seek help — call 911 for anything urgent.")
                        .font(.system(size: compact ? 12 : 14))
                        .foregroundColor(.white.opacity(0.9)).shadow(radius: 4)
                        .multilineTextAlignment(.center)
                        .lineLimit(3).minimumScaleFactor(0.8)
                    exitButton
                }
                .padding(compact ? 16 : 28)
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .onAppear {
            if let starter = LocalBrain.starter(id: "personal-trainer") {
                let defaults = UserDefaults.standard
                if defaults.string(forKey: TrainerSettings.priorPromptKey) == nil,
                   LocalBrain.customPrompt != starter.effectivePrompt {
                    defaults.set(LocalBrain.customPrompt ?? "",
                                 forKey: TrainerSettings.priorPromptKey)
                }
                LocalBrain.customPrompt = starter.effectivePrompt
                if let voice = KokoroVoice.all.first(
                    where: { $0.id == starter.assignedVoiceID }) {
                    KokoroVoice.selected = voice
                }
            }
        }
        .fullScreenCover(isPresented: $showCall) {
            CallView(autoStart: true,
                     caretakerLocked: !TrainerSettings.isFullControl,
                     caretakerPermissive: TrainerSettings.isPermissive,
                     trainerTalk: true,
                     trainerWorkoutTitle: callWorkoutTitle,
                     trainerWorkoutIDs: callWorkoutIDs)
        }
        .sheet(isPresented: $showPINEntry) {
            CaretakerPINEntryView { exitMode() }
        }
        .confirmationDialog(
            "Exit Personal Trainer Mode? Settings → Locked personas can turn it back on.",
            isPresented: $confirmExit, titleVisibility: .visible
        ) {
            Button("Exit Personal Trainer Mode", role: .destructive) { exitMode() }
            Button("Stay", role: .cancel) {}
        }
        .confirmationDialog(
            "Forgot the PIN? This clears the PIN and exits Personal Trainer Mode. The reset is noted on this device.",
            isPresented: $confirmFailsafe, titleVisibility: .visible
        ) {
            Button("Clear PIN and exit", role: .destructive) {
                CaretakerPIN.clear()
                UserDefaults.standard.set(
                    "PIN reset by 10-second hold \(ISO8601DateFormatter().string(from: Date()))",
                    forKey: "gus.caretaker.pinResetNote")
                exitMode()
            }
            Button("Stay", role: .cancel) {}
        }
    }

    private func exitMode() {
        let defaults = UserDefaults.standard
        if let prior = defaults.string(
            forKey: TrainerSettings.priorPromptKey) {
            LocalBrain.customPrompt = prior.isEmpty ? nil : prior
            defaults.removeObject(forKey: TrainerSettings.priorPromptKey)
        }
        enabled = false
    }

    private var exitButton: some View {
        Button("Trainer setup / Exit Personal Trainer Mode") {
            if CaretakerPIN.isSet { showPINEntry = true }
            else { confirmExit = true }
        }
        .font(.system(size: 18, weight: .semibold))
        .foregroundColor(.white).shadow(radius: 4)
        .onLongPressGesture(minimumDuration: 10) {
            confirmFailsafe = true
        }
    }

    @ViewBuilder
    private func homeButtons(compact: Bool) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())],
                  spacing: compact ? 10 : 16) {
            if TrainerSettings.buttonEnabled("talk") { bigButton("Talk with AI Personal Trainer",
                      symbol: "waveform.circle.fill", compact: compact) {
                callWorkoutTitle = ""; callWorkoutIDs = []
                showCall = true
            } }
            if TrainerSettings.buttonEnabled("checkin") { bigButton("I'm ready — daily check-in",
                      symbol: "list.bullet.clipboard", compact: compact) {
                answers = [:]; statusLine = ""; step = 0
            } }
            if TrainerSettings.buttonEnabled("workout") { bigButton("Do a workout?", symbol: "figure.run",
                      compact: compact) { step = -2 } }
            if TrainerSettings.buttonEnabled("exercises") { bigButton("Show me an exercise", symbol: "figure.strengthtraining.traditional",
                      compact: compact) { step = -4 } }
            if TrainerSettings.buttonEnabled("plan") { bigButton("Today's plan", symbol: "calendar",
                      subtitle: "\(TrainerSettings.todayName): \(TrainerSettings.todayPlan)",
                      compact: compact) { step = -3 } }
            if hasTrainerContact && TrainerSettings.buttonEnabled("trainerContact") {
                bigButton("Call/text \(trainerLabel)", symbol: "phone.fill",
                          compact: compact) { openTrainerContact() }
            }
        }
        if TrainerSettings.buttonEnabled("intake") {
        Button(TrainerSettings.intakeDone
               ? "Update trainer intake"
               : "Trainer intake — tell me about you") {
            intakeAnswers = [:]; statusLine = ""; intakeStep = 0
        }
        .font(.system(size: compact ? 17 : 20, weight: .semibold))
        .foregroundColor(.white).shadow(radius: 4)
        .frame(minHeight: 48)
        }
        coachingStylePicker(compact: compact)
        if !hasTrainerContact {
            Text("No human trainer contact set up — add one in Settings, Locked personas, and a call/text button appears here.")
                .font(.system(size: compact ? 14 : 17))
                .foregroundColor(.white.opacity(0.9)).shadow(radius: 4)
                .multilineTextAlignment(.center)
        }
    }

    /// Quick coaching-style toggle (v0.100.55):
    /// trainee picks warm or tough-love funny,
    /// any time — unless the admin locked it.
    @ViewBuilder
    private func coachingStylePicker(compact: Bool) -> some View {
        if TrainerSettings.coachingStyleLocked {
            Text("Coaching style: \(TrainerSettings.coachingStyleLabel) (set by your trainer)")
                .font(.system(size: compact ? 15 : 18, weight: .semibold))
                .foregroundColor(.white).shadow(radius: 4)
        } else {
            HStack(spacing: 10) {
                styleButton("Pat on the back", value: "pat",
                            symbol: "hand.thumbsup.fill",
                            compact: compact)
                styleButton("Kick in the butt", value: "kick",
                            symbol: "flame.fill", compact: compact)
            }
        }
    }

    private func styleButton(_ title: String, value: String,
                             symbol: String, compact: Bool) -> some View {
        Button {
            coachingStyle = value
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: compact ? 15 : 18, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .foregroundColor(coachingStyle == value
                    ? .black : .white)
                .background(coachingStyle == value
                    ? Color.yellow : Color.black.opacity(0.4))
                .cornerRadius(24)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func workoutChoice(compact: Bool) -> some View {
        Text("Do a workout?")
            .font(.system(size: compact ? 28 : 36, weight: .bold))
            .foregroundColor(.white).shadow(radius: 6)
        let planned = TrainerSettings.exercises(
            forPlan: TrainerSettings.todayPlan)
        if planned.isEmpty {
            Text("Today is a rest day on your plan. Rest is training too — or pick an easy ad-hoc session.")
                .font(.system(size: compact ? 20 : 26))
                .foregroundColor(.white).shadow(radius: 6)
                .multilineTextAlignment(.center)
        } else {
            choiceButton("Today's planned workout — \(TrainerSettings.todayPlan)",
                         symbol: "calendar.badge.checkmark") {
                startWorkout(title: TrainerSettings.todayPlan,
                             exercises: planned)
            }
        }
        choiceButton("Ad-hoc workout — total body",
                     symbol: "figure.run") {
            startWorkout(title: "Ad-hoc total body",
                         exercises: TrainerSettings.exercises(
                            forPlan: "Total body"))
        }
        coachingStylePicker(compact: compact)
        choiceButton("Ad-hoc — cardio", symbol: "heart.fill") {
            startWorkout(title: "Ad-hoc cardio",
                         exercises: TrainerSettings.exercises(
                            forPlan: "Cardio"))
        }
        Button("Back") { step = -1 }
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(.white).shadow(radius: 4)
            .frame(minHeight: 52)
    }

    private func startWorkout(title: String,
                              exercises: [TrainerExercise]) {
        callWorkoutTitle = title
        callWorkoutIDs = exercises.map { $0.id }
        step = -1
        showCall = true
    }

    @ViewBuilder
    private func planStep(compact: Bool) -> some View {
        Text("Your week")
            .font(.system(size: compact ? 28 : 36, weight: .bold))
            .foregroundColor(.white).shadow(radius: 6)
        ScrollView {
            VStack(spacing: 10) {
                ForEach(TrainerSettings.weekdays, id: \.self) { day in
                    HStack {
                        Text(day)
                            .font(.system(size: 20, weight:
                                day == TrainerSettings.todayName
                                    ? .bold : .regular))
                        Spacer()
                        Text(TrainerSettings.plan(for: day))
                            .font(.system(size: 20))
                            .multilineTextAlignment(.trailing)
                    }
                    .foregroundColor(.white).shadow(radius: 4)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color.black.opacity(0.35))
                    .cornerRadius(14)
                }
                Text("Your trainer sets this — or you do, direct. Edit it in Settings, Locked personas, Personal Trainer.")
                    .font(.system(size: 16))
                    .foregroundColor(.white.opacity(0.9)).shadow(radius: 4)
                    .multilineTextAlignment(.center)
            }
        }
        Button("Back") { step = -1 }
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(.white).shadow(radius: 4)
            .frame(minHeight: 52)
    }

    @ViewBuilder
    private func exerciseStep(compact: Bool) -> some View {
        Text("Show me an exercise")
            .font(.system(size: compact ? 28 : 36, weight: .bold))
            .foregroundColor(.white).shadow(radius: 6)
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible()),
                                GridItem(.flexible()),
                                GridItem(.flexible())],
                      spacing: 10) {
                ForEach(TrainerExercise.all) { exercise in
                    bigButton(exercise.name, symbol: exercise.symbol,
                              subtitle: exercise.reps, compact: true) {
                        startWorkout(title: exercise.name,
                                     exercises: [exercise])
                    }
                }
            }
        }
        Button("Back") { step = -1 }
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(.white).shadow(radius: 4)
            .frame(minHeight: 52)
    }

    @ViewBuilder
    private func checkInStep(compact: Bool) -> some View {
        let question = TrainerSettings.visibleQuestions[step]
        Text("Check-in \(step + 1) of \(TrainerSettings.visibleQuestions.count)")
            .font(.headline).foregroundColor(.white).shadow(radius: 4)
        Text(question.text)
            .font(.system(size: compact ? 28 : 36, weight: .semibold))
            .foregroundColor(.white).shadow(radius: 6)
            .multilineTextAlignment(.center)
            .lineLimit(3).minimumScaleFactor(0.7)
        ScrollView {
            VStack(spacing: 14) {
                ForEach(question.options, id: \.self) { option in
                    choiceButton(option, symbol: "hand.tap.fill") {
                        answers[question.id] = option
                        if step + 1 < TrainerSettings.visibleQuestions.count {
                            step += 1
                        } else {
                            finishCheckIn()
                        }
                    }
                }
            }
            .padding(.vertical, 4)
        }
        Button("Stop check-in") { step = -1 }
            .font(.system(size: 22, weight: .semibold))
            .foregroundColor(.white).shadow(radius: 4)
            .frame(minHeight: 52)
    }

    private func finishCheckIn() {
        step = TrainerSettings.visibleQuestions.count
        var saved = answers
        if TrainerSettings.gusWorkoutToday {
            saved["workedOut"] = "Yes, done (with GUS)"
        }
        let parts = TrainerSettings.questions.compactMap { q -> String? in
            guard let a = saved[q.id] else { return nil }
            return "\(q.text) \(a)."
        }
        var summary = "Trainer check-in: " + parts.joined(separator: " ")
        if saved["pain"] == "Yes, it hurts" {
            summary += " Pain reported — rest and seek medical guidance; no workout pushed."
        }
        if saved["ready"] == "Rest day" {
            summary += " Rest day chosen."
        }
        summary += " Coaching style: \(TrainerSettings.coachingStyleLabel)."
        if (saved["workedOut"] ?? "").hasPrefix("Yes, done") {
            summary += " Workout done today — strong work."
        }
        Task {
            statusLine = await TrainerStore.record(
                key: TrainerSettings.checkInsKey,
                summary: summary, label: "Check-in")
            if saved["pain"] == "Yes, it hurts" {
                statusLine += " You said something hurts — please rest it and talk to your clinician or trainer before training."
            }
        }
    }

    @ViewBuilder
    private func intakeStepView(_ iStep: Int,
                                compact: Bool) -> some View {
        if iStep < TrainerSettings.intakeQuestions.count {
            let question = TrainerSettings.intakeQuestions[iStep]
            Text("Trainer intake \(iStep + 1) of \(TrainerSettings.intakeQuestions.count)")
                .font(.headline).foregroundColor(.white).shadow(radius: 4)
            Text(question.text)
                .font(.system(size: compact ? 28 : 36, weight: .semibold))
                .foregroundColor(.white).shadow(radius: 6)
                .multilineTextAlignment(.center)
                .lineLimit(4).minimumScaleFactor(0.7)
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(question.options, id: \.self) { option in
                        choiceButton(option, symbol: "hand.tap.fill") {
                            intakeAnswers[question.id] = option
                            if iStep + 1 < TrainerSettings.intakeQuestions.count {
                                intakeStep = iStep + 1
                            } else {
                                finishIntake()
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            Button("Stop intake") { intakeStep = nil }
                .font(.system(size: 22, weight: .semibold))
                .foregroundColor(.white).shadow(radius: 4)
                .frame(minHeight: 52)
        } else {
            Text(intakeAnswers["redFlags"] == "Yes"
                 ? "Thank you for telling me. Chest pain, dizziness or trouble breathing with exertion means stop and see your doctor before training — I won't push workouts until a clinician clears you. Your plan is set to rest for now."
                 : "Thank you — your weekly plan is seeded from your answers. Edit anything later in Settings, Locked personas, Personal Trainer.")
                .font(.system(size: compact ? 22 : 28))
                .foregroundColor(.white).shadow(radius: 6)
                .multilineTextAlignment(.center)
            bigButton("Back", symbol: "house.fill", compact: compact) {
                intakeStep = nil
            }
        }
    }

    private func finishIntake() {
        intakeStep = TrainerSettings.intakeQuestions.count
        let saved = intakeAnswers
        let defaults = UserDefaults.standard
        for (id, value) in saved {
            defaults.set(value,
                         forKey: TrainerSettings.intakeFieldKey(id))
        }
        defaults.set(true, forKey: TrainerSettings.intakeDoneKey)
        TrainerSettings.applyIntakeStyle(saved["coachingStyle"])
        TrainerSettings.seedPlan(from: saved)
        let parts = TrainerSettings.intakeQuestions.compactMap {
            q -> String? in
            guard let a = saved[q.id] else { return nil }
            return "\(q.text) \(a)."
        }
        var summary = "Trainer intake: " + parts.joined(separator: " ")
        if !trainerName.trimmingCharacters(in: .whitespaces).isEmpty {
            summary += " Human trainer: \(trainerName)."
        }
        summary += " Weekly plan seeded from intake (\(saved["daysAvailable"] ?? "3 days"))."
        if saved["redFlags"] == "Yes" {
            summary += " RED FLAG reported (chest pain/dizziness/breathing) — rest seeded, see doctor before training, no diagnosis."
        }
        Task {
            statusLine = await TrainerStore.record(
                key: TrainerSettings.intakeKey,
                summary: summary, label: "Intake")
        }
    }

    @ViewBuilder
    private func doneStep(compact: Bool) -> some View {
        Text("\(TrainerSettings.checkInDoneLine) The note below says where this check-in went.")
            .font(.system(size: compact ? 24 : 30))
            .foregroundColor(.white).shadow(radius: 6)
            .multilineTextAlignment(.center)
        bigButton("Back", symbol: "house.fill", compact: compact) {
            step = -1
        }
    }

    private func choiceButton(_ title: String, symbol: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 26, weight: .bold))
                .lineLimit(2).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, minHeight: 70)
        }
        .buttonStyle(.borderedProminent)
    }

    private func bigButton(_ title: String, symbol: String,
                           subtitle: String? = nil, compact: Bool,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                    .font(.system(size: compact ? 20 : 26, weight: .semibold))
                Text(title)
                    .font(.system(size: compact ? 19 : 27, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .lineLimit(2).minimumScaleFactor(0.72)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: compact ? 12 : 16))
                        .multilineTextAlignment(.center)
                        .lineLimit(2).minimumScaleFactor(0.75)
                }
            }
            .foregroundColor(.white)
            .padding(.horizontal, 8).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: compact ? 62 : 82)
            .background(Color.accentColor)
            .cornerRadius(18)
        }
        .buttonStyle(.plain)
    }

    private func openTrainerContact() {
        let ft = trainerFaceTime.trimmingCharacters(in: .whitespaces)
        let ph = trainerPhone.trimmingCharacters(in: .whitespaces)
        if !ft.isEmpty {
            openURL("facetime://\(ft)")
        } else if !ph.isEmpty {
            let body = "Hi, checking in from my AI Personal Trainer."
            let encoded = body.addingPercentEncoding(
                withAllowedCharacters: .urlQueryAllowed) ?? body
            openURL("sms:\(ph.filter { $0.isNumber || $0 == "+" })&body=\(encoded)")
        }
    }

    private func openURL(_ string: String) {
        guard let url = URL(string: string) else { return }
        UIApplication.shared.open(url) { _ in }
    }
}

/// Settings → Locked personas → Personal Trainer.
struct TrainerSettingsSection: View {
    @AppStorage(TrainerSettings.enabledKey) private var enabled = false
    @AppStorage(TrainerSettings.controlLevelKey) private var controlLevel = "locked"
    @AppStorage(TrainerSettings.trainerNameKey) private var trainerName = ""
    @AppStorage(TrainerSettings.trainerPhoneKey) private var trainerPhone = ""
    @AppStorage(TrainerSettings.trainerFaceTimeKey) private var trainerFaceTime = ""
    @AppStorage(TrainerSettings.boardRowKey) private var boardRowID = 0
    @AppStorage(TrainerSettings.formCheckKey) private var formCheck = false
    @AppStorage("gus.trainer.button.talk.enabled") private var showTalk = true
    @AppStorage("gus.trainer.button.checkin.enabled") private var showCheckIn = true
    @AppStorage("gus.trainer.button.workout.enabled") private var showWorkout = true
    @AppStorage("gus.trainer.button.exercises.enabled") private var showExercises = true
    @AppStorage("gus.trainer.button.plan.enabled") private var showPlan = true
    @AppStorage("gus.trainer.button.intake.enabled") private var showIntake = true
    @AppStorage("gus.trainer.button.trainerContact.enabled") private var showTrainerContact = true
    @AppStorage(TrainerSettings.coachingStyleKey) private var coachingStyle = "pat"
    @AppStorage(TrainerSettings.coachingStyleLockedKey) private var coachingStyleLocked = false
    @State private var planDrafts: [String: String] = [:]
    @State private var intakeDrafts: [String: String] = [:]
    @State private var deleted = false

    var body: some View {
        Section {
            Toggle("Personal Trainer Mode (locked)", isOn: $enabled)
            Picker("Control level", selection: $controlLevel) {
                Text("Locked").tag("locked")
                Text("Permissive").tag("permissive")
                Text("Full control").tag("full")
            }
            Text("Same three levels as Caretaker. Locked: Talk/workout basics only — Camera on/off, Front/back, Mute, End, plus the workout card. Permissive adds vision modes and the Moves sheet. Full control is normal GUS starting as the Personal Trainer. Exit always shows; the shared family/trainer PIN gates exit when set, with the 10-second hold failsafe.")
                .font(.caption).foregroundColor(.secondary)
            Text("Buttons the admin allows (Caretaker parity): hide any home button below; hidden buttons also leave the in-call pills during Talk. Exit always shows.")
                .font(.caption).foregroundColor(.secondary)
            Toggle("Show Talk button", isOn: $showTalk)
            Toggle("Show daily check-in button", isOn: $showCheckIn)
            Toggle("Show Do a workout button", isOn: $showWorkout)
            Toggle("Show exercise demos button", isOn: $showExercises)
            Toggle("Show Today's plan button", isOn: $showPlan)
            Toggle("Show trainer intake button", isOn: $showIntake)
            Toggle("Show call/text trainer button", isOn: $showTrainerContact)
            Picker("Coaching style", selection: $coachingStyle) {
                Text("Pat on the back — warm encouragement").tag("pat")
                Text("Kick in the butt — tough love, funny").tag("kick")
            }
            Toggle("Admin locks coaching style", isOn: $coachingStyleLocked)
            Text("The trainee picks their coaching style here, in trainer intake, or with the quick toggle on the Trainer home and workout screens. Kick in the butt is drill-sergeant-lite with a sense of humor — it pushes effort, never shames or insults, and every safety stop (pain, chest pain, dizziness, trouble breathing: stop, seek help, 911) is identical in both styles. Lock it and the trainee toggles hide; the style set here wins.")
                .font(.caption).foregroundColor(.secondary)
            Text("Home: Talk with AI Personal Trainer, I'm ready — daily check-in (soreness, sleep, energy, pain, ready to train), Do a workout? (today's planned session or ad-hoc), Show me an exercise (top 9 demos), Today's plan, and Call/text my trainer when a contact is set below. No nurse or family buttons — this is the trainer surface.")
                .font(.caption).foregroundColor(.secondary)
            ForEach(TrainerSettings.weekdays, id: \.self) { day in
                TextField("\(day) plan", text: Binding(
                    get: { planDrafts[day] ?? TrainerSettings.plan(for: day) },
                    set: { value in
                        planDrafts[day] = value
                        UserDefaults.standard.set(
                            value, forKey: TrainerSettings.planKey(day))
                    }))
                    .autocorrectionDisabled()
            }
            Text("Weekly plan, one line per day. Defaults: Mon/Wed total body, Tue/Thu back and biceps, Fri chest and triceps, Sat cardio, Sun rest. A human trainer sets this for their client, or the person picks their own direct-to-consumer — same screen either way. Keywords pick the exercises: total body, chest/triceps, back/biceps, cardio, rest.")
                .font(.caption).foregroundColor(.secondary)
            TextField("Human trainer name (optional)", text: $trainerName)
            TextField("Human trainer phone (for texts)", text: $trainerPhone)
                .keyboardType(.phonePad).autocorrectionDisabled()
            TextField("Human trainer FaceTime email (optional)", text: $trainerFaceTime)
                .keyboardType(.emailAddress).autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            Text("With a contact set, home shows Call/text my trainer (FaceTime email wins for calls, phone for texts). With none set, the button hides and home says so plainly.")
                .font(.caption).foregroundColor(.secondary)
            TextField("Endeavor board row number (0 = none)", text: Binding(
                get: { boardRowID == 0 ? "" : String(boardRowID) },
                set: { boardRowID = Int($0.filter { $0.isNumber }) ?? 0 }))
                .keyboardType(.numberPad)
            Text("Check-ins and finished workouts save on this device first, then post to this board row when the board is connected, so the trainer sees the week tracked. The end card says posted or saved-only in plain words.")
                .font(.caption).foregroundColor(.secondary)
            Text("Trainer intake — editable any time. The intake flow on the Trainer home screen asks: goal, body weight, injuries/pain limits, equipment, days and time available, experience, red flags (chest pain, dizziness, trouble breathing — stop and see a doctor, never diagnosis), and supplements. Finishing seeds the weekly plan above from the answers; daily check-in also asks Did you take your supplements? and Did you work out today?")
                .font(.caption).foregroundColor(.secondary)
            ForEach(TrainerSettings.intakeQuestions, id: \.id) { q in
                TextField(q.text, text: Binding(
                    get: { intakeDrafts[q.id]
                        ?? TrainerSettings.intakeValue(q.id) },
                    set: { value in
                        intakeDrafts[q.id] = value
                        UserDefaults.standard.set(
                            value,
                            forKey: TrainerSettings.intakeFieldKey(q.id))
                    }))
                    .autocorrectionDisabled()
            }
            Toggle("Allow camera form check (snapshot)", isOn: $formCheck)
            Text("During a workout, Form check grabs camera snapshots through Watching and the AI comments on technique — for example a sit-up not coming all the way up. It is a snapshot check, not real-time video, frames aren't saved, and it is coaching feedback, never diagnosis. Off means the camera never starts for form check.")
                .font(.caption).foregroundColor(.secondary)
            Button("Delete trainer intake, check-ins and workout logs",
                   role: .destructive) {
                UserDefaults.standard.removeObject(
                    forKey: TrainerSettings.checkInsKey)
                UserDefaults.standard.removeObject(
                    forKey: TrainerSettings.workoutLogsKey)
                UserDefaults.standard.removeObject(
                    forKey: TrainerSettings.intakeKey)
                UserDefaults.standard.removeObject(
                    forKey: TrainerSettings.intakeDoneKey)
                for q in TrainerSettings.intakeQuestions {
                    UserDefaults.standard.removeObject(
                        forKey: TrainerSettings.intakeFieldKey(q.id))
                }
                deleted = true
            }
            if deleted {
                Text("Deleted on this device. Anything already posted to the board row stays there.")
                    .font(.caption).foregroundColor(.secondary)
            }
        } header: {
            Text("Personal Trainer")
        }
    }
}
