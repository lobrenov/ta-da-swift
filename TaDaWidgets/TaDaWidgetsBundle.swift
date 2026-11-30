import SwiftUI
import WidgetKit

@main
struct TaDaWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        AddTaskWidget()
        AgendaWidget()
        AddTaskControl()
        AgendaControl()
    }
}
