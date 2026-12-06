#if os(macOS)
import Testing
@testable import TaDa

/// Settings ▸ Integrations ▸ Command line: the command that links the app's tada and skill.
struct CommandLineLinkTests {
    @Test func linksTadaAndTheSkillWhenClaudeIsSetUp() {
        #expect(IntegrationsSettingsView.linkCommand(appPath: "/Applications/Ta Da.app") ==
            "mkdir -p ~/.local/bin && ln -sfn '/Applications/Ta Da.app/Contents/Helpers/tada' ~/.local/bin/tada && "
            + "if [ -d ~/.claude ]; then mkdir -p ~/.claude/skills && "
            + "ln -sfn '/Applications/Ta Da.app/Contents/Resources/skills/ta-da' ~/.claude/skills/ta-da; fi")
    }

    @Test func quotesAnApostropheInThePath() {
        let command = IntegrationsSettingsView.linkCommand(appPath: "/Users/me/Leon's Apps/Ta Da.app")
        #expect(command.contains("'/Users/me/Leon'\\''s Apps/Ta Da.app/Contents/Helpers/tada'"))
    }
}
#endif
