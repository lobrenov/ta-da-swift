import Foundation
import Testing
@testable import TaDaCLI

/// A temporary folder holding `home/` and an app, `Ta Da.app`, with tada and the skill.
private func makeFolder() throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: "tada-skill-\(UUID().uuidString)").resolvingSymlinksInPath()
    for app in ["Ta Da.app", "Other/Ta Da.app"] {
        try FileManager.default.createDirectory(at: folder.appending(path: "\(app)/Contents/Helpers"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appending(path: "\(app)/Contents/Resources/skills/ta-da"), withIntermediateDirectories: true)
        try Data().write(to: folder.appending(path: "\(app)/Contents/Resources/skills/ta-da/SKILL.md"))
    }
    try FileManager.default.createDirectory(at: folder.appending(path: "home/.claude"), withIntermediateDirectories: true)
    return folder
}

private func install(_ folder: URL, _ extra: [String] = [], executable: String? = nil) async -> RunResult {
    let environment = Environment(workingDirectory: "/", variables: [:], home: folder.appending(path: "home").path, isTerminal: false,
                                  executable: executable ?? folder.appending(path: "Ta Da.app/Contents/Helpers/tada").path)
    return await Tada.run(["claude-skill", "install"] + extra, in: environment)
}

private func data(_ result: RunResult) throws -> [String: Any] {
    let object = try #require(JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any])
    return try #require(object["data"] as? [String: Any])
}

private func error(_ result: RunResult) throws -> String? {
    let object = try #require(JSONSerialization.jsonObject(with: Data(result.stdout.utf8)) as? [String: Any])
    return (object["error"] as? [String: Any])?["code"] as? String
}

@Suite("tada claude-skill install") struct ClaudeSkillTests {
    @Test func linksTheAppsSkillOnce() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let link = folder.appending(path: "home/.claude/skills/ta-da").path
        let skill = folder.appending(path: "Ta Da.app/Contents/Resources/skills/ta-da").path
        let first = await install(folder)
        #expect(first.code == 0, "\(first.stdout)")
        #expect(try data(first)["changed"] as? Bool == true)
        #expect(try data(first)["target"] as? String == skill)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link) == skill)
        #expect(try data(await install(folder))["changed"] as? Bool == false)
    }

    @Test func replacesALinkToAnotherPlace() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let link = folder.appending(path: "home/.claude/skills/ta-da").path
        try FileManager.default.createDirectory(atPath: folder.appending(path: "home/.claude/skills").path, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: folder.appending(path: "Other/Ta Da.app/Contents/Resources/skills/ta-da").path)
        #expect(try data(await install(folder))["changed"] as? Bool == true)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link) == folder.appending(path: "Ta Da.app/Contents/Resources/skills/ta-da").path)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "home/.claude/skills").path) == ["ta-da"])
    }

    @Test func dryRunWritesNothing() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let result = await install(folder, ["--dry-run"])
        #expect(try data(result)["changed"] as? Bool == true)
        #expect(try data(result)["dryRun"] as? Bool == true)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "home/.claude/skills").path))
    }

    @Test func noClaudeOrNoAppIsNotFound() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let outside = await install(folder, executable: folder.appending(path: ".build/release/tada").path)
        #expect(outside.code == 3)
        #expect(try error(outside) == "NOT_FOUND")
        try FileManager.default.removeItem(at: folder.appending(path: "home/.claude"))
        let noClaude = await install(folder)
        #expect(noClaude.code == 3)
        #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "home/.claude").path))
    }

    @Test func aFolderAtThePathIsAConflict() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appending(path: "home/.claude/skills/ta-da")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
        let result = await install(folder)
        #expect(result.code == 4)
        #expect(try error(result) == "CONFLICT")
        var isDirectory: ObjCBool = false
        #expect(FileManager.default.fileExists(atPath: path.path, isDirectory: &isDirectory) && isDirectory.boolValue)
    }

    @Test func printsItsHelp() async {
        let environment = Environment(workingDirectory: "/", variables: [:], home: "/nonexistent", isTerminal: false)
        #expect(await Tada.run(["claude-skill", "--help"], in: environment).stdout.contains("USAGE: tada claude-skill"))
        #expect(await Tada.run(["help", "claude-skill", "install"], in: environment).stdout.contains("USAGE: tada claude-skill install"))
    }
}
