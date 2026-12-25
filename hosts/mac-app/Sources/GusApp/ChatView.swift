import AVFoundation
import SwiftUI

/// The transcript's bottom sentinel frame (v0.91.4),
/// reported in the scroll view's named coordinate space so
/// the view can tell "reading history" from "at the
/// latest" — the jump-to-bottom arrow's whole input. A
/// preference key because the deployment target (macOS 14)
/// predates onScrollGeometryChange.
private struct ChatBottomFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

/// THE Call button — one view, one source of truth, and the
/// ONLY Call button in the app. It lives in the window's top
/// bar, next to Invite (GUI polish, 2026-11-16 — the operator's
/// layout call, matching the Muse app's arrangement). History:
/// through 0.9.8 the top bar carried a second copy; v0.9.9
/// removed it and kept the composer's, because two working
/// Call buttons confused more than they helped. That rule —
/// exactly one — still stands; only the seat changed, and the
/// composer's copy is gone. The label, the icon, the action,
/// and the (absence of a) disabled condition live here and
/// nowhere else. In a call the button is End Call (the
/// hang-up); out of one it is Call (the preflight + session
/// start, in the model). There is no state in which it is
/// disabled: a call that can't start says why in the notice
/// rather than greying the button. The in-call strip (Mute,
/// Shield chip) is unaffected — it still renders in ChatView
/// while a call is open.
struct VoiceCallButton: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        if model.voiceInCall {
            Button {
                model.endVoiceCall()
            } label: {
                Label("End Call", systemImage: "phone.down.fill")
                    .font(.callout)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.red))
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .help("End the call — the microphone closes with it")
        } else {
            Button {
                model.startVoiceCall()
            } label: {
                Label("Call", systemImage: "phone.fill")
                    .font(.callout)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(GusTheme.navy))
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .help("Call GUS — a live voice call. The microphone is on only while the call is open; the words go through the same pipeline as a typed message.")
        }
    }
}

/// Chat — the home screen. Renders the same durable transcript the
/// web panel renders (chat.jsonl via /api/chat/history): the
/// operator's messages and GUS's delivered replies — the
/// CONVERSATION, and (v0.12.0) only the conversation. Through
/// v0.11.1 the transcript also carried a status line per job and
/// the secure log sat in a block under it; Glenn's verdict was
/// that the two together flooded the chat and taxed the window.
/// Both are gone from here: per-job settlement lines no longer
/// render as transcript entries, and the secure log lives in
/// the Jobs section at full size. What remains is ONE slim
/// live-status strip above the composer carrying the newest
/// log line. v0.14.5 (the operator's call): tapping the strip
/// expands the log IN PLACE as a bounded panel — the same
/// SecureLogView, filters and all, in a hard-capped slot above
/// the composer; the Jobs section keeps the full-size log and
/// gains export.
/// Submitting goes through POST /api/chat — the panel-chat
/// channel adapter — so a message from this window is scanned,
/// classified, capped, and receipted exactly like one from
/// Telegram. Pending approvals for chat jobs appear as cards
/// above the composer and resolve through the same panel
/// endpoints as every other surface.
struct ChatView: View {
    @ObservedObject var model: DesktopModel
    /// The Mac camera (v0.90.7), observed directly so
    /// the stage itself can grow when the camera fills
    /// it (no-avatar) — an overlay alone cannot resize
    /// its parent.
    @ObservedObject private var camera: MacCameraController

    init(model: DesktopModel) {
        self.model = model
        _camera = ObservedObject(wrappedValue: model.camera)
    }

    @FocusState private var composerFocused: Bool
    /// v0.96.3: expanded composer (Glenn field feedback —
    /// the typing area was a bit small for long messages).
    /// Persisted; auto-grow handles the everyday case.
    @AppStorage("gus.composer.expanded") private var composerExpanded = false
    /// The live-status strip's visibility — one UserDefaults
    /// switch (default ON: security-first, the record is the
    /// product). The key predates the strip: through v0.11.1 it
    /// bound the in-chat secure log, and the operator's choice
    /// carries over rather than resetting. The same switch
    /// lives in the Jobs log's header and in Settings →
    /// General. Hiding never stops the recording; it only
    /// closes the window onto it.
    @AppStorage("gus.secureLogVisible") private var secureLogVisible = true
    /// v0.79.0: the 3D-avatar switch — the same key the
    /// iPhone's Settings → Voice writes (each app keeps
    /// its own defaults; the words and the key match).
    /// The Identity tab's avatar block carries the toggle.
    @AppStorage("gus.avatar.vrm3d") private var vrmAvatar = false
    /// v0.83.0: no-avatar mode — the same key and
    /// words the iPhone carries (each app keeps its
    /// own defaults). Hidden, the stage collapses to
    /// a bring-him-back row and the transcript takes
    /// the window — unless the camera is on (v0.90.7),
    /// when the camera fills the stage the way the
    /// phone's does.
    @AppStorage("gus.avatar.hidden") private var avatarHidden = false
    /// Eye reflection (v0.90.5 on the phone, parity
    /// v0.90.7): the camera window moves into the
    /// avatar's pupils — two small circular reflections
    /// over his eyes. An OPTION, off by default; off
    /// is the PiP exactly as before. The pair drags
    /// together to sit on the actual eyes and clicks
    /// larger/smaller, the PiP's own gestures; like the
    /// PiP's, the offsets are session state, not
    /// persisted. The toggle itself persists, under
    /// the phone's key.
    @AppStorage("gus.camera.eyeReflection") private var eyeReflection = false
    /// Avatar framing (v0.92.0): Face / Upper body /
    /// Full body, the phone's key and words.
    @AppStorage("gus.avatar.framing") private var avatarFraming = "upper"
    @State private var framingBeforeEye: String? = nil
    private func toggleEyeReflection() {
        if eyeReflection {
            eyeReflection = false
            if let prior = framingBeforeEye { avatarFraming = prior }
            framingBeforeEye = nil
        } else {
            framingBeforeEye = avatarFraming
            avatarFraming = "face"
            eyeReflection = true
        }
    }
    /// The self-view PiP's place and size (v0.90.7) —
    /// drag to move, click to pop larger, the phone's
    /// gestures. Session state like the stage size.
    @State private var pipOffset: CGSize = .zero
    @State private var pipLarge = false
    /// v0.84.0: hide transcript in calls — the same key
    /// and words the iPhone carries. While a call is
    /// live the chat transcript folds to a slim row and
    /// the stage takes the window; outside a call the
    /// transcript is the home screen and always shows.
    /// The words still land in the chat either way.
    @AppStorage("gus.transcript.hidden") private var transcriptHidden = false
    /// v0.14.5: the strip expands in place into the bounded
    /// log panel (the operator's call: the log visible from
    /// chat again, but never the whole page). Session state,
    /// not a setting — every launch starts collapsed, on the
    /// one-line strip.
    @State private var logPanelExpanded = false
    /// v0.81.0: the in-call stage's size — Glenn's
    /// call-screen direction (2026-12-10): the avatar
    /// owns the call screen, the way the phone's does,
    /// instead of riding as a strip under the
    /// transcript. False is the large stage (the
    /// default every call opens on); true shrinks it
    /// to a thumbnail row and hands the room back to
    /// the transcript. Session state, reset when the
    /// call ends — the next call opens large again.
    @State private var callStageThumbnail = false
    /// v0.81.0: the call control bar under the stage
    /// starts collapsed to one thin summary line, so
    /// the stage and the transcript keep the window;
    /// a click opens the brain/mode words and (since
    /// v0.82.0) the shared vision controls.
    /// Session state like the stage size — never a
    /// setting, and every call starts collapsed.
    @State private var callControlsExpanded = false
    /// v0.82.0: the pin-a-task sheet and its draft —
    /// opened by the vision row's Pin segment, seeded
    /// with the standing task so re-pinning it (or
    /// amending its words) starts from what is pinned.
    /// Session state; the pin itself persists in the
    /// model, never here.
    @State private var showPinSheet = false
    /// The mid-call voice switcher sheet (v0.91.3): the
    /// call strip's Voice button opens the speaking
    /// engine's voices over the live call; picking one
    /// switches it in place (DesktopModel
    /// .switchCallVoice) and closes the sheet — the
    /// call underneath never pauses.
    @State private var showVoiceSwitcher = false
    @State private var pinDraft = ""
    /// The pin sheet's field focus (v0.85.0): Esc (the
    /// Cancel shortcut) or a click away resigns it.
    @FocusState private var pinFocused: Bool
    /// Jump-to-bottom (v0.91.4): whether the transcript is
    /// at (or near) the latest message, from the bottom
    /// sentinel's frame; how many messages arrived while it
    /// wasn't (the arrow's badge); and a one-shot force for
    /// the operator's own send, which always lands in view.
    /// While scrolled up, new replies no longer yank the
    /// history away.
    @State private var chatAtBottom = true
    @State private var chatUnseenCount = 0
    @State private var chatForceScroll = false

