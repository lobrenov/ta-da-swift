// A widget row's checkbox. It runs in the app's process (on iOS as a LiveActivityIntent), which completes the task as
// the app does and syncs the widgets; TaDaWidgets builds only its declaration.
import AppIntents
#if !TADA_WIDGETS
import TaDaCore
#endif

struct CompleteWidgetTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Complete Task"
    static let isDiscoverable = false

    @Parameter(title: "Path")
    var path: String

    init() {}

    init(path: String) {
        self.path = path
    }

    #if TADA_WIDGETS
    func perform() async throws -> some IntentResult {
        .result()
    }
    #else
    @Dependency private var model: AppModel
    @Dependency private var widgets: WidgetSync

    @MainActor
    func perform() async throws -> some IntentResult {
        try await Self.complete(path, in: model, sync: widgets)
        return .result()
    }

    /// Sets the task Done, unless it's already closed, then syncs the widgets at once rather than a second later.
    @MainActor
    static func complete(_ path: String, in model: AppModel, sync: WidgetSync) async throws {
        let item = try await model.intentItem(path, title: Item.title(ofPath: path))
        if !item.properties.status.isClosed { await model.setStatus(.done, in: item.path) }
        sync.sync()
    }
    #endif
}

#if os(iOS)
extension CompleteWidgetTaskIntent: LiveActivityIntent {}
#endif
