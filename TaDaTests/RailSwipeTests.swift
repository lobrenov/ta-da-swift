import CoreGraphics
import Testing
@testable import TaDa

@MainActor
struct RailSwipeTests {
    @Test func backOverTheRailOrListPanelLeavesAPage() {
        #expect(RailSplitView.goesBack(x: 30, listEdge: 428, onPage: true))
        #expect(RailSplitView.goesBack(x: 427, listEdge: 428, onPage: true))
    }

    @Test func backDoesNothingOverARootList() {
        #expect(!RailSplitView.goesBack(x: 200, listEdge: 428, onPage: false))
    }

    @Test func backDoesNothingPastTheListPanel() {
        #expect(!RailSplitView.goesBack(x: 428, listEdge: 428, onPage: true))
        #expect(!RailSplitView.goesBack(x: 900, listEdge: 428, onPage: true))
    }
}
