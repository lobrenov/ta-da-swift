// Settings ▸ Integrations: where the links to the app's tada and ta-da skill point.
#if os(macOS)
import Foundation

enum CommandLineLink: Equatable {
    /// A link to this copy of the app.
    case linked
    /// Nothing at the path.
    case missing
    /// A link to another place, a broken link, or a file or folder.
    case elsewhere

    /// The state of the link at `path`, which this copy of the app links to `expected`. Paths compare with symlinks resolved.
    static func state(at path: String, expected: String) -> CommandLineLink {
        let manager = FileManager.default
        guard let destination = try? manager.destinationOfSymbolicLink(atPath: path) else {
            return (try? manager.attributesOfItem(atPath: path)) == nil ? .missing : .elsewhere
        }
        let directory = URL(filePath: path).deletingLastPathComponent()
        return resolved(URL(filePath: destination, relativeTo: directory)) == resolved(URL(filePath: expected))
            ? .linked : .elsewhere
    }

    /// The user's home folder, outside the sandbox's container.
    static var home: String {
        guard let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir else { return NSHomeDirectory() }
        return String(cString: directory)
    }

    private static func resolved(_ url: URL) -> String {
        let path = url.absoluteURL.resolvingSymlinksInPath().path
        return path.count > 1 && path.hasSuffix("/") ? String(path.dropLast()) : path
    }
}
#endif
