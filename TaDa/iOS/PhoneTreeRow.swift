// What the tab roots lay their rows out with: the fold column before each icon, the gap between groups, and the row of
// the Notes and Tags trees.
#if os(iOS)
import SwiftUI

/// The column before the icon of a row with children: its fold chevron, tapped anywhere from the screen's edge to the
/// icon. A row without children pads its icon by `width(depth:)` instead.
struct PhoneFoldColumn: View {
    var depth = 0
    /// The row's name, for the chevron's VoiceOver label.
    let name: String
    let isFolded: Bool
    let toggle: () -> Void
    @Environment(\.theme) private var theme

    /// From the screen's edge to a row's icon: 16pt, 28pt per level and the 22pt chevron; 16pt alone for a list that
    /// doesn't fold (nil).
    static func width(depth: Int?) -> CGFloat {
        depth.map { 16 + CGFloat($0) * 28 + 22 } ?? 16
    }

    var body: some View {
        Button { withMotion(.snappy, toggle) } label: {
            Image(systemName: "chevron.right")
                .scaledFont(size: 13, weight: .bold)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                .rotationEffect(.degrees(isFolded ? 0 : 90))
                .foregroundStyle(theme.color(\.accent))
                .frame(width: 22)
                .frame(width: Self.width(depth: depth), alignment: .trailing)
                .frame(maxHeight: .infinity)
                .scaledMinHeight(46)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isFolded ? "Expand \(name)" : "Collapse \(name)")
    }
}

/// The space between two groups of rows.
struct PhoneGroupGap: View {
    var body: some View {
        Color.clear.frame(height: 18)
    }
}

/// A folder's or a tag's row: its icon, name and count, opening `route`. In a tree it is indented by its `depth` (nil on a
/// folder's screen), with a fold chevron when it has children.
struct PhoneTreeRow: View {
    let symbol: String
    var tint: KeyPath<Theme, PlatformColor> = \.link
    let name: String
    /// What VoiceOver reads for the row.
    let spoken: String
    let route: PhoneRoute
    let count: Int
    var depth: Int? = nil
    var hasChildren = false
    var isFolded = false
    var toggleFold: () -> Void = {}
    @Environment(PhoneNavigation.self) private var nav
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            if hasChildren { PhoneFoldColumn(depth: depth ?? 0, name: name, isFolded: isFolded, toggle: toggleFold) }
            Button { nav.push(route) } label: {
                HStack(spacing: 12) {
                    Image(systemName: symbol)
                        .scaledFont(size: 22)
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .foregroundStyle(theme.color(tint))
                        .frame(width: 24)
                    Text(name)
                        .scaledFont(size: 17)
                        .foregroundStyle(theme.color(\.fg))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("\(count)").scaledFont(size: 15).foregroundStyle(theme.color(\.muted))
                }
                .padding(.leading, hasChildren ? 0 : PhoneFoldColumn.width(depth: depth))
                .padding(.trailing, 16)
                .scaledMinHeight(46)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(spoken)
        }
    }
}
#endif
