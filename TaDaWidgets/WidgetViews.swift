// The Home Screen and Lock Screen views, and the widgets that show them.
import AppIntents
import SwiftUI
import WidgetKit

// MARK: Widgets

/// Small: the Today count. Medium: Today's first rows. On iPhone also the Lock Screen's inline, circular and rectangular.
struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TaDaToday", provider: WidgetProvider()) { entry in
            TodayView(entry: entry)
        }
        .configurationDisplayName("Today")
        .description("Today's open tasks.")
        #if os(iOS)
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryInline, .accessoryCircular, .accessoryRectangular])
        #else
        .supportedFamilies([.systemSmall, .systemMedium])
        #endif
    }
}

struct AddTaskWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TaDaAddTask", provider: WidgetProvider()) { entry in
            AddTaskView(entry: entry)
        }
        .configurationDisplayName("Add Task")
        .description("Adds a task.")
        .supportedFamilies([.systemSmall])
    }
}

struct AgendaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TaDaAgenda", provider: WidgetProvider()) { entry in
            AgendaView(entry: entry)
        }
        .configurationDisplayName("Agenda")
        .description("Today, then the days after it.")
        .supportedFamilies([.systemLarge])
    }
}

// MARK: Frame

/// Puts the snapshot's colours for the colour scheme in the environment and draws the widget's background.
private struct WidgetFrame: ViewModifier {
    let entry: WidgetEntry
    var clear = false
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let palette = Palette(entry.snapshot, scheme)
        content
            .environment(\.palette, palette)
            .containerBackground(clear ? .clear : palette.background, for: .widget)
    }
}

private struct NoFolderView: View {
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Spacer(minLength: 0)
            Text("Open Ta Da").font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.text)
            Text("Choose a folder to see your tasks here.").font(.system(size: 13)).foregroundStyle(palette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WidgetHeader: View {
    let systemImage: String
    let title: String
    let tint: KeyPath<Palette, Color>
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 14))
                .foregroundStyle(palette[keyPath: tint])
                .widgetAccentable()
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.strong)
        }
    }
}

// MARK: Today

private struct TodayView: View {
    let entry: WidgetEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            switch family {
            case .systemMedium: MediumToday(entry: entry)
            #if os(iOS)
            case .accessoryInline: InlineToday(entry: entry)
            case .accessoryCircular: CircularToday(entry: entry)
            case .accessoryRectangular: RectangularToday(entry: entry)
            #endif
            default: SmallToday(entry: entry)
            }
        }
        .widgetURL(WidgetLink.agenda.url)
        .modifier(WidgetFrame(entry: entry, clear: family.isAccessory))
    }
}

private extension WidgetFamily {
    var isAccessory: Bool {
        #if os(iOS)
        [.accessoryInline, .accessoryCircular, .accessoryRectangular].contains(self)
        #else
        false
        #endif
    }
}

private struct SmallToday: View {
    let entry: WidgetEntry
    @Environment(\.palette) private var palette

