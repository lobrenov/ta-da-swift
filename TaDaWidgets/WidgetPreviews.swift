// Previews: each family with rows, nothing due, and no folder.
import SwiftUI
import WidgetKit

private extension WidgetSnapshot {
    private static func row(_ title: String, _ date: String, late: Bool = false, doing: Bool = false, deadline: String? = nil) -> Row {
        Row(title: title, path: title + ".md", date: date, isOverdue: late, isDoing: doing, due: deadline == nil ? date : nil, deadline: deadline)
    }

    static let sample = WidgetSnapshot(
        hasFolder: true, today: "2026-11-24",
        todayRows: [
            row("Windows line endings", "2026-11-05", late: true, doing: true),
            row("Book a dentist check-up", "2026-10-28", late: true),
            row("Return library books", "2026-11-04", late: true),
            row("Pay the invoice", "2026-11-23", late: true, deadline: "2026-11-23"),
            row("Order a standing desk", "2026-11-24"),
        ],
        doneTodayCount: 2,
        days: [
            Day(date: "2026-11-25", rows: [row("Pack the kitchen", "2026-11-25"), row("Renew the car registration", "2026-11-25", deadline: "2026-11-25")]),
            Day(date: "2026-11-27", rows: [row("Back up the game saves", "2026-11-27")]),
        ],
        next: nil, light: .ayuLight, dark: .ayuMirage)

    static let clear = WidgetSnapshot(
        hasFolder: true, today: "2026-11-24", todayRows: [], doneTodayCount: 3,
        days: [Day(date: "2026-11-25", rows: [row("Pack the kitchen", "2026-11-25"), row("Submit timesheet", "2026-11-25"), row("Water the plants", "2026-11-25")])],
        next: row("Pack the kitchen", "2026-11-25"), light: .ayuLight, dark: .ayuMirage)

    static let noFolder = WidgetSnapshot(
        hasFolder: false, today: "2026-11-24", todayRows: [], doneTodayCount: 0,
        days: [], next: nil, light: .ayuLight, dark: .ayuMirage)
}

private let previewEntries = [WidgetSnapshot.sample, .clear, .noFolder].map { WidgetEntry(date: .now, snapshot: $0) }

#Preview("Today small", as: .systemSmall) {
    TodayWidget()
} timeline: {
    for entry in previewEntries { entry }
}

#Preview("Today medium", as: .systemMedium) {
    TodayWidget()
} timeline: {
    for entry in previewEntries { entry }
}

#Preview("Add Task", as: .systemSmall) {
    AddTaskWidget()
} timeline: {
    for entry in previewEntries { entry }
}

#Preview("Agenda", as: .systemLarge) {
    AgendaWidget()
} timeline: {
    for entry in previewEntries { entry }
}

#if os(iOS)
#Preview("Lock inline", as: .accessoryInline) {
    TodayWidget()
} timeline: {
    for entry in previewEntries { entry }
}

#Preview("Lock circular", as: .accessoryCircular) {
    TodayWidget()
} timeline: {
    for entry in previewEntries { entry }
}

#Preview("Lock rectangular", as: .accessoryRectangular) {
    TodayWidget()
} timeline: {
    for entry in previewEntries { entry }
}
#endif
