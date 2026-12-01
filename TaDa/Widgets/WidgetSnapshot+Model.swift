// Builds the widgets' snapshot from the Agenda's lists and the shown schemes.
import Foundation
import TaDaCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

extension AppModel {
    var widgetSnapshot: WidgetSnapshot {
        let light = WidgetSnapshot.Colors(theme: shownLightScheme), dark = WidgetSnapshot.Colors(theme: shownDarkScheme)
        guard state == .ready else {
            return WidgetSnapshot(hasFolder: false, today: today.description, todayRows: [], doneTodayCount: 0, days: [],
                                  next: nil, light: light, dark: dark)
        }
        func row(_ item: Item, date: LocalDate, isOverdue: Bool) -> WidgetSnapshot.Row {
            let p = item.properties
            return WidgetSnapshot.Row(title: item.title, path: item.path, date: date.description, isOverdue: isOverdue,
                                      isDoing: p.status == .doing, due: p.dueDate?.description, deadline: p.deadline?.description)
        }
        let rows = todayTasks.filter { !$0.properties.status.isClosed }.map { item in
            let date = [item.properties.dueDate, item.properties.deadline].compactMap { $0 }.min() ?? today
            return row(item, date: date, isOverdue: date < today)
        }
        let lastDay = today.adding(days: 7)
        var days: [WidgetSnapshot.Day] = []
        for entry in upcoming where entry.date <= lastDay {
            let row = row(entry.item, date: entry.date, isOverdue: false)
            if days.last?.date == row.date {
                if !days[days.count - 1].rows.contains(where: { $0.path == row.path }) { days[days.count - 1].rows.append(row) }
            } else {
                days.append(WidgetSnapshot.Day(date: row.date, rows: [row]))
            }
        }
        return WidgetSnapshot(
            hasFolder: true, today: today.description, todayRows: rows,
            doneTodayCount: todayTasks.count { $0.properties.status == .done },
            days: days, next: upcoming.first.map { row($0.item, date: $0.date, isOverdue: false) }, light: light, dark: dark)
    }
}

extension WidgetSnapshot.Colors {
    init(theme: Theme) {
        func hex(_ color: PlatformColor) -> String {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            #if os(macOS)
            (color.usingColorSpace(.sRGB) ?? color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            #else
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            #endif
            return String(format: "#%02x%02x%02x", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
        }
        self.init(accent: hex(theme.accent), link: hex(theme.link), due: hex(theme.due), deadline: hex(theme.deadline), done: hex(theme.done),
                  doing: hex(theme.doing), muted: hex(theme.muted), text: hex(theme.fg), strong: hex(theme.strong),
                  background: hex(theme.bg))
    }
}
