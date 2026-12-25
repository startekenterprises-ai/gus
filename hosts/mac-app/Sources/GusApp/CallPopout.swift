import SwiftUI

/// Call popout + board-in-call (v0.100.16, Glenn: "see
/// the Endeavor board during a voice call, popout movable
/// / hideable to any side, talk about the board, share
/// the screen so GUS sees the board and other apps").
///
/// Mode matrix (call × board × share), Mac:
///   full  — the stage leads Chat, as before; board is
///           one rail click away and the popout button
///           in the top bar moves the call aside.
///   mini  — a floating panel over ANY section (board
///           main pane included): drag it anywhere, dock
///           it to any edge/corner, mute/end/expand stay
///           on it, board refresh and Share screen live
///           on it. The section underneath stays fully
///           usable — the panel takes only its own hits.
///   edge  — tucked to the chosen side as a slim tab;
///           one click brings the mini panel back. The
///           tab is never the only way back: the top
///           bar's popout button also restores it.
/// Screen share rides the iPhone's routes (screen-share
/// toggle + watch-frame camera "screen"); board context
/// rides the persona-context field, plainly labeled.
enum CallPopoutMode: String {
    case full, mini, edge
}

/// Where the mini panel docks / the tab tucks. Corners
/// and edge centers — any side, Glenn's words.
enum CallPopoutEdge: String, CaseIterable {
    case topLeading, top, topTrailing
    case leading, trailing
    case bottomLeading, bottom, bottomTrailing

    var label: String {
        switch self {
        case .topLeading: return "Top left"
        case .top: return "Top"
        case .topTrailing: return "Top right"
        case .leading: return "Left side"
        case .trailing: return "Right side"
        case .bottomLeading: return "Bottom left"
        case .bottom: return "Bottom"
        case .bottomTrailing: return "Bottom right"
        }
    }

    var alignment: Alignment {
        switch self {
        case .topLeading: return .topLeading
        case .top: return .top
        case .topTrailing: return .topTrailing
        case .leading: return .leading
        case .trailing: return .trailing
        case .bottomLeading: return .bottomLeading
        case .bottom: return .bottom
        case .bottomTrailing: return .bottomTrailing
        }
    }
}

/// The board snapshot that rides the call context:
/// blockers/decisions waiting first, then top open rows
/// by priority. Bounded (counts, per-line truncation,
/// whole-text cap), timestamped, plainly labeled as a
/// snapshot — never presented as live truth, and it
/// carries no token or secret of any kind.
enum MacBoardCallContext {
    static func snapshot(from rows: [MacBoardRow],
                         now: Date = Date())
        -> (text: String, note: String) {
        let open = rows.filter { !$0.isDone }
        let blockers = open.filter { $0.isBlockerish }
            .sorted { ($0.priority ?? 9) < ($1.priority ?? 9) }
        let top = open.filter { !$0.isBlockerish }
            .sorted { ($0.priority ?? 9) < ($1.priority ?? 9) }
        let stamp = DateFormatter()
        stamp.dateStyle = .none
        stamp.timeStyle = .short
        let when = stamp.string(from: now)
        func line(_ row: MacBoardRow) -> String {
            var text = "- [P\(row.priority ?? 9)] \(truncate(row.title, 120))"
            if let status = row.status, !status.isEmpty {
                text += " (\(truncate(status, 40)))"
            }
            if let next = row.next_todo, !next.isEmpty {
                text += " Next: \(truncate(next, 140))"
            }
            if let due = row.due_date, !due.isEmpty {
                text += " Due: \(due)"
            }
            return text
        }
        var parts: [String] = [
            "[Endeavor board snapshot — pulled \(when) at the operator's request so this call can talk about the board. It is a snapshot, not a live feed: rows may have moved since. Say so if it matters, and offer a refresh instead of guessing.]",
            "Open rows: \(open.count). Waiting/blocked: \(blockers.count).",
        ]
        if !blockers.isEmpty {
            parts.append("Blockers / decisions waiting on the operator:")
            parts.append(blockers.prefix(8).map(line).joined(separator: "\n"))
        }
        if !top.isEmpty {
            parts.append("Top open rows by priority:")
            parts.append(top.prefix(8).map(line).joined(separator: "\n"))
        }
        if blockers.isEmpty && top.isEmpty {
            parts.append("No open rows on the board right now.")
        }
        var text = parts.joined(separator: "\n")
        if text.count > 3_000 {
            text = String(text.prefix(3_000)) + "\n[snapshot truncated]"
        }
        let note = "Board context in this call: \(blockers.count) waiting/blocked, \(open.count) open — refreshed \(when). Ask GUS about the board, or Refresh after it moves."
        return (text, note)
    }

