import ArgumentParser
import Foundation

struct ClaudeSkillCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(commandName: "claude-skill", abstract: "The ta-da skill for Claude Code.",
                                                    subcommands: [ClaudeSkillInstallCommand.self])
}

struct ClaudeSkillInstallCommand: TadaCommand {
    static let configuration = CommandConfiguration(
        commandName: "install",
        abstract: "Link ~/.claude/skills/ta-da to the ta-da skill in the Ta Da app that holds this tada.",
        discussion: "A link to anywhere else is replaced. Updates to the app reach the skill through the link.")
    @OptionGroup var global: GlobalOptions

    @Flag(help: "Print the link it would make, and make nothing.")
    var dryRun = false

    func output(in context: Context) async throws -> Output {
        let manager = FileManager.default
        guard let executable = context.environment.executable, let target = Self.skill(besides: executable) else {
            throw CLIError(.notFound, "This tada isn't inside the Ta Da app, so it has no skill to link",
                           hint: "Run the Claude Code skill command in Ta Da's Settings ▸ Integrations.")
        }
        let claude = context.environment.home + "/.claude"
        var isDirectory: ObjCBool = false
        guard manager.fileExists(atPath: claude, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw CLIError(.notFound, "No ~/.claude folder, so Claude Code isn't set up")
        }
        let link = claude + "/skills/ta-da"
        let current = try? manager.destinationOfSymbolicLink(atPath: link)
        if current == nil, (try? manager.attributesOfItem(atPath: link)) != nil {
            throw CLIError(.conflict, "\(link) exists and isn't a link", hint: "Move it away and run again.")
        }
        let changed = current.map { Self.resolved($0, from: link) } != target
        if changed && !dryRun {
            try manager.createDirectory(atPath: claude + "/skills", withIntermediateDirectories: true)
            let new = link + ".\(UUID().uuidString)"
            try manager.createSymbolicLink(atPath: new, withDestinationPath: target)
            guard rename(new, link) == 0 else {
                let message = String(cString: strerror(errno))
                try? manager.removeItem(atPath: new)
                throw CLIError(.runtime, "Couldn't link \(link): \(message)")
            }
        }
        let text = !changed ? "already linked: \(link) → \(target)" : "\(dryRun ? "would link" : "linked") \(link) → \(target)"
        return Output(data: ["link": link, "target": target, "changed": changed, "dryRun": dryRun], text: text)
    }

    /// The skill in the app whose `Contents/Helpers` holds `executable`.
    static func skill(besides executable: String) -> String? {
        let helpers = URL(filePath: executable).deletingLastPathComponent()
        guard helpers.lastPathComponent == "Helpers" else { return nil }
        let skill = helpers.deletingLastPathComponent().appending(path: "Resources/skills/ta-da").standardizedFileURL
        return FileManager.default.fileExists(atPath: skill.appending(path: "SKILL.md").path) ? skill.path : nil
    }

    /// A link's destination as an absolute path.
    private static func resolved(_ destination: String, from link: String) -> String {
        URL(filePath: destination, relativeTo: URL(filePath: link).deletingLastPathComponent()).standardizedFileURL.path
    }
}