    var body: some View {
        VStack(spacing: 0) {
            if !model.reachable {
                Text("GUS isn't answering on the local panel yet. If the services are stopped, choose Start GUS from the menu bar — this view fills in on its own when the control plane responds.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GusTheme.surfaceMuted)
            }
            // v0.43.0: the persona strip — who is on, at the
            // top of the conversation, and the picker
            // itself (PersonaViews.swift): the active
            // persona's face ringed, a tap away from
            // switching. The same component the Identity
            // tab hosts in full; here it rides compact.
            PersonaStripView(model: model, compact: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
            pinBar
            Divider()
            // v0.81.0: the call screen, avatar-dominant
            // (Glenn's direction, 2026-12-10 — iPhone and
            // Mac together, no platform drift): while a
            // call is live the stage leads, the status
            // strip and the collapsible control bar sit
            // under it, and the transcript carries on
            // below — visible, not replaced. Through
            // v0.80.x the strip (and, under the 3D
            // switch, the stage) trailed UNDER the
            // transcript, which made the call read as a
            // footnote to the chat; now the call is the
            // screen and the chat is its record.
            if model.voiceInCall && model.callPopoutMode == .full {
                callStage
                Divider()
                callStatusStrip
                Divider()
                callControlBar
                Divider()
            } else if model.voiceInCall {
                // v0.100.16: the call is popped out over
                // the board (mini panel / edge tab in
                // RootView) — Chat keeps the transcript
                // and one slim row back to the full stage,
                // never a second copy of the call controls.
                HStack(spacing: 8) {
                    Circle()
                        .fill(model.screenSharing ? Color.red
                              : model.voiceMuted ? Color.orange
                              : Color.green)
                        .frame(width: 8, height: 8)
                    Text(model.screenSharing
                         ? "On call — sharing this screen with GUS"
                         : "On call — popped out over the board")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Button("Full call") {
                        model.setCallPopoutMode(.full)
                    }
                    .controlSize(.small)
                    .gusHandCursor()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(GusTheme.surfaceMuted)
                Divider()
            }
            if model.voiceInCall && transcriptHidden {
                // v0.84.0: transcript folded for the call —
                // one slim row, the stage takes the window.
                // The words still land in the chat below
                // (and on the phone, by sync); this folds
                // only the live copy.
                HStack(spacing: 8) {
                    Image(systemName: "text.bubble")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Transcript hidden — it still lands in your chat")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer(minLength: 8)
                    Button("Show") { transcriptHidden = false }
                        .controlSize(.small)
                        .gusHandCursor()
                        .help("Show the transcript again")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(GusTheme.surfaceMuted)
                Spacer(minLength: 0)
            } else {
                transcript
            }
            if !model.chatApprovals.isEmpty {
                Divider()
                VStack(spacing: 8) {
                    ForEach(model.chatApprovals) { approval in
                        ApprovalCardView(model: model, approval: approval)
                    }
                }
                .padding(10)
            }
            if secureLogVisible {
                Divider()
                liveStatusStrip
                if logPanelExpanded {
                    Divider()
                    // v0.14.5: the secure log in chat, bounded:
                    // the SAME SecureLogView the Jobs section
                    // hosts (one log store, one filter model —
                    // including the Caught & stopped demo chip),
                    // in a hard-capped slot: header + a 190pt
                    // list ≈ a third of the window, never the
                    // whole page, its own scroll inside.
                    SecureLogView(model: model, expands: false, boundedHeight: 190)
                }
            }
            activityStrip
            Divider()
            composer
            if let notice = model.notice {
                Text(notice)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
        }
        .background(GusTheme.paper)
        .onChange(of: model.composerFocusToken) { _, _ in
            composerFocused = true
        }
        // v0.81.0: the call screen's shape is per-call —
        // when a call ends, the stage size and the
        // control bar return to their opening state
        // (large stage, collapsed bar), so the next call
        // never inherits a thumbnail the operator shrank
        // for one conversation's sake.
        .onChange(of: model.voiceInCall) { _, inCall in
            if !inCall {
                callStageThumbnail = false
                callControlsExpanded = false
                // v0.82.0: a pin sheet left open over a
                // call that just ended closes with it —
                // its words belong to a live call screen.
                showPinSheet = false
                // Same for the voice switcher (v0.91.3):
                // its picks belong to the live call.
                showVoiceSwitcher = false
            }
        }
        // v0.82.0: the pin-a-task sheet, presented from
        // the vision row's Pin segment (see pinSheet).
        .sheet(isPresented: $showPinSheet) {
            pinSheet
        }
        // The mid-call voice switcher (v0.91.3): the
        // speaking engine's voices over the live call
        // (see voiceSwitcherSheet).
        .sheet(isPresented: $showVoiceSwitcher) {
            voiceSwitcherSheet
        }
        // v0.9.7: the speech-settings prompt — when built-in
        // listening is walled off by macOS, the call surface
        // itself offers the switches (deep links to the exact
        // Settings panes) instead of leaving a reason in the
        // notice line and sending the operator hunting.
        .alert(
            Text(model.voiceSpeechPrompt?.title ?? ""),
            isPresented: Binding(
                get: { model.voiceSpeechPrompt != nil },
                set: { presented in
                    if !presented { model.voiceSpeechPrompt = nil }
                }
            ),
            presenting: model.voiceSpeechPrompt
        ) { prompt in
            switch prompt {
            case .dictationDisabled:
                Button("Open Dictation Settings") {
                    model.openSystemSettings(pane: "com.apple.preference.keyboard?Dictation")
                }
                Button("Open Siri Settings") {
                    model.openSystemSettings(pane: "com.apple.preference.siri")
                }
                Button("Not now", role: .cancel) { model.voiceSpeechPrompt = nil }
            case .accessDenied:
                Button("Open Speech Recognition Settings") {
                    model.openSystemSettings(pane: "com.apple.preference.security?Privacy_SpeechRecognition")
                }
                Button("Not now", role: .cancel) { model.voiceSpeechPrompt = nil }
            }
        } message: { prompt in
            Text(prompt.message)
        }
    }

    /// The live-status strip (v0.12.0): ONE line above the
    /// composer carrying the newest entry of the secure log —
    /// flagged lines read orange, as they do in the log itself.
    /// Before anything is recorded it falls back to the newest
    /// job in this conversation, then to a plain statement that
    /// the recording is on. v0.14.5: tapping toggles the
    /// bounded in-chat log panel (see the body) — the full
    /// secure log still lives in the Jobs section, with export.
    /// Collapsed, this strip is still one line, one render —
    /// the performance shape v0.12.0 bought stays bought.
    private var liveStatusStrip: some View {
        Button {
            logPanelExpanded.toggle()
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(model.reachable ? Color.green : Color.secondary)
                    .frame(width: 7, height: 7)
                if let entry = model.timeline.first {
                    Text(entry.line)
                        .font(.caption)
                        .foregroundColor(entry.isFlagged ? .orange : .secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text(GusFormat.time(entry.ts))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } else if let job = model.chatJobs.last {
                    Text("job \(job.kind) · \(job.state)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 8)
                    Text(GusFormat.time(job.createdAt))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                } else {
                    Text("Live — scans, approvals, and actions are recorded as they happen.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                }
                Image(systemName: logPanelExpanded ? "chevron.down" : "chevron.up")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .background(GusTheme.surfaceMuted.opacity(0.7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .gusHandCursor()
        .help("The newest line of the secure log. Tap to expand the log right here — bounded, with the same filters as the Jobs section's full log, which also lives there with export. Hide this strip in Settings → General.")
    }

    /// v0.100.8: live activity — real runtime events (thinking /
    /// tool name) + elapsed, lightweight text only (no GL avatar
    /// needed on the OCLP iMac). Animated dots via TimelineView.
    @ViewBuilder private var activityStrip: some View {
        if let job = model.jobs.first(where: { $0.state == "running" || $0.state == "queued" }) {
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                let elapsed = max(0, Int(ctx.date.timeIntervalSince1970 - job.createdAt / 1000))
                let dots = String(repeating: ".", count: (elapsed % 3) + 1)
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("\(job.activityNote ?? "Working")\(dots)  \(elapsed)s")
                        .font(.caption).foregroundColor(.secondary).lineLimit(1)
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
            }
        }
    }

    // MARK: Transcript

    private var transcript: some View {
        ScrollViewReader { proxy in
            GeometryReader { outer in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if model.chatMessages.isEmpty {
                        Text("No messages yet. Say hello — or give GUS a job.")
                            .foregroundColor(.secondary)
                            .padding(.top, 8)
                    }
                    // v0.84.0: voice turns render from
                    // chatMessages alone. Through v0.83.0
                    // the live session's turns were drawn
                    // here as 🎙 bubbles beside the chat —
                    // and vanished at hang-up, because no
                    // call turn ever joined the transcript
                    // (Glenn's field report). Now the core
                    // records each settled turn into the
                    // chat store as it lands, so the same
                    // bubbles are the durable record, in
                    // call and after; drawing the session's
                    // copy too would double every line.
                    ForEach(Array(model.chatMessages.enumerated()), id: \.offset) { _, message in
                        messageBubble(message)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("chat-bottom")
                        // The bottom sentinel's frame in the
                        // scroll space (v0.91.4): how far the
                        // latest message sits below the fold.
                        .background(
                            GeometryReader { geo in
                                Color.clear.preference(
                                    key: ChatBottomFrameKey.self,
                                    value: geo.frame(in: .named("chatScroll")))
                            })
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .coordinateSpace(name: "chatScroll")
            .onPreferenceChange(ChatBottomFrameKey.self) { frame in
                // Near enough counts as at the bottom: the
                // arrow is for reading history, not for a
                // one-line gap.
                let atBottom = frame.maxY <= outer.size.height + 90
                if atBottom {
                    chatUnseenCount = 0
                }
                chatAtBottom = atBottom
            }
            .overlay(alignment: .bottomTrailing) {
                if !chatAtBottom {
                    jumpToBottomButton(proxy)
                }
            }
            // Click-away resigns the composer (v0.85.0):
            // simultaneous, so text selection and the
            // bubbles' context menus keep their clicks.
            .simultaneousGesture(
                TapGesture().onEnded { composerFocused = false })
            .onChange(of: model.chatMessages.count) { oldCount, newCount in
                // v0.91.4: at the bottom (or right after your
                // own send) the transcript follows; scrolled
                // up reading, arrivals wait under the jump
                // arrow's badge instead of yanking the scroll.
                if chatAtBottom || chatForceScroll {
                    chatForceScroll = false
                    chatUnseenCount = 0
                    proxy.scrollTo("chat-bottom", anchor: .bottom)
                } else if newCount > oldCount {
                    chatUnseenCount += newCount - oldCount
                }
            }
            }
        }
    }

    /// The floating jump-to-bottom arrow (v0.91.4): shown
    /// only while scrolled up into history, badged with how
    /// many messages arrived meanwhile. One click returns
    /// to the latest and clears the count.
    private func jumpToBottomButton(_ proxy: ScrollViewProxy) -> some View {
        Button {
            chatUnseenCount = 0
            withAnimation {
                proxy.scrollTo("chat-bottom", anchor: .bottom)
            }
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: "chevron.down")
                    .font(.callout.weight(.semibold))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(GusTheme.surfaceMuted))
                    .overlay(Circle().stroke(GusTheme.hairline))
                if chatUnseenCount > 0 {
                    Text("\(chatUnseenCount)")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(GusTheme.navy))
                        .offset(x: 6, y: -6)
                }
            }
        }
        .buttonStyle(.plain)
        .gusHandCursor()
        .padding(.trailing, 18)
        .padding(.bottom, 12)
        .help(chatUnseenCount > 0
            ? "Jump to the latest message — \(chatUnseenCount) new"
            : "Jump to the latest message")
        .accessibilityLabel(chatUnseenCount > 0
            ? "Jump to the latest message — \(chatUnseenCount) new"
            : "Jump to the latest message")
    }

    /// One transcript entry (v0.90.1): a generously
    /// rounded bubble on the warm paper — the
    /// operator's in brand navy, GUS's on a white
    /// surface card with a hairline and a soft shadow —
    /// except Shield records, which are not
    /// conversation and no longer dress as it: a scan
    /// receipt renders as a compact chip (shield,
    /// verdict in plain words, receipt id in small
    /// monospaced type, the full record one disclosure
    /// away) and a blocked message as an amber card.
    /// The words themselves are the core's, unchanged;
    /// only their clothes are new, and the full text
    /// stays selectable inside the disclosure.
    @ViewBuilder
    private func messageBubble(_ message: PanelChatMessage) -> some View {
        if message.text.contains("That message was blocked by the Agent-Shield gate") {
            shieldBlockedCard(message)
        } else if message.text.contains("Shield scan —")
                    && message.text.contains("Shield receipt ") {
            shieldReceiptChip(message)
        } else {
            chatBubble(message)
        }
    }

    private func chatBubble(_ message: PanelChatMessage) -> some View {
        let mine = message.direction == "in"
        return HStack {
            if mine { Spacer(minLength: 80) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 4) {
                Text(mine ? "You" : model.displayName)
                    .font(.caption2)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)
                Text(message.text)
                    .textSelection(.enabled)
                    .lineSpacing(3)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .foregroundColor(mine ? .white : .primary)
                    .background(
                        RoundedRectangle(cornerRadius: GusTheme.bubbleRadius)
                            .fill(mine ? GusTheme.navy : GusTheme.surface)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: GusTheme.bubbleRadius)
                            .stroke(mine ? Color.clear : GusTheme.hairline)
                    )
                    .shadow(color: Color.black.opacity(mine ? 0.10 : 0.05),
                            radius: 4, y: 1)
                    // The standing reaction (v0.91.4), worn
                    // on the bubble's lower corner — feedback
                    // at a glance, synced with the history.
                    .overlay(alignment: .bottomTrailing) {
                        if let reaction = message.reaction {
                            Text(reaction)
                                .font(.caption)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(GusTheme.surface))
                                .overlay(Capsule().stroke(GusTheme.hairline))
                                .offset(x: 6, y: 8)
                                .accessibilityLabel("Your reaction: \(reaction)")
                        }
                    }
                Text(GusFormat.time(message.ts))
                    .font(.caption2)
                    .foregroundColor(.secondary.opacity(0.8))
            }
            if !mine { Spacer(minLength: 80) }
        }
        // Message actions (v0.91.4): right-click any bubble
        // — Reply (quotes it over the composer), React (one
        // emote per message, synced with the history; the
        // standing one checkmarked, clicking it again
        // clears it), Copy, Share — and the pin that has
        // lived here since v0.82.0, unchanged: its words
        // become the watch task, 🎙 marker stripped.
        // Selecting part of a message needs no menu row:
        // the bubble text itself is selectable (drag, ⌘C).
        .contextMenu {
            Button {
                model.beginReply(to: message)
            } label: {
                Label("Reply", systemImage: "arrowshape.turn.up.left")
            }
            if message.id != nil {
                Menu {
                    ForEach(DesktopModel.chatReactions, id: \.self) { emote in
                        Button {
                            model.react(message, emote)
                        } label: {
                            if message.reaction == emote {
                                Label(emote, systemImage: "checkmark")
                            } else {
                                Text(emote)
                            }
                        }
                    }
                } label: {
                    Label("React", systemImage: "face.smiling")
                }
            }
            Button {
                model.copyMessage(message)
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            Button {
                model.shareMessage(message)
            } label: {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            Divider()
            Button {
                let task = message.text.hasPrefix("🎙 ")
                    ? String(message.text.dropFirst(2))
                    : message.text
                model.pinVisionTask(task)
            } label: {
                Label("Pin to a watch task", systemImage: "pin.fill")
            }
        }
    }

    /// The receipt id inside a Shield scan line
    /// ("(Shield receipt rcpt_…)"), for the chip's
    /// monospaced tail. Nil when the line carries none
    /// — the chip then shows the verdict alone and the
    /// disclosure still holds the whole record.
    private func shieldReceiptID(in text: String) -> String? {
        guard let start = text.range(of: "Shield receipt ") else { return nil }
        let tail = text[start.upperBound...]
        let id = tail.prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        return id.isEmpty ? nil : String(id)
    }

    /// A Shield scan receipt as a chip (v0.90.1): the
    /// verdict at a glance, the receipt id small and
    /// monospaced, and the core's full line preserved
    /// verbatim under the disclosure — nothing the raw
    /// text said is lost, it just stops shouting over
    /// the conversation.
    private func shieldReceiptChip(_ message: PanelChatMessage) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "shield.fill")
                        .font(.caption)
                        .foregroundColor(GusTheme.gold)
                    Text("Shield scan — no known-bad patterns detected")
                        .font(.caption)
                        .fontWeight(.medium)
                    if let receipt = shieldReceiptID(in: message.text) {
                        Text(receipt)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    Text(GusFormat.time(message.ts))
                        .font(.caption2)
                        .foregroundColor(.secondary.opacity(0.8))
                }
                DisclosureGroup("Full receipt") {
                    Text(message.text)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
                .font(.caption2)
                .foregroundColor(.secondary)
                .gusHandCursor()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: GusTheme.cardRadius)
                    .fill(GusTheme.surfaceMuted)
            )
            .overlay(
                RoundedRectangle(cornerRadius: GusTheme.cardRadius)
                    .stroke(GusTheme.hairline)
            )
            Spacer(minLength: 80)
        }
    }

    /// A blocked message (v0.90.1): an amber card, not
    /// a wall of text in a chat bubble — the gate
    /// stopping something is the product working, and
    /// it should read that way at a glance. The core's
    /// full words stay, selectable, inside the card.
    private func shieldBlockedCard(_ message: PanelChatMessage) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "shield.slash.fill")
                        .foregroundColor(.orange)
                    Text("Blocked by the Shield gate — nothing ran")
                        .font(.callout)
                        .fontWeight(.semibold)
                    Spacer(minLength: 8)
                    Text(GusFormat.time(message.ts))
                        .font(.caption2)
                        .foregroundColor(.secondary.opacity(0.8))
                }
                Text(message.text)
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
                    .lineSpacing(3)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(
                RoundedRectangle(cornerRadius: GusTheme.cardRadius)
                    .fill(Color.orange.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: GusTheme.cardRadius)
                    .stroke(Color.orange.opacity(0.35))
            )
            Spacer(minLength: 80)
        }
    }

    // MARK: Composer

    /// The composer (GUI polish, 2026-11-16 — the layout
    /// target's arrangement): text field, a mic button, and a
    /// circular up-arrow send. The Call button that sat here
    /// through v0.9.11 moved to the top bar (see
    /// VoiceCallButton); the mic dictates into the composer
    /// through the model's built-in ears, and Send is the same
    /// sendComposer action the "Send" text button always ran —
    /// only its face changed: an arrow in a filled circle,
    /// greyed while the composer holds nothing sendable.
    /// The composer card (v0.90.1): one large rounded
    /// surface holding everything — the + menu inside
    /// on the left (pin a task, new chat: the two
    /// doors that belong beside the words), the field
    /// itself borderless inside the card, the mic, and
    /// the circular send. Keyboard behavior is
    /// untouched: Enter sends, Esc resigns, exactly as
    /// the rectangular composer behaved.
    private var composer: some View {
        VStack(alignment: .leading, spacing: 6) {
            // The reply quote (v0.91.4): what the next
            // message answers, named over the composer until
            // it sends or the × spends it.
            if let quote = model.replyQuote {
                HStack(spacing: 8) {
                    Image(systemName: "arrowshape.turn.up.left")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text(quote)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    Button {
                        model.cancelReply()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .gusHandCursor()
                    .help("Cancel reply")
                    .accessibilityLabel("Cancel reply")
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: GusTheme.cardRadius)
                        .fill(GusTheme.surfaceMuted)
                )
                .padding(.horizontal, 14)
            }
            composerCard
            if composerFocused || composerExpanded {
                Text("Return for a new line · ⌘Return to send · Esc when done typing")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 18)
            }
        }
    }

    /// v0.96.3: expand/collapse the composer editor.
    /// Persisted, so a long-message writer keeps the
    /// tall box across launches.
    private var composerExpandToggle: some View {
        Button {
            composerExpanded.toggle()
            composerFocused = true
        } label: {
            Image(systemName: composerExpanded
                  ? "arrow.down.right.and.arrow.up.left"
                  : "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 32, height: 32)
                .foregroundColor(.secondary)
        }
        .buttonStyle(.plain)
        .gusHandCursor()
        .help(composerExpanded
              ? "Shrink the typing box back down"
              : "Expand the typing box for a long message")
        .accessibilityLabel(composerExpanded ? "Shrink typing box" : "Expand typing box")
    }

    private var composerCard: some View {
        HStack(alignment: .bottom, spacing: 8) {
            composerPlusMenu
            // v0.96.3: auto-growing multiline composer —
            // one line for a quick note, up to eight as
            // the message grows, then it scrolls inside.
            // Expanded (the toggle, persisted) opens a
            // tall editor for long pastes. Return makes
            // a new line; Command-Return sends (onSubmit
            // on a vertical field).
            TextField("Message", text: $model.composerText, axis: .vertical)
                .lineLimit(composerExpanded ? 8...20 : 1...8)
                .textFieldStyle(.plain)
                .font(.body)
                .focused($composerFocused)
                .onSubmit {
                    chatForceScroll = true
                    model.sendComposer()
                }
                // Esc resigns the composer (v0.85.0) —
                // reading and copy-paste without the
                // caret's claim on the keyboard.
                .onExitCommand { composerFocused = false }
                .padding(.vertical, 6)
                .frame(minHeight: composerExpanded ? 180 : nil, alignment: .topLeading)
            composerExpandToggle
            micButton
            sendButton
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: GusTheme.composerRadius)
                .fill(GusTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: GusTheme.composerRadius)
                .stroke(GusTheme.hairline)
        )
        .shadow(color: Color.black.opacity(0.06), radius: 6, y: 2)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// The + inside the composer (v0.90.1): the two
    /// real doors that belong beside the words — pin
    /// a task (the same sheet the pin bar opens) and
    /// new chat (the rail's own action). No attach
    /// exists on the Mac composer, so nothing here
    /// pretends to one.
    private var composerPlusMenu: some View {
        Menu {
            Button {
                pinDraft = model.pinnedTask
                showPinSheet = true
            } label: {
                Label("Pin a task", systemImage: "pin.fill")
            }
            Button {
                model.newChat()
            } label: {
                Label("New chat", systemImage: "square.and.pencil")
            }
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(Circle().fill(GusTheme.surfaceMuted))
                .foregroundColor(GusTheme.navy)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 30, height: 30)
        .gusHandCursor()
        .help("More beside the words — pin a task for this chat, or start a new chat")
        .accessibilityLabel("Composer actions")
    }

    private var canSend: Bool {
        !model.composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var sendButton: some View {
        Button {
            chatForceScroll = true
            model.sendComposer()
        } label: {
            Image(systemName: "arrow.up")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
                .background(Circle().fill(canSend ? GusTheme.navy : Color.secondary.opacity(0.25)))
                .foregroundColor(.white)
        }
        .buttonStyle(.plain)
        .disabled(!canSend)
        .gusHandCursor()
        .help("Send — the message goes through the same scan, caps, and receipts as any channel")
    }

    /// The dictation mic: tap to talk, tap again to stop. Red
    /// while a sitting is open (the app's recording language —
    /// the call strip's waveform and Mute read the same way).
    /// Disabled during a call, when the microphone is the
    /// call's; the model refuses then too, with the reason in
    /// the notice. Dictated words land in the composer as
    /// text — nothing is sent until Send.
    private var micButton: some View {
        Button { model.toggleComposerDictation() } label: {
            Image(systemName: model.dictating ? "mic.fill" : "mic")
                .font(.system(size: 16))
                .frame(width: 32, height: 32)
                .foregroundColor(model.dictating ? .red : .secondary)
        }
        .buttonStyle(.plain)
        .disabled(model.voiceInCall)
        .gusHandCursor()
        .help(model.dictating
            ? "Stop dictating — the words in the composer stay"
            : "Dictate — talk and the words land in the composer (built-in speech recognition; nothing is sent until you press Send)")
    }

    /// Mute (v0.9.8; made PROMINENT in v0.9.9): the dog-barking
    /// control. While the call is open, one click stops the
    /// microphone feed dead — nothing is transcribed, nothing is
    /// posted to the session, room noise can't trigger barge-in,
    /// and any half-finished sentence is discarded (the model's
    /// toggleVoiceMute owns all of that; this is only its face).
    /// GUS can still speak while muted; unmuting resumes
    /// listening. In 0.9.8 this sat in the composer at text
    /// size and Glenn couldn't spot it mid-call, dogs barking —
    /// so now it lives in the in-call strip, large, labeled in
    /// words ("Mute" / "Unmute", never icon-only), and red
    /// while muted: the mic being OFF is the state the operator
    /// must be able to see at a glance, from across the room.
    private var muteButton: some View {
        Group {
            if model.voiceMuted {
                Button {
                    model.toggleVoiceMute()
                } label: {
                    Label("Unmute", systemImage: "mic.slash.fill")
                        .font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .tint(.red)
                .gusHandCursor()
                .help("Unmute — start listening again")
            } else {
                Button {
                    model.toggleVoiceMute()
                } label: {
                    Label("Mute", systemImage: "mic.fill")
                        .font(.headline)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .gusHandCursor()
                .help("Mute — GUS hears nothing until you unmute. For the dog barking, the doorbell, the side conversation.")
            }
        }
    }

    /// The Shield chip (v0.9.11): the call's Shield mode for
    /// spoken turns, from the session state — "Shield: fast
    /// scan" when the switch is on (voice scans run the gate's
    /// fast mode; typed messages still get the full review),
    /// "Shield: OFF" when the switch is off and spoken turns
    /// become jobs without the ingress scan. OFF is red, the
    /// same glance-language as the muted Mute button beside
    /// it: the state that changes what guards the call must be
    /// the state you can see from across the room.
    private func shieldChip(_ mode: String) -> some View {
        Group {
            if mode == "off" {
                Label("Shield: OFF", systemImage: "shield.slash")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.red)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.red.opacity(0.15)))
                    .help("Shield scan is OFF for voice — spoken turns become jobs without the ingress scan (Settings → Voice). Typed messages are always scanned.")
            } else {
                Label("Shield: fast scan", systemImage: "shield.fill")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.secondary.opacity(0.15)))
                    .help("Shield scan is ON for voice, in fast mode — deterministic patterns, in about a second. Typed messages get the full semantic review.")
            }
        }
    }

    /// The in-call strip: phase, elapsed time, and the last
    /// turn's measured latency — small, factual, and read from
    /// the session state, never estimated here. v0.9.2 adds the
    /// hearing line under it: the server's levels for what the
    /// call is receiving, next to this app's own mic level.
    private var callStatusStrip: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Image(systemName: "waveform")
                    .foregroundColor(.red)
                Text(model.voicePhase == "thinking" ? "Thinking…" : model.voicePhase == "speaking" ? "Speaking…" : "Listening…")
                    .font(.callout)
                // v0.43.0: whose call this is — the persona
                // on, named in the strip, so the voice being
                // heard has its owner in view.
                if let persona = model.activePersona {
                    Text("with \(persona.name)")
                        .font(.callout)
                        .foregroundColor(.secondary)
                }
                Text(Self.callClock(model.voiceElapsedMs))
                    .font(.callout)
                    .foregroundColor(.secondary)
                if let latency = model.voiceLatencyLine {
                    Text(latency)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                // v0.9.11: the Shield state, in the open — the
                // operator kept having to dig through Settings
                // mid-call to learn which way the voice
                // Shield-scan switch sat, so it sits here now,
                // next to Mute, read from the session state the
                // strip already polls. Absent from an older
                // control plane: no chip, exactly as before.
                if let shieldMode = model.voiceShieldMode {
                    shieldChip(shieldMode)
                }
                // v0.91.3: Voice beside Mute — switch the
                // speaking voice without ending the call.
                // It lives in this strip, always in view
                // while a call is open, never inside the
                // collapsible control bar: a mid-call
                // control that hides is a control that
                // isn't there when the conversation wants
                // it. The label carries the current voice,
                // so the strip always names who is
                // speaking.
                Button {
                    showVoiceSwitcher = true
                } label: {
                    Label("Voice: \(model.callVoiceDisplayName)",
                          systemImage: "waveform")
                        .font(.headline)
                        .lineLimit(1)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .gusHandCursor()
                .help("Switch voice mid-call — now \(model.callVoiceDisplayName). The call, the persona, and the camera keep going; the pick is saved and the next sentence speaks in it.")
                // v0.9.9: the prominent Mute lives here, in the
                // strip that only exists while a call is open —
                // big, labeled, and impossible to miss mid-call.
                muteButton
            }
            if let hearing = model.voiceHearingLine {
                Text(hearing)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(GusTheme.surfaceMuted)
    }

    // MARK: Call stage (v0.81.0)

    /// The face on stage: the active persona's own
    /// portrait when a persona is on (the same lookup
    /// the VRM stage's photo fallback makes), else the
    /// header avatar — the operator's custom photo or
    /// the picked stock portrait. One derivation, so
    /// the large stage and its thumbnail can never
    /// disagree about who is on the call.
    private var stagePortraitImage: NSImage {
        if let persona = model.activePersona,
           let portrait = MacPersonaAvatars.image(for: persona) {
            return portrait
        }
        return model.displayAvatarImage
    }

    /// The portrait at a given size, rounded — the
    /// stage's face in both its shapes. Fill-cropped
    /// to the square: the bundled portraits are square
    /// already, and a brought photo of any shape crops
    /// to the frame instead of letterboxing the stage.
    private func stagePortrait(side: CGFloat, cornerRadius: CGFloat) -> some View {
        Image(nsImage: stagePortraitImage)
            .resizable()
            .scaledToFill()
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
    }

    /// The in-call stage (v0.81.0): who you are talking
    /// to, large and centered, above the status strip —
    /// Glenn's field verdict on v0.80.1 was that the
    /// avatar sat too small beside everything else, so
    /// on the Mac the portrait takes a ~300pt stage of
    /// its own. Clicking the stage cycles large ⇄
    /// thumbnail. Under the Identity tab's 3D switch
    /// the VRM stage stands here instead of the
    /// portrait, in the same large frame — its own
    /// click still flips head ⇄ full body exactly as
    /// v0.79.0 shipped it, so the shrink door there is
    /// the small corner button rather than a second
    /// meaning on the same click. The Mac stage stays
    /// portrait-first on Glenn's iMac (the WebGL
    /// verdict, closed 2026-12-08); nothing here
    /// reopens that. Since v0.90.7 the camera rides
    /// over the stage — self-view PiP, eye reflections,
    /// or the full stage when the avatar is hidden —
    /// the phone's three shapes, in the overlay below.
    private var callStage: some View {
        VStack(spacing: 8) {
        Group {
            if avatarHidden && camera.isOn {
                // The camera fills the stage (overlay
                // below); this holds its height open.
                Color.clear.frame(height: 300)
            } else if avatarHidden {
                callStageHiddenRow
            } else if vrmAvatar {
                callVRMStage
            } else if callStageThumbnail {
                callStageThumbnailRow
            } else {
                callPortraitStageLarge
            }
        }
        .overlay {
            MacCameraStageOverlay(
                camera: model.camera,
                avatarHidden: $avatarHidden,
                eyeReflection: $eyeReflection,
                avatarFraming: $avatarFraming,
                toggleEye: toggleEyeReflection,
                pipOffset: $pipOffset,
                pipLarge: $pipLarge,
                personaName: model.activePersonaDisplayName)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity,
               alignment: callStageThumbnail ? .leading : .center)
        .background(GusTheme.surfaceMuted.opacity(0.6))
        if !avatarHidden && !callStageThumbnail {
            Picker("Avatar framing", selection: $avatarFraming) {
                Text("Face").tag("face")
                Text("Upper body").tag("upper")
                Text("Full body").tag("full")
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 360)
            .help("Avatar framing — Face, Upper body, or Full body")
        }
        }
    }

    /// The portrait stage at full size: one big button
    /// — the whole face is the shrink target, no
    /// hunting for a corner control mid-call.
    private var callPortraitStageLarge: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                callStageThumbnail = true
            }
        } label: {
            stagePortrait(side: avatarFraming == "face" ? 340 : avatarFraming == "full" ? 380 : 300, cornerRadius: 24)
                .contentShape(RoundedRectangle(cornerRadius: 24))
        }
        .buttonStyle(.plain)
        .gusHandCursor()
        .help("Click to shrink \(model.activePersonaDisplayName) to a thumbnail — the transcript gets the room back. Click the thumbnail to hide the avatar; a row stays to bring him back.")
    }

    /// The VRM stage in the large frame (v0.81.0):
    /// v0.79.0's view and its head ⇄ full-body click,
    /// unchanged, given the stage's ~300pt height to
    /// stand in — a floor, not a cap, so the taller
    /// full-body framing grows past it as it always
    /// has. The size cycle rides a corner button
    /// rather than the stage's own click, so the two
    /// meanings never share one click. Shrinking
    /// scales this same view into the thumbnail row
    /// instead of swapping it out: unmounting would
    /// tear the stage page down and reload it on the
    /// way back — a slow, failure-prone round trip on
    /// older hardware for what should be a glance.
    private var callVRMStage: some View {
        let side: CGFloat? = callStageThumbnail ? 84 : nil
        return HStack(spacing: 10) {
            MacVRMStageView(model: model)
                .scaleEffect(callStageThumbnail ? 84.0 / 190.0 : 1.0)
                .frame(width: side, height: side)
                // The full-body framing is taller than it
                // is wide; scaled into the thumbnail it
                // would spill past the 84pt row, so the
                // thumbnail crops it to the square. At
                // full size the clip bounds are the
                // stage's own — nothing is cut.
                .clipped()
                .frame(maxWidth: callStageThumbnail ? 84 : .infinity,
                       minHeight: callStageThumbnail ? 84 : 300)
            if callStageThumbnail {
                callStageThumbnailLabels
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !callStageThumbnail {
                stageShrinkButton
                    .padding(4)
            }
        }
        .overlay {
            // The thumbnail row is one cycle target,
            // laid over the scaled stage so its own
            // head ⇄ full-body click stays a large-
            // stage meaning only. The cycle (v0.83.0,
            // the phone's): large → thumbnail →
            // hidden → large, so minimizing reaches
            // no-avatar here too.
            if callStageThumbnail {
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) {
                        callStageThumbnail = false
                        avatarHidden = true
                    }
                } label: {
                    Color.clear
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .gusHandCursor()
                .help("Hide the avatar — the transcript takes the window. A row stays to bring him back.")
            }
        }
    }

    /// The shrink door for the VRM stage, whose own
    /// click already means head ⇄ full body: a small
    /// corner button carrying the size cycle.
    private var stageShrinkButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                callStageThumbnail = true
            }
        } label: {
            Image(systemName: "arrow.down.right.and.arrow.up.left")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(GusTheme.surfaceMuted))
                .foregroundColor(.secondary)
        }
        .buttonStyle(.plain)
        .gusHandCursor()
        .help("Shrink the stage to a thumbnail — the transcript gets the room back. Click the thumbnail again to hide the avatar.")
    }

    /// The thumbnail row's words, shared by the
    /// portrait and VRM shapes: who is on, and that
    /// the next click hides the avatar (v0.83.0).
    private var callStageThumbnailLabels: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.activePersonaDisplayName)
                .font(.headline)
            Text("On the call — click to hide the avatar")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    /// The portrait stage shrunk: an 84pt thumbnail in
    /// a left-aligned row, named, the whole row one
    /// button onward in the cycle — to hidden
    /// (v0.83.0), the phone's minimizing door.
    private var callStageThumbnailRow: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                callStageThumbnail = false
                avatarHidden = true
            }
        } label: {
            HStack(spacing: 10) {
                stagePortrait(side: 84, cornerRadius: 14)
                callStageThumbnailLabels
                Spacer(minLength: 8)
                Image(systemName: "eye.slash")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .gusHandCursor()
        .help("Hide the avatar — the transcript takes the window. A row stays to bring him back.")
    }

    /// No-avatar on the Mac (v0.83.0): the stage
    /// collapses to this row and the transcript and
    /// controls take the window. Since v0.90.7, with
    /// the camera on the camera fills the stage over
    /// this row instead, the phone's shape; the row
    /// is the way back whenever the camera is off.
    private var callStageHiddenRow: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                avatarHidden = false
                callStageThumbnail = false
            }
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 16))
                    .foregroundColor(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Avatar hidden")
                        .font(.headline)
                    Text("On the call — click to bring \(model.activePersonaDisplayName) back. Turn the camera on in the call controls and it fills this stage instead.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .gusHandCursor()
        .help("Bring the avatar back to the stage")
    }

    // MARK: Call control bar (v0.81.0)

    /// The brain in words, for the expanded control
    /// bar: the Core runs on this Mac, and the model
    /// answering is whatever the panel status reports
    /// — named from the status, never guessed here.
    /// An unreachable or older control plane simply
    /// leaves the model unnamed; the Core line stands
    /// either way, because the call could not be open
    /// without it.
    private var callBrainLine: String {
        if let provider = model.status?.provider, !provider.model.isEmpty {
            return "Brain: Core on this Mac — \(provider.model) via \(provider.id). Spoken turns run the same pipeline as typed ones: scanned, capped, and receipted."
        }
        return "Brain: Core on this Mac. Spoken turns run the same pipeline as typed ones: scanned, capped, and receipted."
    }

    /// The collapsible control bar (v0.81.0), under the
    /// stage and the status strip: one thin line —
    /// where the call runs, and that there is more —
    /// expanding on click to the brain/mode words.
    /// Collapsed by default (Glenn's direction: the
    /// controls fold away so the avatar and the
    /// transcript keep the screen), the same
    /// tap-to-expand shape the live-status strip
    /// already taught. v0.82.0: the expanded bar now
    /// carries the shared vision controls themselves
    /// (visionModeRow) — the same three words the
    /// iPhone's bar carries, steering the Core brain
    /// from here. v0.90.7: the expanded bar also
    /// carries this Mac's camera — on/off, the device
    /// picker, and the eye-reflection switch.
    private var callControlBar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.25)) {
                    callControlsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: callControlsExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundColor(.secondary)
                    Text(callControlsExpanded
                         ? "Core — this Mac · tap to hide call controls"
                         : "Core — this Mac · tap for call controls")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .help(callControlsExpanded
                  ? "Hide the call controls"
                  : "Show the call controls — which brain is answering, and the vision mode")
            if callControlsExpanded {
                VStack(alignment: .leading, spacing: 6) {
                    Text(callBrainLine)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    MacCameraControlRow(
                        camera: model.camera,
                        eyeReflection: $eyeReflection,
                        avatarHidden: avatarHidden)
                    visionModeRow
                    // v0.84.0: the two fold-away switches,
                    // the iPhone bar's pair — avatar and
                    // transcript each step off so the other
                    // takes the window.
                    Toggle("Hide avatar — transcript takes the window", isOn: $avatarHidden)
                        .controlSize(.small)
                    Toggle("Hide transcript — stage takes the window", isOn: $transcriptHidden)
                        .controlSize(.small)
                    // v0.100.16: board + screen in the
                    // full call too — pop out over the
                    // board, refresh the board context,
                    // or share this screen, without
                    // leaving the stage first.
                    HStack(spacing: 8) {
                        Button {
                            model.setCallPopoutMode(.mini, openBoard: true)
                        } label: {
                            Label("Board + call", systemImage: "rectangle.on.rectangle")
                        }
                        Button {
                            model.refreshBoardCallContext()
                        } label: {
                            Label("Refresh board context", systemImage: "arrow.clockwise")
                        }
                        if model.screenSharing {
                            Button("Stop sharing screen") {
                                model.stopScreenShare()
                            }
                        } else {
                            Button {
                                model.startScreenShare()
                            } label: {
                                Label("Share screen with GUS", systemImage: "eye")
                            }
                        }
                    }
                    .controlSize(.small)
                    Text(model.screenSharing
                         ? "Sharing this Mac's screen with GUS — a snapshot every few seconds, in memory only. " + model.boardCallContextNote
                         : model.boardCallContextNote)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("Vision modes steer the Core brain on this Mac — a pinned task frames every turn until you unpin. With the camera on, Look and Listen watch through this Mac's camera; frames are snapshots in memory only, never saved, and the camera stops when the call ends.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(GusTheme.surfaceMuted)
    }

    /// Vision modes (v0.82.0): Look / Listen / Pin a
    /// task — the iPhone bar's three buttons in the
    /// same segmented shape and the same words,
    /// because they answer the same question on both
    /// screens (what the looking is FOR). Look
    /// narrates what GUS sees; Listen keeps looks
    /// silent and grounds answers; Pin opens the sheet
    /// rather than flipping the mode on its own, so a
    /// pin always carries its task words and its
    /// read-back. The pinned task's words sit under
    /// the control while they steer, with the way out
    /// beside them.
    /// The pin bar (v0.86.0): the active persona's
    /// pinned task in plain chat, not only in a call
    /// — tap to edit, Unpin beside it. No pin, a slim
    /// door offers one. There is no capture-flash toggle
    /// here: that switch still lives on the iPhone
    /// only; the Mac camera (v0.90.7) pulses no border
    /// yet.
    @ViewBuilder
    private var pinBar: some View {
        if !model.pinnedTask.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .foregroundColor(GusTheme.gold)
                Text("Pinned: \(model.pinnedTask)")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .lineLimit(2)
                Spacer(minLength: 8)
                Button("Edit") {
                    pinDraft = model.pinnedTask
                    showPinSheet = true
                }
                .controlSize(.small)
                .gusHandCursor()
                Button("Unpin") { model.unpinVisionTask() }
                    .controlSize(.small)
                    .gusHandCursor()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
        } else {
            Button {
                pinDraft = ""
                showPinSheet = true
            } label: {
                Label("Pin a task — keep this chat on one job",
                      systemImage: "pin")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var visionModeRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Vision mode", selection: Binding(
                get: { model.visionMode },
                set: { mode in
                    if mode == .pinned {
                        pinDraft = model.pinnedTask
                        showPinSheet = true
                    } else {
                        model.setVisionMode(mode)
                    }
                }
            )) {
                ForEach(VisionMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .help("What GUS's looking is for — Look narrates, Listen answers about what it sees, Auto lets GUS pick and stays quiet while you talk, Pin a task steers every turn to one job until you unpin")
            if !model.pinnedTask.isEmpty {
                HStack(spacing: 8) {
                    Text("Pinned: \(model.pinnedTask)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer(minLength: 8)
                    Button("Unpin") { model.unpinVisionTask() }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .gusHandCursor()
                        .help("Unpin — back to Listen; the task stops steering the call")
                }
            } else {
                Text("Look narrates what GUS sees. Listen answers about it. Auto lets GUS pick — quiet while you talk, speaks up in a real silence. Pin a task and GUS stays on it.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    /// The pin-a-task sheet (v0.82.0; redesigned v0.85.0
    /// with the iPhone sheet): the custom task field
    /// first, the examples below in full wrapping text,
    /// the voice door named last — saying "pin a task: …"
    /// during the call pins it too, and either way GUS
    /// reads the task back so a mishear is caught at
    /// once. The iPhone sheet's words and ordering, in a
    /// Mac sheet's shape, scrolling so nothing is ever
    /// squeezed out of reach.
    private var pinSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Pin a task")
                    .font(.headline)
                Text("GUS stays on the task until you unpin — and reads it back, so a mishear is caught.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your own task")
                        .font(.headline)
                    TextField("Type your own task…", text: $pinDraft, axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                        .focused($pinFocused)
                        .onSubmit { pinDraftTask() }
                    HStack(spacing: 8) {
                        Spacer()
                        Button("Cancel") { showPinSheet = false }
                            .buttonStyle(.bordered)
                            .keyboardShortcut(.cancelAction)
                        Button("Pin this task") { pinDraftTask() }
                            .buttonStyle(.borderedProminent)
                            .disabled(pinDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                Divider()
                Text("Or pick one of these")
                    .font(.headline)
                ForEach(VisionMode.pinExamples(forPersonaID: model.activePersonaBucketID), id: \.self) { example in
                    Button {
                        model.pinVisionTask(example)
                        showPinSheet = false
                    } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "pin.fill")
                                .foregroundColor(.accentColor)
                            Text(example)
                                .foregroundColor(.primary)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text("Or just say it during the call: \u{201C}Gus, pin a task: help me watch Wheel of Fortune and solve it.\u{201D}")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 420, height: 520)
    }

    /// The sheet's own pin door: the draft's words,
    /// trimmed by the model, the sheet closed behind
    /// them. An empty draft pins nothing and leaves
    /// the sheet open — the button is disabled then,
    /// and Return in the field must agree with it.
    private func pinDraftTask() {
        guard !pinDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        model.pinVisionTask(pinDraft)
        showPinSheet = false
    }

    /// The mid-call voice switcher (v0.91.3): the
    /// voices of the engine actually speaking this
    /// call, grouped under their source (v0.91.2's
    /// labels), the current one checkmarked. Picking
    /// one switches it in place through DesktopModel
    /// .switchCallVoice and closes the sheet — the
    /// call keeps going, the pick is saved (as this
    /// persona's voice under a Kokoro engine; as this
    /// Mac's built-in voice under system speech), and
    /// the next sentence speaks in it. Just talk back
    /// to hear it. The other engines' voices are named
    /// in the footer, not listed as picks: choosing
    /// one could not change what this call sounds
    /// like, and a switcher must never offer a switch
    /// that switches nothing audible. Changing the
    /// ENGINE stays in Settings → Voice.
    private var voiceSwitcherSheet: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(model.activePersona.map {
                    "Voice for \($0.name)"
                } ?? "Voice")
                    .font(.headline)
                Text("Now: \(model.callVoiceDisplayName) · \(voiceSwitcherSourceLabel)")
                    .font(.callout)
                    .fontWeight(.semibold)
                Text("Picking a voice switches to it right now, mid-call, and saves the pick. The call, the persona, and the camera keep going exactly as they are.")
                    .font(.callout)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                Text(voiceSwitcherSourceLabel)
                    .font(.headline)
                if model.callVoiceEngine == "local" {
                    systemVoiceRows
                } else {
                    kokoroVoiceRows
                }
                Divider()
                Text(voiceSwitcherFooter)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Done") { showVoiceSwitcher = false }
                        .buttonStyle(.bordered)
                        .keyboardShortcut(.cancelAction)
                        .gusHandCursor()
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 420, height: 560)
    }

    /// The speaking engine's source, in v0.91.2's
    /// words — the switcher list's group heading.
    private var voiceSwitcherSourceLabel: String {
        switch model.callVoiceEngine {
        case "local": return "System voices — this Mac"
        case "bundled": return "On-device Kokoro · this Mac"
        case "endpoint": return "Kokoro · external speech endpoint"
        default: return "Kokoro voice"
        }
    }

    /// The other sources, named honestly under the
    /// list (v0.91.3): what this call is NOT speaking
    /// with, and where that choice lives.
    private var voiceSwitcherFooter: String {
        if model.callVoiceEngine == "local" {
            let personaVoice = model.activePersona.map {
                " \($0.name)'s own Kokoro voice (\(MacKokoroVoices.displayName(for: $0.assignedVoiceID))) is saved and untouched — it speaks again when a Kokoro engine does."
            } ?? ""
            return "This call speaks with this Mac's system voices, which belong to the Mac, not to a persona.\(personaVoice) To speak with Kokoro voices instead — on this Mac or through your external endpoint — switch the speech engine in Settings → Voice."
        }
        return "These are Kokoro voices. This Mac's system voices are the other engine — switch the speech engine in Settings → Voice to speak with those. A custom endpoint voice can still be typed there; picking a voice here replaces it."
    }

    /// The Kokoro catalog rows (v0.91.3): name, source,
    /// checkmark on the current voice, your-pick /
    /// shipped badge for a persona — the Identity
    /// card's own facts, at call time.
    private var kokoroVoiceRows: some View {
        let persona = model.activePersona
        let currentID = persona?.assignedVoiceID
            ?? model.voiceSettings?.ttsVoice ?? ""
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(MacKokoroVoices.all) { voice in
                Button {
                    if voice.id != currentID {
                        model.switchCallVoice(
                            kokoroVoiceID: voice.id)
                    }
                    showVoiceSwitcher = false
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(voice.displayName)
                                .foregroundColor(.primary)
                            Text(kokoroRowSource(
                                voice: voice,
                                persona: persona,
                                currentID: currentID))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer(minLength: 0)
                        if voice.id == currentID {
                            Image(systemName: "checkmark")
                                .foregroundColor(.accentColor)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .gusHandCursor()
            }
        }
    }

    private func kokoroRowSource(
        voice: MacKokoroVoice,
        persona: MacPersonaStarter?,
        currentID: String
    ) -> String {
        let source = MacKokoroVoices.sourceLabel(
            engine: model.callVoiceEngine)
        guard voice.id == currentID else { return source }
        guard let persona else {
            return "\(source) · default voice"
        }
        return MacPersonaVoiceAssignment.voiceID(
            forPersona: persona.id) != nil
            ? "\(source) · your pick"
            : "\(source) · shipped voice"
    }

    /// The system-voice rows (v0.91.3): this Mac's
    /// default first, then the installed English
    /// voices best-first — the Settings picker's own
    /// list (pickerVoices), with the saved pick kept
    /// in it even from another language.
    private var systemVoiceRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            systemVoiceRow(
                id: "",
                name: "This Mac's default voice",
                detail: "System voice · this Mac")
            ForEach(
                DesktopModel.pickerVoices(
                    forLanguage: "en",
                    selectedId: model.localTtsVoiceId),
                id: \.identifier
            ) { voice in
                systemVoiceRow(
                    id: voice.identifier,
                    name: DesktopModel.speechVoiceLabel(voice),
                    detail: "System voice · \(voice.language)")
            }
        }
    }

    private func systemVoiceRow(
        id: String, name: String, detail: String
    ) -> some View {
        Button {
            if id != model.localTtsVoiceId {
                model.switchCallVoice(systemVoiceID: id)
            }
            showVoiceSwitcher = false
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .foregroundColor(.primary)
                    Text(detail)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 0)
                if id == model.localTtsVoiceId {
                    Image(systemName: "checkmark")
                        .foregroundColor(.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .gusHandCursor()
    }

    private static func callClock(_ ms: Double) -> String {
        let total = Int(ms / 1000)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// One pending approval as a native card: what will happen, why it
/// parked, when the park expires, and the two resolutions. Shared
/// by the chat view (inline) and the sidebar queue — the buttons
/// call the same panel endpoint either way, and a resolution here
/// resolves it everywhere.
struct ApprovalCardView: View {
    @ObservedObject var model: DesktopModel
    let approval: PanelApproval

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("⏸ Parked — \(approval.summary)")
                .font(.callout)
                .fontWeight(.semibold)
            Text("Why: \(approval.reason) · No answer by \(GusFormat.time(approval.expiresAt)) counts as a denial.")
                .font(.caption)
                .foregroundColor(.secondary)
            HStack(spacing: 8) {
                Button("✅ Approve — exactly this") { model.resolve(approval, approve: true) }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .gusHandCursor()
                    .help("Approve — run exactly this action, once. The approval is spent as it is used; anything different parks again for a fresh yes.")
                Button("🚫 Deny") { model.resolve(approval, approve: false) }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .gusHandCursor()
                    .help("Deny — this action never runs. The job settles as denied, with a receipt, and the resolution lands in the Approvals history.")
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.orange.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.orange.opacity(0.35), lineWidth: 1)
        )
    }
}

// MARK: The Mac camera on stage (v0.90.7)

/// The camera's three shapes over the call stage, the
/// phone's: the self-view PiP in a corner (drag to
/// move, click to pop larger), the eye reflections
/// over the avatar's pupils when that option is on
/// (PiP gone, controls bottom-left, the phone's
/// arrangement), and the full stage when the avatar
/// is hidden — reflection only makes sense with eyes
/// on stage, so no-avatar falls back to the full
/// camera untouched and the operator is never left
/// without a self-view. Renders nothing while the
/// camera is off.
struct MacCameraStageOverlay: View {
    @ObservedObject var camera: MacCameraController
    @Binding var avatarHidden: Bool
    @Binding var eyeReflection: Bool
    @Binding var avatarFraming: String
    let toggleEye: () -> Void
    /// Pupil alignment per framing (v0.92.0), the
    /// phone's keys and defaults.
    @AppStorage("gus.eye2.face.dx") private var eyeFaceDX = 0.0
    @AppStorage("gus.eye2.face.dy") private var eyeFaceDY = -48.0
    @AppStorage("gus.eye2.face.spacing") private var eyeFaceSpacing = 56.0
    @AppStorage("gus.eye2.face.diameter") private var eyeFaceDiameter = 30.0
    @AppStorage("gus.eye2.upper.dx") private var eyeUpperDX = 0.0
    @AppStorage("gus.eye2.upper.dy") private var eyeUpperDY = -52.0
    @AppStorage("gus.eye2.upper.spacing") private var eyeUpperSpacing = 44.0
    @AppStorage("gus.eye2.upper.diameter") private var eyeUpperDiameter = 26.0
    @AppStorage("gus.eye2.full.dx") private var eyeFullDX = 0.0
    @AppStorage("gus.eye2.full.dy") private var eyeFullDY = -148.0
    @AppStorage("gus.eye2.full.spacing") private var eyeFullSpacing = 10.0
    @AppStorage("gus.eye2.full.diameter") private var eyeFullDiameter = 12.0
    @State private var eyeDragBase: CGSize? = nil
    private var eyeDX: Double { avatarFraming == "face" ? eyeFaceDX : avatarFraming == "full" ? eyeFullDX : eyeUpperDX }
    private var eyeDY: Double { avatarFraming == "face" ? eyeFaceDY : avatarFraming == "full" ? eyeFullDY : eyeUpperDY }
    private var eyeSpacing: Double { avatarFraming == "face" ? eyeFaceSpacing : avatarFraming == "full" ? eyeFullSpacing : eyeUpperSpacing }
    private var eyeDiameter: Double { avatarFraming == "face" ? eyeFaceDiameter : avatarFraming == "full" ? eyeFullDiameter : eyeUpperDiameter }
    private func setEyeAlignment(dx: Double? = nil, dy: Double? = nil,
                                 spacing: Double? = nil, diameter: Double? = nil) {
        switch avatarFraming {
        case "face":
            if let dx { eyeFaceDX = dx }; if let dy { eyeFaceDY = dy }
            if let spacing { eyeFaceSpacing = spacing }
            if let diameter { eyeFaceDiameter = diameter }
        case "full":
            if let dx { eyeFullDX = dx }; if let dy { eyeFullDY = dy }
            if let spacing { eyeFullSpacing = spacing }
            if let diameter { eyeFullDiameter = diameter }
        default:
            if let dx { eyeUpperDX = dx }; if let dy { eyeUpperDY = dy }
            if let spacing { eyeUpperSpacing = spacing }
            if let diameter { eyeUpperDiameter = diameter }
        }
    }
    private func resetEyeAlignment() {
        switch avatarFraming {
        case "face": setEyeAlignment(dx: 0, dy: -48, spacing: 56, diameter: 30)
        case "full": setEyeAlignment(dx: 0, dy: -148, spacing: 10, diameter: 12)
        default: setEyeAlignment(dx: 0, dy: -52, spacing: 44, diameter: 26)
        }
    }
    @Binding var pipOffset: CGSize
    @Binding var pipLarge: Bool
    let personaName: String

    private var eyeReflectionActive: Bool {
        eyeReflection && camera.isOn && !avatarHidden
    }

    var body: some View {
        if camera.isOn {
            if avatarHidden {
                fullStageCamera
            } else if eyeReflectionActive {
                ZStack {
                    eyeReflectionPair
                    VStack {
                        Spacer()
                        HStack {
                            cameraControlsRow
                            eyeAdjustRow
                            Spacer()
                        }
                    }
                }
            } else {
                VStack {
                    HStack {
                        Spacer()
                        cameraPiP
                    }
                    Spacer()
                }
            }
        }
    }

    /// No-avatar with the camera on: the camera takes
    /// the stage, the phone's edge-to-edge shape at
    /// the Mac stage's height, with the way back to
    /// the avatar floating over it.
    private var fullStageCamera: some View {
        MacCameraPreviewView(camera: camera)
            .frame(maxWidth: .infinity)
            .frame(height: 300)
            .background(Color.black)
            .cornerRadius(16)
            .clipped()
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 6) {
                    cameraControlsRow
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            avatarHidden = false
                        }
                    } label: {
                        Label("Show \(personaName)",
                              systemImage: "person.crop.circle")
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.black.opacity(0.55)))
                            .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)
                    .gusHandCursor()
                    .help("Bring the avatar back to the stage")
                }
                .padding(8)
            }
            .accessibilityLabel("Your camera, filling the stage")
    }

    /// The self-view picture-in-picture: the preview in
    /// a corner tile the operator can drag around the
    /// stage and click to pop larger (and back), the
    /// phone's sizes and gestures. The eye and
    /// camera-off controls float on the picture,
    /// always in reach while Watching.
    private var cameraPiP: some View {
        MacCameraPreviewView(camera: camera)
            .frame(width: pipLarge ? 232 : 148,
                   height: pipLarge ? 164 : 104)
            .background(Color.black)
            .cornerRadius(12)
            .clipped()
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.white.opacity(0.35), lineWidth: 1)
            }
            .overlay(alignment: .bottomLeading) {
                cameraControlsRow
                    .padding(6)
            }
            .contentShape(Rectangle())
            .onTapGesture { pipLarge.toggle() }
            .gesture(
                DragGesture()
                    .onChanged { value in
                        pipOffset = CGSize(
                            width: min(max(value.translation.width, -420), 24),
                            height: min(max(value.translation.height, -8), 200))
                    }
            )
            .offset(pipOffset)
            .accessibilityLabel("Your camera — drag to move, click to resize")
    }

    /// The controls that float on the camera: eye
    /// reflection (only with eyes on stage) and camera
    /// off — small circles over the picture, the
    /// phone's watch-controls language.
    private var cameraControlsRow: some View {
        HStack(spacing: 6) {
            if !avatarHidden {
                cameraMiniButton(
                    title: "Eye reflection",
                    systemImage: "eye",
                    filled: eyeReflection
                ) {
                    toggleEye()
                }
            }
            cameraMiniButton(
                title: "Camera off",
                systemImage: "video.slash.fill",
                filled: false
            ) {
                camera.turnOff()
            }
        }
    }

    private func cameraMiniButton(
        title: String, systemImage: String, filled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(Circle().fill(
                    filled ? GusTheme.gold : Color.black.opacity(0.55)))
                .foregroundColor(.white)
        }
        .buttonStyle(.plain)
        .gusHandCursor()
        .help(title)
        .accessibilityLabel(title)
    }

    /// The pupil reflections: two circles of the camera
    /// riding where the avatar's eyes sit in the
    /// ~300pt stage framing — upper center, symmetric
    /// — with a light ring and a gloss so they read as
    /// a reflection in an eye, not two small TVs. Drag
    /// moves the pair together, spacing preserved;
    /// click pops them larger and back, the PiP's
    /// gestures. The frames are the capture's latest
    /// stills, refreshed a few times a second — a
    /// reflection shimmers, it does not need to be live
    /// video, and the one preview surface stays the
    /// PiP's. The phone's proportions, against the Mac
    /// stage's 300.
    private var eyeAdjustRow: some View {
        HStack(spacing: 10) {
            Text("Pupils").font(.caption).fontWeight(.semibold)
            Text("Spacing").font(.caption).foregroundColor(.secondary)
            Button { setEyeAlignment(spacing: max(8, eyeSpacing - 4)) } label: {
                Image(systemName: "minus.circle.fill")
            }.help("Pupil spacing smaller")
            Button { setEyeAlignment(spacing: min(160, eyeSpacing + 4)) } label: {
                Image(systemName: "plus.circle.fill")
            }.help("Pupil spacing larger")
            Text("Size").font(.caption).foregroundColor(.secondary)
            Button { setEyeAlignment(diameter: max(8, eyeDiameter - 3)) } label: {
                Image(systemName: "minus.circle.fill")
            }.help("Pupil size smaller")
            Button { setEyeAlignment(diameter: min(72, eyeDiameter + 3)) } label: {
                Image(systemName: "plus.circle.fill")
            }.help("Pupil size larger")
            Button("Reset") { resetEyeAlignment() }
                .font(.caption).fontWeight(.semibold)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(Color.black.opacity(0.55)))
        .foregroundColor(.white)
    }

    private var eyeReflectionPair: some View {
        let diameter = CGFloat(eyeDiameter)
        return HStack(spacing: CGFloat(eyeSpacing)) {
            eyeReflectionCircle(diameter: diameter)
            eyeReflectionCircle(diameter: diameter)
        }
        .frame(width: CGFloat(eyeSpacing) + diameter * 2 + 44,
               height: diameter + 44)
        .contentShape(Rectangle())
        .offset(x: CGFloat(eyeDX), y: CGFloat(eyeDY))
        .highPriorityGesture(
            DragGesture(minimumDistance: 2)
                .onChanged { value in
                    if eyeDragBase == nil {
                        eyeDragBase = CGSize(width: eyeDX, height: eyeDY)
                    }
                    let base = eyeDragBase ?? .zero
                    setEyeAlignment(
                        dx: min(max(base.width + value.translation.width, -160), 160),
                        dy: min(max(base.height + value.translation.height, -200), 200))
                }
                .onEnded { _ in eyeDragBase = nil }
        )
        .accessibilityLabel("Your reflection in the avatar's eyes — drag to align with his eyes, spacing and size steppers below")
    }

    private func eyeReflectionCircle(diameter: CGFloat) -> some View {
        TimelineView(.periodic(from: .now, by: 0.15)) { _ in
            Group {
                if let image = camera.eyeReflectionImage() {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        // A reflection flips: the feed
                        // mirrors, as the preview layer
                        // mirrors it.
                        .scaleEffect(x: -1, y: 1)
                } else {
                    Color.black.opacity(0.85)
                }
            }
            .frame(width: diameter, height: diameter)
            .clipShape(Circle())
            .opacity(0.92)
            .overlay {
                Circle()
                    .stroke(Color.white.opacity(0.55), lineWidth: 1.5)
            }
            .overlay {
                // The gloss: a soft light fall from the
                // top of the eye, so the circle sits IN
                // the pupil rather than on the face.
                Circle()
                    .fill(
                        LinearGradient(
                            colors: [Color.white.opacity(0.28),
                                     Color.white.opacity(0.0)],
                            startPoint: .top,
                            endPoint: .center))
                    .allowsHitTesting(false)
            }
        }
    }
}

