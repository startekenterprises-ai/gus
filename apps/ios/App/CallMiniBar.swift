import SwiftUI

extension Notification.Name {
    /// "See board" from the call screen (v0.100.16):
    /// RootView answers by selecting the board tab; the
    /// call cover dismisses itself and the mini bar
    /// floats over the board.
    static let gusShowBoardTab =
        Notification.Name("gus.showBoardTab")
}

/// Board-in-call + mini call bar (v0.100.16, Glenn: "see
/// the Endeavor board during a voice call, call popout
/// movable/hideable to any side, talk about the board").
///
/// Mode matrix (call × board × share), iPhone:
///   full call — the cover, as before; "See board"
///               minimizes it without ending anything.
///   mini bar  — floats over the tabs (board tab
///               included): drag it anywhere, dock or
///               hide it to any side, mute/end/expand
///               stay on it, board refresh rides it.
///               The board underneath keeps every tap
///               outside the bar's own bounds.
///   edge tab  — tucked to the chosen side, still
///               saying the call is live; one tap
///               restores the bar, and the bar's Expand
///               restores the full call. No stranded
///               state: hiding never hides the call.
/// Screen share is the ReplayKit broadcast that already
/// ships (v0.45.0, system consent every time); the mini
/// bar carries its live indicator, and the full call
/// screen keeps the picker + guided photo path.

/// The board snapshot riding the call context: fetched
/// with the board's own client/token, built bounded and
/// plainly labeled, handed to CallSession (Core: persona
/// context; on-device: one labeled stage direction per
/// refresh). The token never enters the snapshot.
final class BoardCallContextStore: ObservableObject {
    static let shared = BoardCallContextStore()

    @Published private(set) var snapshotText: String?
    @Published private(set) var note =
        "Board context not loaded yet — Refresh pulls the current blockers and top rows into this call."
    @Published private(set) var revision = 0
    private var refreshing = false

    func refresh() {
        guard !refreshing else { return }
        guard BoardSettings.isConnected else {
            snapshotText = nil
            note = "Board not connected — paste your Portal token on the Endeavor board tab, then Refresh. The call runs without board context until then."
            return
        }
        refreshing = true
        note = "Refreshing board context…"
        Task { [weak self] in
            let rows = try? await BoardClient().allRows()
            await MainActor.run {
                guard let self else { return }
                self.refreshing = false
                guard let rows else {
                    self.note = "Board refresh failed — the call keeps the last snapshot it had. Check the Portal token on the board tab."
                    return
                }
                let snapshot = Self.snapshot(from: rows)
                self.snapshotText = snapshot.text
                self.note = snapshot.note
                self.revision += 1
                CallSession.shared.boardContextRefreshed()
            }
        }
    }

