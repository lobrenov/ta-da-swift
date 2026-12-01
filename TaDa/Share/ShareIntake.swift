// Takes the share extension's inbox into the open folder: when a folder is ready, when the app becomes active and when
// the extension posts its notification. On iPhone it also keeps the open folder's bookmark in the App Group, so the
// extension can write to the folder itself.
import Foundation
import TaDaCore

final class ShareIntake {
    private let model: AppModel
    private let inbox: ShareInbox?
    private let bookmarks: (any SettingsStore)?
    private var isTaking = false
    private var takesAgain = false

    /// `bookmarks` is where the open folder's bookmark goes, or nil to keep none.
    init(model: AppModel, inbox: ShareInbox? = .group, bookmarks: (any SettingsStore)? = nil) {
        self.model = model
        self.inbox = inbox
        self.bookmarks = bookmarks
    }

    func start() {
        observe()
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            NotificationCenter.default.post(name: .shareArrived, object: nil)
        }, ShareInbox.notification as CFString, nil, .deliverImmediately)
        NotificationCenter.default.addObserver(forName: .shareArrived, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                Task { await self.intake() }
            }
        }
    }

    private func observe() {
        withObservationTracking { _ = (model.state, model.vault?.root) } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observe()
            }
        }
        keepBookmark()
        Task { await intake() }
    }

    /// Writes the open folder's bookmark, or removes it when no folder is ready.
    private func keepBookmark() {
        guard let bookmarks else { return }
        let bookmark = model.state == .ready ? model.savedBookmark : nil
        bookmarks.set(bookmark, forKey: ShareInbox.bookmarkKey)
    }

    /// Adds each entry as a task, oldest first, and deletes it once written. Waits while no folder is ready.
    func intake() async {
        guard !isTaking else { return takesAgain = true }
        isTaking = true
        defer { isTaking = false }
        repeat {
            takesAgain = false
            guard model.state == .ready else { return }
            for (file, entry) in inbox?.entries() ?? [] {
                guard model.state == .ready else { return }
                guard await model.create(entry) != nil else { continue }
                inbox?.delete(file)
            }
        } while takesAgain
    }
}

extension Notification.Name {
    /// The share extension's Darwin notification, reposted here.
    static let shareArrived = Notification.Name("ShareIntake.shareArrived")
}
