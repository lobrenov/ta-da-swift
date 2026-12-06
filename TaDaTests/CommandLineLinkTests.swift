#if os(macOS)
import Foundation
import Testing
@testable import TaDa

/// Settings ▸ Integrations: the commands that link the app's tada and its skill.
struct CommandLineLinkTests {
    @Test func linksTadaFromTheApp() {
        #expect(IntegrationsSettingsView.toolCommand(appPath: "/Applications/Ta Da.app") ==
            "mkdir -p ~/.local/bin && ln -sfn '/Applications/Ta Da.app/Contents/Helpers/tada' ~/.local/bin/tada")
    }

    @Test func linksTheSkillFromTheApp() {
        #expect(IntegrationsSettingsView.skillCommand(appPath: "/Applications/Ta Da.app") ==
            "'/Applications/Ta Da.app/Contents/Helpers/tada' claude-skill install")
    }

    @Test func quotesAnApostropheInThePath() {
        let command = IntegrationsSettingsView.toolCommand(appPath: "/Users/me/Leon's Apps/Ta Da.app")
        #expect(command.contains("'/Users/me/Leon'\\''s Apps/Ta Da.app/Contents/Helpers/tada'"))
    }
}

/// Settings ▸ Integrations: where a link to the app's tada or skill points.
@MainActor struct CommandLineLinkStateTests {
    /// A temporary folder with an app holding a tool and a skill folder, another app, and a repo's skill.
    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appending(path: "link-\(UUID().uuidString)").resolvingSymlinksInPath()
        for app in ["Ta Da.app", "Other/Ta Da.app"] {
            try FileManager.default.createDirectory(at: folder.appending(path: "\(app)/Contents/Helpers"), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: folder.appending(path: "\(app)/Contents/Resources/skills/ta-da"), withIntermediateDirectories: true)
            try Data().write(to: folder.appending(path: "\(app)/Contents/Helpers/tada"))
        }
        try FileManager.default.createDirectory(at: folder.appending(path: "repo/skills/ta-da"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appending(path: "home"), withIntermediateDirectories: true)
        return folder
    }

    @Test(arguments: ["Contents/Helpers/tada", "Contents/Resources/skills/ta-da"])
    func readsEachState(item: String) throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let expected = folder.appending(path: "Ta Da.app/\(item)").path
        let path = folder.appending(path: "home/link")
        func state(expected: String = expected) -> CommandLineLink { CommandLineLink.state(at: path.path, expected: expected) }
        func relink(_ destination: String) throws {
            try? FileManager.default.removeItem(at: path)
            try FileManager.default.createSymbolicLink(atPath: path.path, withDestinationPath: destination)
        }
        #expect(state() == .missing)
        for destination in [expected, expected + "/", folder.path + "/Other/../Ta Da.app/\(item)", "../Ta Da.app/\(item)"] {
            try relink(destination)
            #expect(state() == .linked, "\(destination)")
        }
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/alias", withDestinationPath: folder.path)
        #expect(state(expected: folder.path + "/alias/Ta Da.app/\(item)") == .linked)
        try relink(folder.path + "/alias/Ta Da.app/\(item)")
        #expect(state() == .linked)
        for destination in [folder.path + "/Other/Ta Da.app/\(item)", folder.path + "/repo/skills/ta-da", folder.path + "/Gone.app/\(item)"] {
            try relink(destination)
            #expect(state() == .elsewhere, "\(destination)")
        }
        try FileManager.default.removeItem(at: path)
        try Data().write(to: path)
        #expect(state() == .elsewhere)
        try FileManager.default.removeItem(at: path)
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: false)
        #expect(state() == .elsewhere)
    }
}
#endif