    private static func truncate(_ text: String, _ cap: Int) -> String {
        let flat = text
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespaces)
        return flat.count <= cap ? flat : String(flat.prefix(cap)) + "…"
    }
}

/// The floating mini call panel (v0.100.16): the call's
/// essentials over whatever section is up — who, phase,
/// mute, end, expand back to the full stage, dock/hide
/// to any side, board-context refresh, and Share screen
/// with its live indicator and Stop. Draggable by its
/// header; the drag offset is session state, the dock
/// edge persists. Split into small subviews on purpose
/// (the type-checker budget rule).
struct MacCallMiniPanel: View {
    @ObservedObject var model: DesktopModel
    @State private var dragOffset: CGSize = .zero
    @State private var dragBase: CGSize = .zero

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            phaseLine
            controlsRow
            Divider()
            boardRow
            shareRow
        }
        .padding(12)
        .frame(width: 300)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(GusTheme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(model.screenSharing
                        ? Color.red.opacity(0.7) : GusTheme.hairline,
                        lineWidth: model.screenSharing ? 2 : 1))
        .shadow(radius: 12)
        .offset(dragOffset)
        .accessibilityLabel("Call mini panel — drag the header to move it; the board stays usable underneath")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(nsImage: model.displayAvatarImage)
                .resizable()
                .scaledToFill()
                .frame(width: 34, height: 34)
                .clipShape(Circle())
                .overlay(Circle().stroke(
                    GusTheme.gold.opacity(0.55), lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 1) {
                Text(model.displayName)
                    .font(.headline)
                    .lineLimit(1)
                Text(model.voiceMuted ? "Muted" : phaseWords)
                    .font(.caption2)
                    .foregroundColor(model.voiceMuted ? .orange : .secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            dockMenu
            Button {
                model.setCallPopoutMode(.edge)
            } label: {
                Image(systemName: "minus.circle")
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .help("Hide the call panel to the \(model.callPopoutEdge.label.lowercased()) edge — the call keeps going; click the tab (or the top bar's popout button) to bring it back")
            .accessibilityLabel("Hide call panel to edge")
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture()
                .onChanged { value in
                    dragOffset = CGSize(
                        width: dragBase.width + value.translation.width,
                        height: dragBase.height + value.translation.height)
                }
                .onEnded { _ in dragBase = dragOffset }
        )
    }

    private var phaseWords: String {
        switch model.voicePhase {
        case "thinking": return "Thinking…"
        case "speaking": return "Speaking — talk over him to interrupt"
        default: return "Listening…"
        }
    }

    private var phaseLine: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(model.voiceMuted ? Color.orange : Color.green)
                .frame(width: 8, height: 8)
            Text(model.voiceMuted
                 ? "Muted — GUS can't hear you"
                 : "On call — the board underneath stays live")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
            if model.screenSharing {
                Label("Sharing screen", systemImage: "rectangle.on.rectangle")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundColor(.red)
            }
        }
    }

    private var controlsRow: some View {
        HStack(spacing: 8) {
            Button {
                model.toggleVoiceMute()
            } label: {
                Label(model.voiceMuted ? "Unmute" : "Mute",
                      systemImage: model.voiceMuted
                        ? "mic.slash.fill" : "mic.fill")
            }
            .gusHandCursor()
            Button {
                model.section = .chat
                model.setCallPopoutMode(.full)
            } label: {
                Label("Expand", systemImage: "arrow.up.left.and.arrow.down.right")
            }
            .gusHandCursor()
            .help("Back to the full call stage in Chat")
            Spacer(minLength: 4)
            Button(role: .destructive) {
                model.endVoiceCall()
            } label: {
                Label("End", systemImage: "phone.down.fill")
            }
            .gusHandCursor()
            .help("End the call — microphone and screen sharing close with it")
        }
        .controlSize(.small)
    }

    private var boardRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Label("Endeavor board", systemImage: "list.bullet.rectangle")
                    .font(.caption)
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
                Button("Open board") {
                    model.section = .board
                }
                .controlSize(.small)
                .gusHandCursor()
                Button {
                    model.refreshBoardCallContext()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .controlSize(.small)
                .gusHandCursor()
                .help("Pull the current blockers and top rows into this call's context, so GUS talks about the board as it is now")
            }
            Text(model.boardCallContextNote)
                .font(.caption2)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var shareRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                if model.screenSharing {
                    Label("GUS sees this screen",
                          systemImage: "eye.fill")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.red)
                    Spacer(minLength: 4)
                    Button("Stop sharing") {
                        model.stopScreenShare()
                    }
                    .controlSize(.small)
                    .gusHandCursor()
                } else {
                    Button {
                        model.startScreenShare()
                    } label: {
                        Label("Share screen with GUS",
                              systemImage: "rectangle.on.rectangle")
                    }
                    .controlSize(.small)
                    .gusHandCursor()
                    .help("Let GUS see this Mac's screen during the call — the board, other apps, whatever is up. A snapshot every few seconds, in memory only, never saved. You start it, you stop it; it ends with the call.")
                    Spacer(minLength: 4)
                }
            }
            if let notice = model.screenShareNotice {
                Text(notice)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var dockMenu: some View {
        Menu {
            ForEach(CallPopoutEdge.allCases, id: \.rawValue) { edge in
                Button {
                    model.setCallPopoutEdge(edge)
                    dragOffset = .zero
                    dragBase = .zero
                } label: {
                    if edge == model.callPopoutEdge {
                        Label(edge.label, systemImage: "checkmark")
                    } else {
                        Text(edge.label)
                    }
                }
            }
        } label: {
            Image(systemName: "pin")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 22)
        .help("Dock the call panel to any side or corner")
        .accessibilityLabel("Dock call panel")
    }
}

