import CoreGraphics
import Testing
@testable import TaDa

#if os(macOS)
@MainActor @Suite struct RailWidthTests {
    @Test func windowMinimumFollowsRailAndPanels() {
        #expect(RailSplitView.windowMinWidth(compact: false, agendaPanel: false) == CGFloat(772))
        #expect(RailSplitView.windowMinWidth(compact: true, agendaPanel: false) == CGFloat(740))
        #expect(RailSplitView.windowMinWidth(compact: false, agendaPanel: true) == CGFloat(1100))
    }

    @Test func panelsKeepTheirWidthsWhenTheyFit() {
        let widths = RailSplitView.drawnWidths(list: 352, agenda: 320, fixed: 460, total: 1200)
        #expect(widths.list == 352 && widths.agenda == 320)
    }

    @Test func agendaPanelGivesWayBeforeTheList() {
        let widths = RailSplitView.drawnWidths(list: 400, agenda: 400, fixed: 460, total: 1200)
        #expect(widths.list == 400 && widths.agenda == 340)
    }

    @Test func panelsStopAtTheirMinimums() {
        let widths = RailSplitView.drawnWidths(list: 400, agenda: 400, fixed: 460, total: 900)
        #expect(widths.list == 320 && widths.agenda == 320)
    }

    @Test func noAgendaPanelDrawsNone() {
        let widths = RailSplitView.drawnWidths(list: 500, agenda: nil, fixed: 452, total: 900)
        #expect(widths.list == 448 && widths.agenda == 0)
    }
}
#endif