    var body: some View {
        if let snapshot = entry.snapshot, snapshot.hasFolder {
            VStack(alignment: .leading, spacing: 0) {
                WidgetHeader(systemImage: "star.fill", title: "Today", tint: \.due)
                Spacer(minLength: 0)
                if snapshot.todayRows.isEmpty {
                    Image(systemName: "checkmark")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(palette.background)
                        .frame(width: 40, height: 40)
                        .background(palette.done, in: .circle)
                        .widgetAccentable()
                    Text("All clear").font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.text).padding(.top, 8)
                    if let tomorrow = snapshot.tomorrowCount {
                        Text("\(tomorrow) tomorrow").font(.system(size: 13)).foregroundStyle(palette.muted)
                    }
                } else {
                    Text("\(snapshot.openCount)")
                        .font(.system(size: 48, weight: .bold))
                        .foregroundStyle(palette.strong)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                    Text("open tasks").font(.system(size: 13)).foregroundStyle(palette.muted)
                    if snapshot.overdueCount > 0 {
                        Text("\(snapshot.overdueCount) overdue")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(palette.deadline)
                            .padding(.top, 2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            NoFolderView()
        }
    }
}

private struct MediumToday: View {
    let entry: WidgetEntry
    @Environment(\.palette) private var palette

    var body: some View {
        if let snapshot = entry.snapshot, snapshot.hasFolder {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    WidgetHeader(systemImage: "star.fill", title: "Today", tint: \.due)
                    Spacer()
                    if !snapshot.todayRows.isEmpty {
                        Text("\(snapshot.openCount)").font(.system(size: 13)).foregroundStyle(palette.muted)
                    }
                    Link(destination: WidgetLink.newTask.url) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(palette.accent)
                            .frame(width: 24, height: 24)
                            .background(palette.accent.opacity(0.18), in: .circle)
                            .widgetAccentable()
                    }
                }
                .padding(.bottom, 6)
                if snapshot.todayRows.isEmpty {
                    Spacer(minLength: 0)
                    Text("Nothing due today").font(.system(size: 17, weight: .semibold)).foregroundStyle(palette.text)
                    if let next = snapshot.next {
                        Text("Next: \(next.title) · \(WidgetDay.rowLabel(next.date, today: snapshot.today))")
                            .font(.system(size: 14))
                            .foregroundStyle(palette.text)
                            .lineLimit(1)
                            .padding(.top, 4)
                    }
                } else {
                    VStack(spacing: 1) {
                        ForEach(snapshot.todayRows.prefix(4), id: \.path) { RowView(row: $0, today: snapshot.today) }
                    }
                    Spacer(minLength: 0)
                }
            }
        } else {
            NoFolderView()
        }
    }
}

private extension WidgetSnapshot {
    /// How many tasks the next day has, when that day is tomorrow.
    var tomorrowCount: Int? {
        days.first.flatMap { $0.date == WidgetDay.adding(1, to: today) ? $0.rows.count : nil }
    }
}

// MARK: Row

private struct RowView: View {
    let row: WidgetSnapshot.Row
    let today: String
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 9) {
            Toggle(isOn: false, intent: CompleteWidgetTaskIntent(path: row.path)) {}
                .toggleStyle(Checkbox(isDoing: row.isDoing, palette: palette))
            Link(destination: WidgetLink.file(row.path).url) {
                HStack(spacing: 9) {
                    Text(row.title)
                        .font(.system(size: 14))
                        .foregroundStyle(palette.text)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let chip = row.chip(today: today) { chipView(chip) }
                }
            }
        }
        .frame(minHeight: 26)
    }

    private func chipView(_ chip: WidgetSnapshot.Chip) -> some View {
        let tint = chip.isLate ? palette.deadline : palette.accent
        return Text(chip.text)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(tint)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(tint.opacity(scheme == .dark ? 0.18 : chip.isLate ? 0.13 : 0.12), in: .rect(cornerRadius: 6))
            .widgetAccentable()
    }
}

/// A row's box: ticked in `done` as soon as it's tapped, while the app completes the task.
private struct Checkbox: ToggleStyle {
    let isDoing: Bool
    let palette: Palette

    func makeBody(configuration: Configuration) -> some View {
        RoundedRectangle(cornerRadius: 5)
            .strokeBorder(configuration.isOn ? palette.done : isDoing ? palette.doing : palette.muted, lineWidth: 1.6)
            .background(configuration.isOn ? palette.done : .clear, in: .rect(cornerRadius: 5))
            .frame(width: 18, height: 18)
            .overlay {
                if configuration.isOn {
                    Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(palette.background)
                } else if isDoing {
                    RoundedRectangle(cornerRadius: 1.5).fill(palette.doing).frame(width: 7, height: 7)
                }
            }
            .widgetAccentable(isDoing || configuration.isOn)
            .contentShape(.rect)
    }
}

// MARK: Add Task

private struct AddTaskView: View {
    let entry: WidgetEntry
    @Environment(\.palette) private var palette

