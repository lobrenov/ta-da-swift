// `YYYY-MM-DD` days for the widgets: today's string, labels as the app's rows word them, and a row's date chip.
import Foundation

/// `YYYY-MM-DD` strings as calendar days.
nonisolated enum WidgetDay {
    static var calendar: Calendar { .autoupdatingCurrent }

    static func string(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    static func date(_ day: String) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// Whole days from `day` to `other`.
    static func days(from day: String, to other: String) -> Int {
        guard let a = date(day), let b = date(other) else { return 0 }
        return calendar.dateComponents([.day], from: a, to: b).day ?? 0
    }

    static func adding(_ days: Int, to day: String) -> String {
        date(day).flatMap { calendar.date(byAdding: .day, value: days, to: $0) }.map(string) ?? day
    }

    /// "Sat 3 Oct"
    static func weekdayDayMonth(_ day: String) -> String {
        date(day)?.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) ?? day
    }

    /// The Agenda's row label: "Today", a weekday within the next six days, else "3 Oct" ("3 Oct 2026" in another year).
    static func rowLabel(_ day: String, today: String) -> String {
        guard let date = date(day) else { return day }
        let days = days(from: today, to: day)
        if days == 0 { return "Today" }
        if (1...6).contains(days) { return date.formatted(.dateTime.weekday(.abbreviated)) }
        let sameYear = day.prefix(4) == today.prefix(4)
        return sameYear ? date.formatted(.dateTime.day().month(.abbreviated)) : date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// A deadline's distance: "Today", "3 days left" or "1 day late".
    static func deadlineLabel(_ day: String, today: String) -> String {
        let days = days(from: today, to: day)
        if days == 0 { return "Today" }
        let n = abs(days)
        return "\(n) day\(n == 1 ? "" : "s") \(days > 0 ? "left" : "late")"
    }
}

nonisolated extension WidgetSnapshot {
    /// A row's date chip, as the Agenda's rows show one.
    struct Chip: Equatable, Sendable {
        var text: String
        var isLate: Bool
    }
}

nonisolated extension WidgetSnapshot.Row {
    /// In Today, as the Agenda's: the deadline's distance when there is one, else the due date when it has passed, else
    /// none. On a coming day, that day, as a deadline's distance when the row is its deadline.
    func chip(today: String) -> WidgetSnapshot.Chip? {
        if date <= today {
            if let deadline { return .init(text: WidgetDay.deadlineLabel(deadline, today: today), isLate: deadline <= today) }
            if let due, due < today { return .init(text: WidgetDay.rowLabel(due, today: today), isLate: true) }
            return nil
        }
        if deadline == date { return .init(text: WidgetDay.deadlineLabel(date, today: today), isLate: false) }
        return .init(text: WidgetDay.rowLabel(date, today: today), isLate: false)
    }
}
