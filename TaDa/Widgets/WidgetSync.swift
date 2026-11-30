// Keeps the widgets' snapshot in step with the folder, the date and the theme: a second after any of them changes, the
// snapshot is written again if it changed, and the widgets reload.
import Foundation
import WidgetKit

/// Where the snapshot goes: the App Group's container, or a test's record.
protocol WidgetStore {
    func write(_ snapshot: WidgetSnapshot) throws
    func reloadTimelines()
}

final class WidgetSync {
    private let model: AppModel
    private let store: any WidgetStore
    private var written: WidgetSnapshot?
    private var pending: Task<Void, Never>?

    init(model: AppModel, store: any WidgetStore = GroupWidgetStore()) {
        self.model = model
        self.store = store
    }

    /// Syncs after every change the snapshot reads. The first comes as the saved folder opens, so a launch doesn't write
    /// "no folder" before it has looked.
    func start() {
        observe()
    }

    private func observe() {
        withObservationTracking { _ = model.widgetSnapshot } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observe()
                self.pending?.cancel()
                self.pending = Task {
                    try? await Task.sleep(for: .seconds(1))
                    guard !Task.isCancelled else { return }
                    self.sync()
                }
            }
        }
    }

    /// Writes the snapshot now if it changed, and drops a pending sync. Nothing is written while a folder loads.
    func sync() {
        pending?.cancel()
        guard model.state != .loading else { return }
        let snapshot = model.widgetSnapshot
        guard snapshot != written else { return }
        do {
            try store.write(snapshot)
            written = snapshot
            store.reloadTimelines()
        } catch {
            // The next change writes it again.
        }
    }
}

nonisolated struct GroupWidgetStore: WidgetStore {
    func write(_ snapshot: WidgetSnapshot) throws {
        guard let url = WidgetSnapshot.url else { return }
        try JSONEncoder().encode(snapshot).write(to: url, options: .atomic)
    }

    func reloadTimelines() {
        WidgetCenter.shared.reloadAllTimelines()
        ControlCenter.shared.reloadAllControls()
    }
}