    var body: some View {
        Group {
            VStack(alignment: .leading, spacing: 0) {
                Spacer(minLength: 0)
                Image(systemName: "plus")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(palette.background)
                    .frame(width: 56, height: 56)
                    .background(palette.accent, in: .circle)
                    .widgetAccentable()
                Spacer(minLength: 0)
                Text("Add Task").font(.system(size: 16, weight: .semibold)).foregroundStyle(palette.strong)
                Text(addTaskDescription).font(.system(size: 13)).foregroundStyle(palette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .widgetURL(WidgetLink.newTask.url)
        .modifier(WidgetFrame(entry: entry))
    }
}

// MARK: Agenda

private struct AgendaView: View {
    let entry: WidgetEntry
    @Environment(\.palette) private var palette

    private enum Line: Identifiable {
        case heading(String)
        case empty
        /// A row on a day: a task can be listed on its due day and its deadline's.
        case row(WidgetSnapshot.Row, day: String)

        var id: String {
            switch self {
            case .heading(let title): "h" + title
            case .empty: "empty"
            case .row(let row, let day): day + row.path
            }
        }
    }

    var body: some View {
        Group {
            if let snapshot = entry.snapshot, snapshot.hasFolder {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 6) {
                        WidgetHeader(systemImage: "calendar", title: "Agenda", tint: \.accent)
                        Spacer()
                        Text(WidgetDay.weekdayDayMonth(snapshot.today)).font(.system(size: 13)).foregroundStyle(palette.muted)
                    }
                    .padding(.bottom, 4)
                    ForEach(lines(snapshot)) { line in
                        switch line {
                        case .heading(let title):
                            Text(title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(palette.muted)
                                .padding(.top, 7)
                        case .empty:
                            Text("Nothing due today").font(.system(size: 14)).foregroundStyle(palette.text).frame(minHeight: 26)
                        case .row(let row, _):
                            RowView(row: row, today: snapshot.today)
                        }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                NoFolderView()
            }
        }
        .widgetURL(WidgetLink.agenda.url)
        .modifier(WidgetFrame(entry: entry))
    }

    /// Today, then the days after it, as many lines as the widget holds.
    private func lines(_ snapshot: WidgetSnapshot) -> [Line] {
        var lines: [Line] = [.heading("TODAY")]
        lines += snapshot.todayRows.isEmpty ? [.empty] : snapshot.todayRows.map { .row($0, day: snapshot.today) }
        for day in snapshot.days {
            let tomorrow = day.date == WidgetDay.adding(1, to: snapshot.today)
            lines.append(.heading(tomorrow ? "Tomorrow" : WidgetDay.weekdayDayMonth(day.date)))
            lines += day.rows.map { .row($0, day: day.date) }
        }
        var shown = Array(lines.prefix(10))
        while case .heading = shown.last { shown.removeLast() }
        return shown
    }
}

// MARK: Lock Screen

#if os(iOS)
private struct InlineToday: View {
    let entry: WidgetEntry

    var body: some View {
        if let snapshot = entry.snapshot, snapshot.hasFolder {
            if snapshot.todayRows.isEmpty {
                Label("All clear", systemImage: "star.fill")
            } else if snapshot.overdueCount > 0 {
                Label("\(snapshot.openCount) today · \(snapshot.overdueCount) overdue", systemImage: "star.fill")
            } else {
                Label("\(snapshot.openCount) today", systemImage: "star.fill")
            }
        } else {
            Label("Open Ta Da", systemImage: "star.fill")
        }
    }
}

private struct CircularToday: View {
    let entry: WidgetEntry

    var body: some View {
        if let snapshot = entry.snapshot, snapshot.hasFolder {
            let total = snapshot.doneTodayCount + snapshot.openCount
            Gauge(value: total == 0 ? 1 : Double(snapshot.doneTodayCount) / Double(total)) {
                Text("Today")
            } currentValueLabel: {
                Text("\(snapshot.openCount)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
        } else {
            Image(systemName: "star.fill").font(.title2)
        }
    }
}

private struct RectangularToday: View {
    let entry: WidgetEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Label("Ta Da · Today", systemImage: "star.fill").font(.system(size: 13, weight: .bold))
            if let snapshot = entry.snapshot, snapshot.hasFolder {
                if let row = snapshot.todayRows.first {
                    Text(row.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if let chip = row.chip(today: snapshot.today) {
                        Text(chip.text).font(.system(size: 13)).foregroundStyle(.secondary)
                    }
                } else {
                    Text("Nothing due today").font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    if let next = snapshot.next {
                        Text("Next: \(next.title)").font(.system(size: 13)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            } else {
                Text("Open Ta Da").font(.system(size: 15, weight: .semibold))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
