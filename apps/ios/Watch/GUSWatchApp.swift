import SwiftUI

/// GUS on the wrist. It began (v0.25.0) as a glance —
/// is GUS up, which brain, what Shield last caught — and
/// gained approvals (v0.27.0) and complications (v0.92.1).
/// v0.92.2 makes it a communicator: the persona's
/// portrait fills the screen, Call / Chat / Mic ride the
/// bottom, the whole shelf is a swipe away, and a display
/// board page turns the wrist into a sign.
///
/// The Watch still holds no credentials and talks to no
/// core and no cloud: status arrives from the iPhone as
/// a WatchSnapshot, utterances ride WatchConnectivity to
/// the iPhone's Shield gate and persona brain route, and
/// replies ride back to be shown and spoken here.
@main
struct GUSWatchApp: App {
    @StateObject private var snapshotModel = WatchSnapshotModel()
    @StateObject private var communicator = WatchCommunicatorModel()
    @State private var page = 0
    @State private var launchHandled = false

    var body: some Scene {
        WindowGroup {
            Group {
                if communicator.callActive {
                    // Page lock (v0.92.13, Glenn): while
                    // a call runs there is no page TabView
                    // for the crown to scroll — the crown
                    // is the reply volume, and swiping
                    // away mid-call is not a thing. Pages
                    // return when the call ends.
                    WatchCommunicatorView(
                        model: communicator,
                        snapshot: snapshotModel.snapshot,
                        openChat: {},
                        closeToBoard: { page = 2 })
                } else {
                    pages
                }
            }
            .onAppear {
                // Launch-into-call (v0.92.13): opening
                // GUS starts the call, once per launch,
                // when the wrist toggle says so — the
                // Siri "open GUS" chest-badge route.
                guard !launchHandled else { return }
                launchHandled = true
                if communicator.launchIntoCall, !communicator.callActive {
                    page = 0
                    let shelf = communicator.shelf(from: snapshotModel.snapshot)
                    communicator.startCall(
                        to: communicator.selectedPersona(
                            in: shelf, snapshot: snapshotModel.snapshot))
                }
            }
            .onChange(of: snapshotModel.snapshot?.generatedAt) { _, _ in
                communicator.applyPhoneBoard(from: snapshotModel.snapshot)
            }
            // Complication taps (v0.92.1; fixed v0.92.19,
            // Glenn: Talk landed on the text/dictation
            // screen). Talk to Gus lands on the voice
            // call screen, and auto-starts the call when
            // start-call-on-open is enabled; GUS status
            // lands on the status page.
            .onOpenURL { url in
                switch url.host {
                case "talk":
                    page = 0
                    if communicator.launchIntoCall, !communicator.callActive {
                        let shelf = communicator.shelf(from: snapshotModel.snapshot)
                        communicator.startCall(
                            to: communicator.selectedPersona(
                                in: shelf, snapshot: snapshotModel.snapshot))
                    }
                case "status":
                    page = 3
                default:
                    page = 0
                }
            }
        }
    }

    private var pages: some View {
            TabView(selection: $page) {
                WatchCommunicatorView(
                    model: communicator,
                    snapshot: snapshotModel.snapshot,
                    openChat: { page = 1 },
                    closeToBoard: { page = 2 })
                    .tag(0)
                WatchChatView(model: communicator)
                    .tag(1)
                WatchDisplayBoardView(
                    model: communicator,
                    snapshot: snapshotModel.snapshot,
                    startCall: {
                    page = 0
                    let shelf = communicator.shelf(from: snapshotModel.snapshot)
                    communicator.startCall(
                        to: communicator.selectedPersona(
                            in: shelf, snapshot: snapshotModel.snapshot))
                })
                    .tag(2)
                WatchRootView(model: snapshotModel)
                    .tag(3)
                WatchSettingsView(model: communicator)
                    .tag(4)
            }
            .tabViewStyle(.verticalPage)
    }
}
