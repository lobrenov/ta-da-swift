// App entry. On the Mac: one main window plus Settings, sharing one AppModel, which the app delegate owns.
// On iOS: one window group; the model refreshes (and takes the date) when the scene becomes active and saves when it leaves,
// and background app refresh sets the badge.
import AppIntents
import Combine
import SwiftUI
import TaDaCore
#if os(macOS)
import AppKit

@main
struct TaDaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Ta Da", id: "main") {
            ContentView(model: appDelegate.model)
        }
        .defaultSize(width: 1280, height: 800)
        .windowStyle(.hiddenTitleBar)
        .commands { AppCommands(model: appDelegate.model, updater: appDelegate.updater) }

        Settings {
            SettingsView(model: appDelegate.model)
        }
    }
}

/// Refreshes when the app becomes active, saves when it resigns and before it quits, moves `today` on when the day
/// changes, and keeps Quick Entry's hotkey registered.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel.forLaunch()
    let updater = Updater()
    private let hotkeys = HotkeyService()
    private lazy var quickEntry = QuickEntryPanel(model: model)
    private lazy var spotlight = SpotlightSync(model: model)
    private lazy var widgets = WidgetSync(model: model)
    private lazy var shares = ShareIntake(model: model)

    override init() {
        super.init()
        let model = model, widgets = widgets
        AppDependencyManager.shared.add { model }
        AppDependencyManager.shared.add { widgets }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main) { [model] _ in
            MainActor.assumeIsolated { model.today = LocalDate(Date()) }
        }
        hotkeys.onPress = { [weak self] in self?.hotkeyPressed() }
        spotlight.start()
        widgets.start()
        shares.start()
        registerHotkey()
        observeNewTask()
    }

    /// Opens Quick Entry when a widget or control asks for a new task, as the hotkey does.
    private func observeNewTask() {
        withObservationTracking { _ = model.openRequest } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.observeNewTask()
                guard self.model.openRequest == .newTask else { return }
                self.model.openRequest = nil
                guard await self.model.ready() else { return NSApp.activate() }
                self.quickEntry.open()
            }
        }
    }

    /// Opens or closes Quick Entry; with no folder open, brings Ta Da forward to choose one.
    private func hotkeyPressed() {
        guard model.state == .ready else { return NSApp.activate() }
        quickEntry.toggle()
    }

    /// Registers the hotkey in the settings, and again whenever it changes or recording starts or stops.
    private func registerHotkey() {
        withObservationTracking { _ = (model.quickEntryHotkey, model.isRecordingHotkey) } onChange: { [weak self] in
            Task { @MainActor in self?.registerHotkey() }
        }
        refreshHotkey()
    }

    /// Registers the hotkey, or none while a new one is recorded, and notes whether its keys are taken.
    private func refreshHotkey() {
        guard !model.isRecordingHotkey else {
            hotkeys.register(nil)
            return
        }
        model.quickEntryHotkeyTaken = !hotkeys.register(model.quickEntryHotkey)
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // Catches anything the folder watcher missed (or everything, if it couldn't start).
        Task { await model.refresh() }
        Task { await shares.intake() }
        // Calendar or Reminders access may have changed in System Settings.
        model.integrations.refresh()
        // So could badges.
        Task { await model.notifications.refresh() }
        // The keys may have been freed in System Settings.
        refreshHotkey()
    }

    func applicationDidResignActive(_ notification: Notification) {
        guard let document = model.document else { return }
        Task { await model.save(document) }
    }

    /// Quitting, including by closing the window, waits until the open file is saved.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard model.document?.isDirty == true else { return .terminateNow }
        Task {
            await model.saveBeforeQuitting()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
#else
import BackgroundTasks

@main
struct TaDaApp: App {
    @State private var model: AppModel
    private let spotlight: SpotlightSync
    private let widgets: WidgetSync
    private let shares: ShareIntake
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let model = AppModel.forLaunch()
        self.model = model
        AppDependencyManager.shared.add { model }
        spotlight = SpotlightSync(model: model)
        spotlight.start()
        let widgets = WidgetSync(model: model)
        self.widgets = widgets
        AppDependencyManager.shared.add { widgets }
        widgets.start()
        shares = ShareIntake(model: model, bookmarks: UserDefaults(suiteName: WidgetSnapshot.appGroup))
        shares.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView(model: model)
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
                    model.today = LocalDate(Date())
                }
        }
        .backgroundTask(.appRefresh(Self.badgeRefresh)) {
            await model.refreshBadgeInBackground()
            await scheduleBadgeRefresh()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                // A suspended app can miss the day change.
                model.today = LocalDate(Date())
                model.integrations.refresh()
                Task { await model.notifications.refresh() }
                Task { await model.becomeActive() }
                Task { await shares.intake() }
            case .inactive:
                if let document = model.document { Task { await model.save(document) } }
            case .background:
                widgets.sync()
                saveInBackground()
                scheduleBadgeRefresh()
            @unknown default:
                break
            }
        }
    }

    /// The background app refresh that sets the badge from the folder (`BGTaskSchedulerPermittedIdentifiers`).
    private static let badgeRefresh = (Bundle.main.bundleIdentifier ?? "") + ".badge"

    /// Asks for the next badge refresh, an hour on at the earliest, while the Badges switch is on. iOS picks the time.
    private func scheduleBadgeRefresh() {
        guard model.notifications.showsBadge else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.badgeRefresh)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 3600)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// Saves the open file (keeping unsaved edits in a copy if it changed outside Ta Da) and stops presenting files,
    /// under a background task so the app isn't suspended before it finishes.
    private func saveInBackground() {
        let application = UIApplication.shared
        let task = BackgroundTask()
        task.id = application.beginBackgroundTask(withName: "Save edits") { [task] in task.end() }
        Task { [model] in
            await model.enterBackground()
            task.end()
        }
    }
}

/// A background task that ends once, whether its work finishes or the system's time runs out.
private final class BackgroundTask {
    var id = UIBackgroundTaskIdentifier.invalid

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
#endif
