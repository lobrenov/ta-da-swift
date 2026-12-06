import Foundation

/// Reads a typed week such as "this week", "next week", "last week", "w50", "week 50" or "2026-W50" as an ISO week. A
/// week number without a year is in today's ISO year.
public enum WeekPhrase {
    public static func parse(_ text: String, today: LocalDate) -> ISOWeek? {
        let phrase = text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let match = phrase.wholeMatch(of: /(this|next|last) (?:week|wk)/) {
            return today.isoWeek.adding(weeks: match.1 == "this" ? 0 : match.1 == "next" ? 1 : -1)
        }
        guard let match = phrase.wholeMatch(of: /(?:([0-9]{4}) ?-? ?)?(?:week|wk|w) ?([0-9]{1,2})/), let week = Int(match.2) else { return nil }
        return ISOWeek(year: match.1.flatMap { Int($0) } ?? today.isoWeek.year, week: week)
    }
}
