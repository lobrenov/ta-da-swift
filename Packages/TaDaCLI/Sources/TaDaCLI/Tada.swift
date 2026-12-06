import ArgumentParser
import Foundation
import TaDaCore

/// `tada`: Ta Da's tasks, projects and areas from the command line.
public struct Tada: AsyncParsableCommand {
    public static let configuration = CommandConfiguration(
        commandName: "tada",
        abstract: "Read and change a Ta Da folder's tasks, projects and areas.",
        discussion: """
            The folder is --vault (a path, or a name from ~/.config/ta-da/vaults), else TADA_VAULT, else the nearest \
            parent of the working directory with a top-level "Ta Da/" folder, else the list's first folder.
            Output is text in a terminal and JSON when piped. Exit codes: 1 runtime, 2 invalid argument or ambiguous, \
            3 not found, 4 conflict or needs an answer, 5 no vault.
            """,
        version: version,
        subcommands: [VaultCommand.self, VaultsCommand.self, TodayCommand.self, AgendaCommand.self, UpcomingCommand.self,
                      TasksCommand.self, ProjectsCommand.self, AreasCommand.self, TagsCommand.self, ShowCommand.self,
                      SubtaskCommand.self, DoctorCommand.self, AddCommand.self, StatusCommand.self, CompleteCommand.self,
                      CancelCommand.self, ReopenCommand.self, ScheduleCommand.self, DeadlineCommand.self, AgendaOnCommand.self,
                      AgendaOffCommand.self, MoveCommand.self, TagCommand.self, ClaudeSkillCommand.self]
    )

    /// The app's version and build, from the Info.plist section an Xcode build embeds; `dev` from SwiftPM.
    static var version: String {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String, let build = info?["CFBundleVersion"] as? String
        else { return "dev" }
        return "\(version) (\(build))"
    }

    public init() {}

    /// Runs tada with the process's arguments, prints its output and exits with its code.
    public static func execute() async {
        let result = await run(Array(CommandLine.arguments.dropFirst()), in: .current)
        FileHandle.standardOutput.write(Data(result.stdout.utf8))
        FileHandle.standardError.write(Data(result.stderr.utf8))
        Foundation.exit(result.code)
    }

    /// Parses and runs `arguments`, returning what to print and the exit code.
    static func run(_ arguments: [String], in environment: Environment) async -> RunResult {
        let command: any ParsableCommand
        do {
            command = try parseAsRoot(arguments)
        } catch {
            guard exitCode(for: error) != .success else { return RunResult(stdout: fullMessage(for: error) + "\n") }
            let json = arguments.contains("--json") || arguments.contains("--format=json")
                || zip(arguments, arguments.dropFirst()).contains { $0 == ("--format", "json") } || !environment.isTerminal
            return render(CLIError(.invalidArgument, message(for: error)), json: json)
        }
        guard let tada = command as? any TadaCommand else {
            // Help and command groups: running them throws the help to print.
            var command = command
            do { try command.run() } catch { return RunResult(stdout: fullMessage(for: error) + "\n") }
            return RunResult(stdout: helpMessage() + "\n")
        }
        let json = tada.global.isJSON(in: environment)
        do {
            let context = try Context(options: tada.global, environment: environment)
            let output = try await tada.output(in: context)
            return render(output, json: json, today: context.today)
        } catch let error as CLIError {
            return render(error, json: json)
        } catch {
            return render(CLIError(.runtime, error.localizedDescription), json: json)
        }
    }

    private static func render(_ output: Output, json: Bool, today: LocalDate) -> RunResult {
        guard json else { return RunResult(stdout: output.text.isEmpty ? "" : output.text + "\n") }
        let meta: [String: Any] = ["today": today.description, "vault": orNull(output.vault), "truncated": output.truncated]
        return RunResult(stdout: jsonText(["ok": true, "data": output.data, "meta": meta]))
    }