/// The tucked-away call (v0.100.16): a slim tab on the
/// chosen edge. It still says the call is live (and
/// whether the screen is shared), mute and end stay one
/// click away, and one click on the tab restores the
/// mini panel. Hiding the panel never hides the fact of
/// the call.
struct MacCallEdgeTab: View {
    @ObservedObject var model: DesktopModel

    var body: some View {
        HStack(spacing: 6) {
            Button {
                model.setCallPopoutMode(.mini)
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(model.screenSharing ? Color.red
                              : model.voiceMuted ? Color.orange
                              : Color.green)
                        .frame(width: 8, height: 8)
                    Text(model.screenSharing ? "Call · sharing" : "Call")
                        .font(.caption)
                        .fontWeight(.semibold)
                    Image(systemName: "plus.circle")
                        .font(.caption2)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Capsule().fill(GusTheme.surface))
                .overlay(Capsule().stroke(
                    model.screenSharing
                        ? Color.red.opacity(0.7) : GusTheme.hairline))
                .shadow(radius: 6)
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .help("Call panel tucked to the \(model.callPopoutEdge.label.lowercased()) — click to bring it back; the call never paused")
            .accessibilityLabel("Show call panel")
            Button {
                model.toggleVoiceMute()
            } label: {
                Image(systemName: model.voiceMuted
                      ? "mic.slash.fill" : "mic.fill")
                    .padding(7)
                    .background(Circle().fill(GusTheme.surface))
                    .overlay(Circle().stroke(GusTheme.hairline))
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .help(model.voiceMuted ? "Unmute" : "Mute")
            .accessibilityLabel(model.voiceMuted ? "Unmute" : "Mute")
            Button {
                model.endVoiceCall()
            } label: {
                Image(systemName: "phone.down.fill")
                    .foregroundColor(.white)
                    .padding(7)
                    .background(Circle().fill(Color.red))
            }
            .buttonStyle(.plain)
            .gusHandCursor()
            .help("End the call")
            .accessibilityLabel("End call")
        }
        .padding(10)
    }
}
