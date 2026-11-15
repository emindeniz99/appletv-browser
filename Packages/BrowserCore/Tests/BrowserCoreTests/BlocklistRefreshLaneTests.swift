import BrowserCore
import Foundation
import Testing

/// Block lists download several MB (EasyList alone is 2 MB) from the app's own timer: at launch and each time the
/// app returns to the front, which is also when the owner starts loading a page. Those downloads must give way to
/// the page (background lane), but a refresh the owner asks for by turning a list on must not crawl behind it.
@Suite struct BlocklistRefreshLaneTests {
    @Test("A refresh the app starts by itself goes in the background lane")
    func appStartedIsBackground() {
        var lane = RefreshLane()
        lane.requested(by: .app)
        #expect(lane.networkServiceType == .background)
    }

    @Test("A refresh the owner starts keeps the default lane, so it stays fast")
    func ownerStartedIsDefault() {
        var lane = RefreshLane()
        lane.requested(by: .owner)
        #expect(lane.networkServiceType == .default)
    }

    @Test("An owner's request that joins a run the app started lifts the rest of that run out of the background")
    func ownerJoiningARunLiftsIt() {
        var lane = RefreshLane()
        lane.requested(by: .app)
        lane.requested(by: .owner)
        #expect(lane.networkServiceType == .default)
        // And an app request that joins an owner's run does not push it back.
        lane.requested(by: .app)
        #expect(lane.networkServiceType == .default)
    }

    @Test("The next run starts in the background again: one owner request is not a standing exemption")
    func finishedRunResets() {
        var lane = RefreshLane()
        lane.requested(by: .owner)
        lane.finished()
        lane.requested(by: .app)
        #expect(lane.networkServiceType == .background)
    }
}
