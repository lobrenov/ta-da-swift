// What the widgets show: the app writes it to the App Group's container as JSON, and the widgets read it.
// Built by the app and TaDaWidgets, which doesn't link TaDaCore, so dates are `YYYY-MM-DD` strings.
import Foundation

nonisolated struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// A task in Today or on a coming day. `date` is the date that lists it there: in Today, its earlier of due date and
    /// deadline; on a day, that day.
    struct Row: Codable, Equatable, Sendable {
        var title: String
        var path: String
        var date: String
        var isOverdue: Bool
        var isDoing: Bool
        var due: String?
        var deadline: String?
    }

    /// A coming day's open tasks.
    struct Day: Codable, Equatable, Sendable {
        var date: String
        var rows: [Row]
    }

    /// A scheme's colours, as `#rrggbb`.
    struct Colors: Codable, Equatable, Sendable {
        var accent, link, due, deadline, done, doing, muted, text, strong, background: String
    }

    static let appGroup = "group.com.lobrenov.TaDa"

    /// `widget.json` in the App Group's container.
    static var url: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)?.appending(path: "widget.json")
    }

    /// The snapshot the app last wrote; nil when there's none or it doesn't decode.
    static func read() -> WidgetSnapshot? {
        url.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(WidgetSnapshot.self, from: $0) }
    }

    /// Whether a folder is open.
    var hasFolder: Bool
    /// The day the snapshot was made for.
    var today: String
    /// Open tasks due or at their deadline today or earlier, in the Agenda's order.
    var todayRows: [Row]
    var doneTodayCount: Int
    /// The days after today, through the seventh, that have open tasks.
    var days: [Day]
    /// The first task after today, listed on its day, for the empty state.
    var next: Row?
    var light: Colors
    var dark: Colors

    var openCount: Int { todayRows.count }
    var overdueCount: Int { todayRows.count(where: \.isOverdue) }

    /// The snapshot as it reads on `day`, a later day than `today`: that day's tasks and those of the days before it join
    /// Today (each day's by title, as the Agenda sorts a date), with the next task when its day has come, and the open
    /// ones from before it count as overdue. Nothing is done on the new day yet.
    func rolled(to day: String) -> WidgetSnapshot {
        guard day > today else { return self }
        var rolled = self
        var known = Set(todayRows.map(\.path))
        let joining = (days.filter { $0.date <= day }.flatMap(\.rows) + [next].compactMap { $0 }.filter { $0.date <= day })
            .filter { known.insert($0.path).inserted }
            .sorted { $0.date != $1.date ? $0.date < $1.date : $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        rolled.todayRows = (todayRows + joining).map { row in var row = row; row.isOverdue = row.date < day; return row }
        rolled.today = day
        rolled.doneTodayCount = 0
        rolled.days = days.filter { $0.date > day }
        if let next, next.date <= day { rolled.next = rolled.days.first?.rows.first }
        return rolled
    }
}
