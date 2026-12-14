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

    var body: some Scene {
        WindowGroup {
            TabView(selection: $page) {
                WatchCommunicatorView(
                    model: communicator,
                    snapshot: snapshotModel.snapshot,
                    openChat: { page = 1 })
                    .tag(0)
                WatchChatView(model: communicator)
                    .tag(1)
                WatchDisplayBoardView(model: communicator, startCall: {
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
            .onChange(of: snapshotModel.snapshot?.generatedAt) { _, _ in
                communicator.applyPhoneBoard(from: snapshotModel.snapshot)
            }
            // Complication taps (v0.92.1): Talk to Gus lands
            // on the communicator ready to talk — dictation
            // opens; GUS status lands on the status page.
            .onOpenURL { url in
                switch url.host {
                case "talk":
                    page = 0
                    communicator.needsDictation = true
                case "status":
                    page = 3
                default:
                    page = 0
                }
            }
        }
    }
}