    private static func render(_ error: CLIError, json: Bool) -> RunResult {
        let code = error.code.exitCode
        guard json else {
            return RunResult(stderr: "error: \(error.message)\n" + (error.hint.map { "hint: \($0)\n" } ?? ""), code: code)
        }
        var body: [String: Any] = ["code": error.code.rawValue, "message": error.message]
        if let hint = error.hint { body["hint"] = hint }
        if let currentRevision = error.currentRevision { body["currentRevision"] = currentRevision }
        return RunResult(stdout: jsonText(["ok": false, "error": body]), code: code)
    }
}

/// What a run prints and its exit code.
struct RunResult: Equatable {
    var stdout = ""
    var stderr = ""
    var code: Int32 = 0
}

/// The process's surroundings, passed in so tests can give their own.
struct Environment: Sendable {
    var workingDirectory: String
    var variables: [String: String]
    var home: String
    /// Whether standard output is a terminal: text when it is, JSON when piped.
    var isTerminal: Bool
    /// The running tada, symlinks resolved.
    var executable: String? = nil

    static var current: Environment {
        Environment(workingDirectory: FileManager.default.currentDirectoryPath,
                    variables: ProcessInfo.processInfo.environment,
                    home: FileManager.default.homeDirectoryForCurrentUser.path,
                    isTerminal: isatty(STDOUT_FILENO) == 1,
                    executable: Bundle.main.executableURL?.resolvingSymlinksInPath().path)
    }
}

/// The options every command takes.
struct GlobalOptions: ParsableArguments {
    @Option(help: "The Ta Da folder: a path, or a name from ~/.config/ta-da/vaults.")
    var vault: String?

    @Option(help: "Today, as YYYY-MM-DD. Default: the local date.")
    var today: String?

    @Option(help: "text or json. Default: text in a terminal, json when piped.")
    var format: Format?

    @Flag(help: "The same as --format json.")
    var json = false

    @Option(help: "At most this many rows in a list.")
    var limit: Int?

    enum Format: String, ExpressibleByArgument {
        case text, json
    }

    func isJSON(in environment: Environment) -> Bool {
        json || format == .json || (format == nil && !environment.isTerminal)
    }
}

/// A command that runs in a `Context` and returns its output.
protocol TadaCommand: AsyncParsableCommand {
    var global: GlobalOptions { get }
    func output(in context: Context) async throws -> Output
}

extension TadaCommand {
    mutating func run() async throws {}
}

/// A command's result: `data` for JSON and `text` for a terminal.
struct Output {
    var data: Any
    var text: String
    /// The folder the command read, for JSON's `meta.vault`.
    var vault: String?
    /// Whether `--limit` cut the list.
    var truncated = false
}

struct CLIError: Error {
    enum Code: String {
        case runtime = "RUNTIME"
        case invalidArgument = "INVALID_ARGUMENT"
        case ambiguous = "AMBIGUOUS"
        case notFound = "NOT_FOUND"
        case conflict = "CONFLICT"
        case needsAnswer = "NEEDS_ANSWER"
        case noVault = "NO_VAULT"

        var exitCode: Int32 {
            switch self {
            case .runtime: 1
            case .invalidArgument, .ambiguous: 2
            case .notFound: 3
            case .conflict, .needsAnswer: 4
            case .noVault: 5
            }
        }
    }

    var code: Code
    var message: String
    var hint: String?
    /// A `CONFLICT`'s file's revision now.
    var currentRevision: String?

    init(_ code: Code, _ message: String, hint: String? = nil, currentRevision: String? = nil) {
        self.code = code
        self.message = message
        self.hint = hint
        self.currentRevision = currentRevision
    }
}

func orNull(_ value: Any?) -> Any { value ?? NSNull() }

/// Pretty JSON with sorted keys and a final newline.
func jsonText(_ object: Any) -> String {
    let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
    return String(decoding: data, as: UTF8.self) + "\n"
}
