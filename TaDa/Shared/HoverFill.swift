// Fills a view's rounded rect while the pointer is over it: `code` on `bg`, `border` on `side`. Off while `isOn` is
// false (a selected row, a picked cell).
import SwiftUI

extension View {
    func hoverFill(_ fill: KeyPath<Theme, PlatformColor> = \.code, radius: CGFloat = 7, isOn: Bool = true) -> some View {
        modifier(HoverFill(fill: fill, radius: radius, isOn: isOn))
    }
}

private struct HoverFill: ViewModifier {
    let fill: KeyPath<Theme, PlatformColor>
    let radius: CGFloat
    let isOn: Bool
    @Environment(\.theme) private var theme
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: radius)
                    .fill(theme.color(fill))
                    .opacity(hovering && isOn ? 1 : 0)
                    .animation(.easeOut(duration: 0.1), value: hovering && isOn)
            }
            .onHover { hovering = $0 }
    }
}
