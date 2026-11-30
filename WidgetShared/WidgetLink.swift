// The `taDa://` URLs the widgets open: a task, the Agenda on today, or a new task.
import Foundation

nonisolated enum WidgetLink: Equatable {
    case file(String)
    case agenda
    case newTask

    var url: URL {
        var components = URLComponents()
        components.scheme = "taDa"
        switch self {
        case .file(let path):
            components.host = "file"
            components.path = "/" + path
        case .agenda: components.host = "agenda"
        case .newTask: components.host = "new-task"
        }
        return components.url!
    }

    init?(url: URL) {
        guard url.scheme?.lowercased() == "tada" else { return nil }
        switch url.host() {
        case "file":
            let path = String(url.path(percentEncoded: false).dropFirst())
            guard !path.isEmpty else { return nil }
            self = .file(path)
        case "agenda": self = .agenda
        case "new-task": self = .newTask
        default: return nil
        }
    }
}