    static func snapshot(from rows: [BoardRow],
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
        func line(_ row: BoardRow) -> String {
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

/// Where the mini bar docks / the tab tucks — any side.
enum CallMiniEdge: String, CaseIterable {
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

/// The floating mini call bar over the tabs. RootView
/// shows it while a call is live and the full call cover
/// is down; Expand re-presents the cover (same session,
/// nothing restarts).
struct CallMiniBar: View {
    @ObservedObject private var call = CallSession.shared
    @ObservedObject private var board = BoardCallContextStore.shared
    @AppStorage("gus.call.miniEdge") private var edgeRaw =
        CallMiniEdge.top.rawValue
    @State private var tucked = false
    @State private var dragOffset: CGSize = .zero
    @State private var dragBase: CGSize = .zero
    var onExpand: () -> Void

    private var edge: CallMiniEdge {
        CallMiniEdge(rawValue: edgeRaw) ?? .top
    }

    /// Only the bar/tab itself — RootView places it with
    /// an overlay alignment, so there is no full-screen
    /// hit region and the board underneath keeps every
    /// tap outside the bar's own bounds.
    var body: some View {
        Group {
            if tucked {
                edgeTab
            } else {
                miniBar
            }
        }
        .padding(10)
    }

    private var miniBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            controlsRow
            boardRow
        }
        .padding(12)
        .frame(maxWidth: 360)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemBackground)))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(call.screenSharing
                        ? Color.red.opacity(0.7)
                        : Color.secondary.opacity(0.3),
                        lineWidth: call.screenSharing ? 2 : 1))
        .shadow(radius: 10)
        .offset(dragOffset)
        .accessibilityLabel("Call mini bar — drag the top row to move it; the board stays usable underneath")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(call.screenSharing ? Color.red
                      : call.isMuted ? Color.orange : Color.green)
                .frame(width: 9, height: 9)
            VStack(alignment: .leading, spacing: 1) {
                Text(call.screenSharing
                     ? "On call · sharing your screen"
                     : "On call with GUS")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                Text(call.isMuted ? "Muted — GUS can't hear you"
                     : phaseWords)
                    .font(.caption2)
                    .foregroundColor(call.isMuted ? .orange : .secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            dockMenu
            Button {
                tucked = true
            } label: {
                Image(systemName: "minus.circle")
                    .font(.title3)
            }
            .accessibilityLabel("Hide call bar to the \(edge.label.lowercased()) edge — the call keeps going")
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    dragOffset = CGSize(
                        width: dragBase.width + value.translation.width,
                        height: dragBase.height + value.translation.height)
                }
                .onEnded { _ in dragBase = dragOffset }
        )
    }

    private var phaseWords: String {
        switch call.corePhase {
        case "thinking": return "Thinking…"
        case "speaking": return "Speaking — talk over him to interrupt"
        default: return "Listening…"
        }
    }

    private var controlsRow: some View {
        HStack(spacing: 10) {
            Button {
                call.setMuted(!call.isMuted)
            } label: {
                Label(call.isMuted ? "Unmute" : "Mute",
                      systemImage: call.isMuted
                        ? "mic.slash.fill" : "mic.fill")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(
                        call.isMuted ? Color.orange
                            : Color.secondary.opacity(0.15)))
                    .foregroundColor(call.isMuted ? .white : .primary)
            }
            .buttonStyle(.plain)
            Button {
                onExpand()
            } label: {
                Label("Expand", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.accentColor))
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Expand to the full call screen")
            Spacer(minLength: 4)
            Button {
                call.endCall()
            } label: {
                Label("End", systemImage: "phone.down.fill")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(Color.red))
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End call")
        }
    }

    private var boardRow: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Label("Endeavor board", systemImage: "list.bullet.rectangle")
                    .font(.caption)
                    .fontWeight(.semibold)
                Spacer(minLength: 4)
                Button {
                    board.refresh()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.caption)
                }
                .accessibilityLabel("Refresh board context into this call")
            }
            Text(board.note)
                .font(.caption2)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var dockMenu: some View {
        Menu {
            ForEach(CallMiniEdge.allCases, id: \.rawValue) { candidate in
                Button {
                    edgeRaw = candidate.rawValue
                    dragOffset = .zero
                    dragBase = .zero
                } label: {
                    if candidate == edge {
                        Label(candidate.label, systemImage: "checkmark")
                    } else {
                        Text(candidate.label)
                    }
                }
            }
        } label: {
            Image(systemName: "pin")
                .font(.title3)
        }
        .accessibilityLabel("Dock call bar to any side")
    }

    private var edgeTab: some View {
        HStack(spacing: 8) {
            Button {
                tucked = false
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(call.screenSharing ? Color.red
                              : call.isMuted ? Color.orange
                              : Color.green)
                        .frame(width: 8, height: 8)
                    Text(call.screenSharing ? "Call · sharing" : "Call")
                        .font(.caption)
                        .fontWeight(.semibold)
                    Image(systemName: "plus.circle")
                        .font(.caption2)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Capsule().fill(
                    Color(.secondarySystemBackground)))
                .overlay(Capsule().stroke(
                    call.screenSharing
                        ? Color.red.opacity(0.7)
                        : Color.secondary.opacity(0.3)))
                .shadow(radius: 6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Show call bar — the call never paused")
            Button {
                call.setMuted(!call.isMuted)
            } label: {
                Image(systemName: call.isMuted
                      ? "mic.slash.fill" : "mic.fill")
                    .padding(9)
                    .background(Circle().fill(
                        Color(.secondarySystemBackground)))
                    .overlay(Circle().stroke(
                        Color.secondary.opacity(0.3)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(call.isMuted ? "Unmute" : "Mute")
            Button {
                call.endCall()
            } label: {
                Image(systemName: "phone.down.fill")
                    .foregroundColor(.white)
                    .padding(9)
                    .background(Circle().fill(Color.red))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("End call")
        }
    }
}
