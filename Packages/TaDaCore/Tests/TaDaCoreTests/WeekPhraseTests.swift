import Testing
@testable import TaDaCore

private let tuesday = LocalDate("2026-10-13")!

@Test(arguments: [
    ("this week", "2026-W42"), ("This Week", "2026-W42"), ("  this   wk ", "2026-W42"),
    ("next week", "2026-W43"), ("next wk", "2026-W43"), ("last week", "2026-W41"), ("last wk", "2026-W41"),
    ("w50", "2026-W50"), ("W50", "2026-W50"), ("w 5", "2026-W05"), ("wk 50", "2026-W50"), ("week 50", "2026-W50"), ("week50", "2026-W50"),
    ("2026-W50", "2026-W50"), ("2027-w01", "2027-W01"), ("2027 w1", "2027-W01"), ("2026 week 53", "2026-W53"),
])
func weekPhrase(_ text: String, _ expected: String) {
    #expect(WeekPhrase.parse(text, today: tuesday)?.description == expected)
}

@Test func weekPhraseAroundTheYear() {
    #expect(WeekPhrase.parse("next week", today: LocalDate("2026-12-28")!)?.description == "2027-W01")
    #expect(WeekPhrase.parse("last week", today: LocalDate("2027-01-04")!)?.description == "2026-W53")
    #expect(WeekPhrase.parse("w2", today: LocalDate("2027-01-01")!)?.description == "2026-W02")
}

@Test(arguments: ["", "week", "w", "next", "this", "next w", "weekend", "w0", "w54", "2027-W53", "w123", "50", "2026-12", "fri"])
func weekPhraseNone(_ text: String) {
    #expect(WeekPhrase.parse(text, today: tuesday) == nil)
}
