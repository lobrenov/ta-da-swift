// First run, or the saved folder is gone: the Ta Da folder, or a folder the user picks.
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

struct FolderPickerView: View {
    let model: AppModel
    @Environment(\.theme) private var theme
    @State private var isPicking = false
    @State private var hasICloud = FileManager.default.ubiquityIdentityToken != nil

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(theme.color(\.accent))
                .accessibilityHidden(true)
            Text("Ta Da")
                .font(.system(size: 26, weight: .bold))
                .foregroundStyle(theme.color(\.strong))
            Text("Keep your tasks on their own in the Ta Da folder in iCloud Drive, or choose a folder, such as an Obsidian vault, to keep them beside your notes. Ta Da reads the markdown files whose frontmatter says `type: task` or `type: project`, and leaves every other file alone.")
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.color(\.fg))
                .frame(maxWidth: 420)
            if case let .failed(message) = model.state {
                Text(message)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(theme.color(\.deadline))
                    .frame(maxWidth: 420)
            }
            VStack(spacing: 10) {
                Button { Task { await model.useTaDaFolder() } } label: { Text("Use the Ta Da Folder").frame(width: 200) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!hasICloud)
                if !hasICloud {
                    Text("Sign in to iCloud to use the Ta Da folder.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.color(\.muted))
                }
                Button { isPicking = true } label: { Text("Choose Folder…").frame(width: 200) }
                    .buttonStyle(.bordered)
            }
            .tint(theme.color(\.accent))
            .controlSize(.large)
        }
        .font(.system(size: 13))
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.color(\.bg))
        .folderImporter(isPresented: $isPicking, model: model)
        .watchesICloud($hasICloud)
    }
}

extension View {
    /// Keeps `hasICloud` to whether an iCloud account is signed in, for Use the Ta Da Folder.
    func watchesICloud(_ hasICloud: Binding<Bool>) -> some View {
        task {
            for await _ in NotificationCenter.default.notifications(named: .NSUbiquityIdentityDidChange) {
                hasICloud.wrappedValue = FileManager.default.ubiquityIdentityToken != nil
            }
        }
    }

    /// The system folder picker, with New Folder (on iPhone, in its ••• menu); the chosen folder replaces the current one.
    func folderImporter(isPresented: Binding<Bool>, model: AppModel) -> some View {
        #if os(macOS)
        onChange(of: isPresented.wrappedValue) { _, isOpen in
            guard isOpen else { return }
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            let done = { (response: NSApplication.ModalResponse) in
                isPresented.wrappedValue = false
                if response == .OK, let folder = panel.url {
                    Task { await model.choose(folder) }
                }
            }
            // A sheet on the window, so the panel can't fall behind it.
            if let window = NSApp.keyWindow { panel.beginSheetModal(for: window, completionHandler: done) } else { panel.begin(completionHandler: done) }
        }
        #else
        fileImporter(isPresented: isPresented, allowedContentTypes: [.folder]) { result in
            if case let .success(folder) = result {
                Task { await model.choose(folder) }
            }
        }
        #endif
    }
}
