// The widgets' timeline: the snapshot as it reads now and at the next midnight, and the colours the views share.
import SwiftUI
import WidgetKit

struct WidgetEntry: TimelineEntry {
    let date: Date
    /// Nil when the app hasn't written one or it doesn't decode.
    let snapshot: WidgetSnapshot?

    var hasFolder: Bool { snapshot?.hasFolder == true }
}

struct WidgetProvider: TimelineProvider {
    func placeholder(in context: Context) -> WidgetEntry { WidgetEntry(date: .now, snapshot: nil) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (WidgetEntry) -> Void) {
        completion(entries(at: .now)[0])
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<WidgetEntry>) -> Void) {
        completion(Timeline(entries: entries(at: .now), policy: .atEnd))
    }

    private func entries(at now: Date) -> [WidgetEntry] {
        let snapshot = WidgetSnapshot.read()
        let midnight = WidgetDay.calendar.startOfDay(for: WidgetDay.calendar.date(byAdding: .day, value: 1, to: now) ?? now)
        return [now, midnight].map { date in
            WidgetEntry(date: date, snapshot: snapshot?.rolled(to: WidgetDay.string(date)))
        }
    }
}

/// A scheme's colours as SwiftUI colours.
struct Palette {
    let accent, due, deadline, done, doing, muted, text, strong, background: Color

    init(_ colors: WidgetSnapshot.Colors) {
        accent = Color(hex: colors.accent)
        due = Color(hex: colors.due)
        deadline = Color(hex: colors.deadline)
        done = Color(hex: colors.done)
        doing = Color(hex: colors.doing)
        muted = Color(hex: colors.muted)
        text = Color(hex: colors.text)
        strong = Color(hex: colors.strong)
        background = Color(hex: colors.background)
    }

    init(_ snapshot: WidgetSnapshot?, _ scheme: ColorScheme) {
        self.init(snapshot.map { scheme == .dark ? $0.dark : $0.light } ?? Palette.fallback(scheme))
    }

    private static func fallback(_ scheme: ColorScheme) -> WidgetSnapshot.Colors {
        scheme == .dark ? .ayuMirage : .ayuLight
    }
}

extension WidgetSnapshot.Colors {
    /// Ayu's schemes, for a widget with no snapshot and for previews.
    static let ayuLight = Self(accent: "#3096dc", link: "#9e75c7", due: "#b88435", deadline: "#e56a6b", done: "#5ba038", doing: "#3ca07f",
                               muted: "#686868", text: "#5c6166", strong: "#333538", background: "#f8f9fa")
    static let ayuMirage = Self(accent: "#6dcbfa", link: "#dabafa", due: "#facc6e", deadline: "#ed8274", done: "#87d96c", doing: "#90e1c6",
                                muted: "#8e8e8d", text: "#cccac2", strong: "#e3e2dd", background: "#1f2430")
}

private extension Color {
    init(hex: String) {
        let value = Int(hex.drop { $0 == "#" }, radix: 16) ?? 0
        self.init(red: Double(value >> 16 & 0xff) / 255, green: Double(value >> 8 & 0xff) / 255, blue: Double(value & 0xff) / 255)
    }
}

extension EnvironmentValues {
    @Entry var palette = Palette(nil, .light)
}