/// The camera's door in the call control bar: on/off,
/// the device picker when this Mac has more than one
/// camera, the eye-reflection switch, and — when the
/// camera can't run — the reason in plain words with
/// the way to the Camera privacy pane. The toggle the
/// phone calls Watching, in the bar the Mac already
/// folds away.
struct MacCameraControlRow: View {
    @ObservedObject var camera: MacCameraController
    @Binding var eyeReflection: Bool
    let avatarHidden: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Toggle("Camera — GUS can see through this Mac's camera", isOn: Binding(
                    get: { camera.isOn },
                    set: { on in
                        if on { camera.turnOn() } else { camera.turnOff() }
                    }))
                    .controlSize(.small)
                    .help("Watching, on this Mac: snapshots from the camera ground the call — Look narrates them, Listen keeps them silent. Frames live in memory only, are never saved, and the camera stops when the call ends.")
                if camera.devices.count > 1 {
                    Picker("Camera", selection: Binding(
                        get: { camera.selectedDeviceID ?? "" },
                        set: { camera.selectDevice($0.isEmpty ? nil : $0) })) {
                        Text("System default").tag("")
                        ForEach(camera.devices) { device in
                            Text(device.name).tag(device.id)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .frame(maxWidth: 220)
                    .help("Which camera GUS watches through — built-in, plugged in, or your iPhone's Continuity Camera. The pick is remembered.")
                }
            }
            if !avatarHidden {
                Toggle("Eye reflection — your camera window in the avatar's pupils", isOn: $eyeReflection)
                    .controlSize(.small)
                    .help("Off, your camera sits in its corner picture. On, it becomes two small circular reflections in the avatar's eyes, like seeing yourself in a real person's eyes — drag the pair to line up with his eyes, click to resize. Takes effect while the camera is on.")
            }
            if let problem = camera.problem {
                HStack(alignment: .top, spacing: 8) {
                    Text(problem)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("Open Camera settings") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                    .gusHandCursor()
                }
            }
        }
        .onAppear { camera.refreshDevices() }
    }
}
