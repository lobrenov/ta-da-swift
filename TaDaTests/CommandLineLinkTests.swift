#if os(macOS)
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
            "mkdir -p ~/.claude/skills && ln -sfn '/Applications/Ta Da.app/Contents/Resources/skills/ta-da' ~/.claude/skills/ta-da")
    }

    @Test func quotesAnApostropheInThePath() {
        let command = IntegrationsSettingsView.toolCommand(appPath: "/Users/me/Leon's Apps/Ta Da.app")
        #expect(command.contains("'/Users/me/Leon'\\''s Apps/Ta Da.app/Contents/Helpers/tada'"))
    }
}
#endif
