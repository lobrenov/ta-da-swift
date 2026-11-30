// What a widget's link or a control opens: a task, the Agenda on today, or a new task.
import SwiftUI

extension AppModel {
    func reveal(link: WidgetLink) {
        switch link {
        case let .file(path): reveal(.file(path))
        case .agenda:
            showAgendaToday()
            reveal(.domain(.agenda))
        case .newTask: reveal(.newTask)
        }
    }
}

extension View {
    /// Opens the `taDa://` links the widgets give, once the folder is open (a link can launch the app).
    func opensWidgetLinks(_ model: AppModel) -> some View {
        onOpenURL { url in
            guard let link = WidgetLink(url: url) else { return }
            Task {
                guard await model.ready() else { return }
                model.reveal(link: link)
            }
        }
    }
}
