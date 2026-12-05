import AppKit
import Testing
@testable import TaDa

@MainActor
struct WindowButtonsTests {
    /// The distance from the window's top to each window button's middle.
    private func middles(_ window: NSWindow) -> [CGFloat] {
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { type in
            window.standardWindowButton(type).map { button in
                let frame = button.convert(button.bounds, to: nil)
                return window.frame.height - frame.midY
            }
        }
    }

    @Test func theWindowButtonsSitInTheMiddleOfTheBandsAfterAResize() async {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        let buttons = WindowButtons()
        buttons.centre(in: window)
        #expect(middles(window) == [20, 20, 20])
        window.setFrame(NSRect(x: 0, y: 0, width: 1200, height: 800), display: true)
        window.contentView?.layoutSubtreeIfNeeded()
        window.standardWindowButton(.closeButton)?.superview?.layoutSubtreeIfNeeded()
        await Task.yield()
        #expect(middles(window) == [20, 20, 20])
        window.close()
    }
}
