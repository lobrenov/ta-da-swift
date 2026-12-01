// The share sheet's SwiftUI view, shared by the iOS and macOS controllers, with the item it reads.
import SwiftUI
import TaDaCore
import UniformTypeIdentifiers

/// What the sharing app gave: the title to start from and the link, if any.
struct SharedItem: Sendable {
    var title = ""
    var url: String?

    /// Reads the first URL or text in `items`, titled by `ShareInbox.title`.
    @MainActor
    static func read(_ items: [NSExtensionItem]) async -> SharedItem {
        for item in items {
            for provider in item.attachments ?? [] where provider.canLoadObject(ofClass: URL.self) {
                guard let url = await load(provider, as: URL.self), !url.isFileURL else { continue }
                return SharedItem(title: ShareInbox.title(page: item.attributedContentText?.string, url: url), url: url.absoluteString)
            }
        }
        for item in items {
            for provider in item.attachments ?? [] where provider.canLoadObject(ofClass: String.self) {
                if let text = await load(provider, as: String.self) { return SharedItem(title: ShareInbox.title(text: text)) }
            }
        }
        return SharedItem()
    }

    @MainActor
    private static func load<T: _ObjectiveCBridgeable & Sendable>(_ provider: NSItemProvider, as type: T.Type) async -> T?
    where T._ObjectiveCType: NSItemProviderReading {
        await withCheckedContinuation { continuation in
            _ = provider.loadObject(ofClass: type) { object, _ in continuation.resume(returning: object) }
        }
    }

    /// Writes the share to the folder on iOS, else to the inbox, then posts the notification.
    nonisolated func save(title: String) {
        let entry = ShareInbox.Entry(title: title, url: url, sharedAt: Date())
        #if os(iOS)
        let bookmark = UserDefaults(suiteName: WidgetSnapshot.appGroup)?.data(forKey: ShareInbox.bookmarkKey)
        #else
        let bookmark: Data? = nil
        #endif
        _ = ShareInbox.save(entry, bookmark: bookmark, inbox: .group, today: LocalDate(Date()))
        ShareInbox.post()
    }
}

/// The theme's accent and link colours for each colour scheme, from the widgets' snapshot.
struct ShareColors {
    var light, dark: WidgetSnapshot.Colors?

    static func load() -> ShareColors {
        let snapshot = WidgetSnapshot.read()
        return ShareColors(light: snapshot?.light, dark: snapshot?.dark)
    }

    func accent(_ scheme: ColorScheme) -> Color { color((scheme == .dark ? dark : light)?.accent) ?? .accentColor }
    func link(_ scheme: ColorScheme) -> Color { color((scheme == .dark ? dark : light)?.link) ?? .accentColor }

    private func color(_ hex: String?) -> Color? {
        guard let hex = hex?.drop(while: { $0 == "#" }), hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        return Color(red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}

struct ShareView: View {
    let item: SharedItem
    let colors: ShareColors
    let finish: @MainActor (Bool) -> Void

    @State private var title = ""
    @State private var selection: TextSelection?
    @State private var isAdding = false
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme

    private var trimmed: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add to Ta Da").font(.headline)
            TextField("Title", text: $title, selection: $selection)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(add)
            if let url = item.url {
                Text(url).foregroundStyle(colors.link(scheme)).lineLimit(1).truncationMode(.middle)
            }
            HStack {
                Button("Cancel") { finish(false) }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(trimmed.isEmpty || isAdding)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .tint(colors.accent(scheme))
        .task {
            title = item.title
            focused = true
            selection = TextSelection(range: title.startIndex..<title.endIndex)
        }
    }

    private func add() {
        guard !trimmed.isEmpty, !isAdding else { return }
        isAdding = true
        let item = item, title = trimmed
        Task {
            await Task.detached { item.save(title: title) }.value
            finish(true)
        }
    }
}
