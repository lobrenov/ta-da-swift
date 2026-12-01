// The share extension's principal class on iOS and macOS: reads the shared item, hosts `ShareView` and completes or
// cancels the request.
import SwiftUI

#if os(iOS)
import UIKit

final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        Task { [weak self] in
            let item = await SharedItem.read(items)
            guard let self else { return }
            let host = UIHostingController(rootView: ShareView(item: item, colors: .load()) { [weak self] in self?.finish($0) })
            addChild(host)
            host.view.frame = view.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(host.view)
            host.didMove(toParent: self)
        }
    }

    private func finish(_ added: Bool) {
        if added {
            extensionContext?.completeRequest(returningItems: nil)
        } else {
            extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        }
    }
}
#else
import AppKit

final class ShareViewController: NSViewController {
    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 120))
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems.compactMap { $0 as? NSExtensionItem } ?? []
        Task { [weak self] in
            let item = await SharedItem.read(items)
            guard let self else { return }
            let host = NSHostingView(rootView: ShareView(item: item, colors: .load()) { [weak self] in self?.finish($0) }
                .frame(width: 360))
            host.setFrameSize(host.fittingSize)
            view = host
            preferredContentSize = host.fittingSize
        }
    }

    private func finish(_ added: Bool) {
        if added {
            extensionContext?.completeRequest(returningItems: nil)
        } else {
            extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
        }
    }
}
#endif
