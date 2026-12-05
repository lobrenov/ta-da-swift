import AppKit
import Testing
@testable import TaDa

/// The app's menu bar, as the test host builds it from `AppCommands`.
@MainActor
struct MenuBarTests {
    @Test func theViewMenuShowsEachDomainWithItsKey() async throws {
        var titles: [String] = []
        for _ in 0..<100 {
            titles = NSApp.mainMenu?.items.first { $0.title == "View" }?.submenu?.items
                .filter { $0.keyEquivalentModifierMask == .command && "1234".contains($0.keyEquivalent) }
                .map { "\($0.title) ⌘\($0.keyEquivalent)" } ?? []
            if !titles.isEmpty { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(titles == ["Agenda ⌘1", "Loose Tasks ⌘2", "Trash ⌘3", "Logbook ⌘4"])
    }

    @Test func commandWClosesATabAndControlTabStepsThem() async throws {
        var items: [NSMenuItem] = []
        for _ in 0..<100 {
            items = (NSApp.mainMenu?.items ?? []).flatMap { $0.submenu?.items ?? [] }
            if items.contains(where: { $0.title == "Show Next Tab" }) { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let closing = items.filter { $0.keyEquivalent == "w" && $0.keyEquivalentModifierMask == .command }
        #expect(closing.count == 1 && ["Close", "Close Tab"].contains(closing.first?.title ?? ""), "one ⌘W, for the tab or the window")
        let closingAll = items.filter { $0.keyEquivalent == "w" && $0.keyEquivalentModifierMask == [.command, .shift] }
        #expect(closingAll.map(\.title) == ["Close All Tabs"], "one ⇧⌘W")
        let tab = String(Character(Unicode.Scalar(NSTabCharacter)!))
        #expect(items.first { $0.title == "Show Next Tab" }.map { $0.keyEquivalent == tab && $0.keyEquivalentModifierMask == .control } == true)
        #expect(items.first { $0.title == "Show Previous Tab" }.map { $0.keyEquivalentModifierMask == [.control, .shift] } == true)
        #expect(items.first { $0.title == "Close All" }.map { $0.keyEquivalent == "w" && $0.keyEquivalentModifierMask == [.command, .option] } == true)
        #expect(items.first { $0.title == "Back" }.map { $0.keyEquivalent == "[" && $0.keyEquivalentModifierMask == .command } == true)
        #expect(items.first { $0.title == "Forward" }.map { $0.keyEquivalent == "]" && $0.keyEquivalentModifierMask == .command } == true)
    }

    @Test func commandWFindsTheMainWindow() async throws {
        var windows: [NSWindow] = []
        for _ in 0..<100 {
            windows = NSApp.windows.filter(AppCommands.isMain)
            if !windows.isEmpty { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(windows.count == 1)
    }
}
