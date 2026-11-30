// The controls' intents: each opens Ta Da, on a new task or the Agenda on today. TaDaWidgets builds only their
// declarations.
import AppIntents

struct AddTaskControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Task"
    static let description = IntentDescription("Opens Quick Entry")
    static let supportedModes: IntentModes = .foreground
    static let isDiscoverable = false

    #if TADA_WIDGETS
    func perform() async throws -> some IntentResult {
        .result()
    }
    #else
    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult {
        model.reveal(link: .newTask)
        return .result()
    }
    #endif
}

struct AgendaControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Agenda"
    static let description = IntentDescription("Opens Ta Da on today")
    static let supportedModes: IntentModes = .foreground
    static let isDiscoverable = false

    #if TADA_WIDGETS
    func perform() async throws -> some IntentResult {
        .result()
    }
    #else
    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult {
        model.reveal(link: .agenda)
        return .result()
    }
    #endif
}
