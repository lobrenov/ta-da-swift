// Add Task and Agenda, for Control Centre, the Lock Screen, the Action Button and the Mac's menu bar.
import AppIntents
import Foundation
import SwiftUI
import WidgetKit

struct AddTaskControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "AddTask") {
            ControlWidgetButton(action: AddTaskControlIntent()) {
                Label("Add Task", systemImage: "plus")
            }
        }
        .displayName("Add Task")
        .description(addTaskDescription)
    }
}

struct AgendaControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "Agenda", provider: TodayCountProvider()) { count in
            ControlWidgetButton(action: AgendaControlIntent()) {
                Label("Agenda", systemImage: "calendar")
                if let count { Text("\(count) today") }
            }
        }
        .displayName("Agenda")
        .description("Opens Ta Da on today")
    }
}

/// Today's open tasks from the snapshot, moved on to today; nil with no folder.
struct TodayCountProvider: ControlValueProvider {
    var previewValue: Int? { 6 }

    func currentValue() async throws -> Int? {
        guard let snapshot = WidgetSnapshot.read(), snapshot.hasFolder else { return nil }
        return snapshot.rolled(to: WidgetDay.string(.now)).openCount
    }
}

/// What Add Task does: Quick Entry on the Mac, a new task on iPhone.
#if os(macOS)
let addTaskDescription: LocalizedStringResource = "Opens Quick Entry"
#else
let addTaskDescription: LocalizedStringResource = "Opens a new task"
#endif
