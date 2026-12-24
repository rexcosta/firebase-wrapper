import Foundation

/// Runs the Firebase CLI, `firebase`. The login stays with it: this never sees the token.
public struct FirebaseCLI: Sendable {
    public let settings: Firebase.Settings
    let runner: any CommandRunner
    private let locateExecutable: @Sendable () -> String?

    /// The `firebase` on this Mac.
    public init(settings: Firebase.Settings = .defaults) {
        self.init(runner: ProcessRunner(), locate: { Self.locateOnThisMac() }, settings: settings)
    }

    /// A `firebase` that `runner` runs and `locate` finds, such as a stub in tests.
    public init(runner: any CommandRunner, locate: @escaping @Sendable () -> String?, settings: Firebase.Settings = .defaults) {
        self.runner = runner
        self.locateExecutable = locate
        self.settings = settings
    }

    /// Whether this Mac has `firebase`. Looks at the disk only, so it can be asked at any time.
    public var isInstalled: Bool { locateExecutable() != nil }

    /// Runs a command, such as `["functions:list"]`, with `--json`, and decodes its `result`. The command comes first,
    /// then its options, as `--name=value`. It runs in a temporary folder of its own, so paths have to be full. A `Date`
    /// is read in Google's form, "2026-12-22T10:00:00Z". It refuses the commands of the login, such as `login:list`: their
    /// JSON or their log can have a token. `timeout`: in seconds; nil for the one in the settings, which is short for a
    /// deploy.
    public func json<T: Decodable>(
        _ arguments: [String], project: Firebase.Project.ID? = nil, timeout: TimeInterval? = nil
    ) async throws(Firebase.Error) -> T {
        try await json(arguments, project: project, files: [:], timeout: timeout)
    }

    /// The same, for a command that reads `files`: texts by the name that they get in its folder.
    func json<T: Decodable>(
        _ arguments: [String], project: Firebase.Project.ID? = nil, files: [String: String], timeout: TimeInterval? = nil
    ) async throws(Firebase.Error) -> T {
        // `--debug` keeps the log, which can have the reason of a failure. A project's scripts would get that setting too.
        let options = try Self.option(for: project) + ["--json"] + (Self.runsScripts(arguments) ? [] : ["--debug"])
        let timeout = timeout ?? settings.timeout
        let (result, log) = try await execute(arguments + options, files: files, timeout: timeout, readsLog: true)

        switch try Answer<T>(in: result.stdout) {
        case .success(let value)?: return value
        case .error(let words)?:
            throw Firebase.Error(script: words, before: result.stdout.beforeTheAnswer, standardError: result.stderr)
                ?? Firebase.Error(words: words, log: log)
        case nil: throw await failure(of: result, to: arguments.first, timeout: timeout)
        }
    }

    /// Runs a command that answers in words, in the same way, and returns what it printed.
    public func run(
        _ arguments: [String], project: Firebase.Project.ID? = nil, timeout: TimeInterval? = nil
    ) async throws(Firebase.Error) -> String {
        let timeout = timeout ?? settings.timeout
        let (result, _) = try await execute(arguments + Self.option(for: project), timeout: timeout)
        let printed = String(decoding: result.stdout, as: UTF8.self)
        guard result.exitCode == 0 else {
            let answer = Self.words(inAnswer: printed)
            if let answer, let error = Firebase.Error(script: answer.words, before: answer.before, standardError: result.stderr) { throw error }
            throw await failure(of: result, to: arguments.first, words: answer?.words, timeout: timeout)
        }
        return printed
    }

    /// An empty project would mean another one, and one that starts with "-" can't exist.
    private static func option(for project: Firebase.Project.ID?) throws(Firebase.Error) -> [String] {
        guard let project else { return [] }
        guard !project.isEmpty, !project.hasPrefix("-") else { throw .notFound }
        return ["--project=\(project)"]
    }

    /// Runs `firebase` with these arguments, and gives what it printed, whatever its exit code is. `files`: texts for its
    /// folder, by name. `readsLog`: whether to give the command's log too. Never for a command that answers in words:
    /// `logout` writes the token there.
    func execute(
        _ arguments: [String], files: [String: String] = [:], timeout: TimeInterval, readsLog: Bool = false
    ) async throws(Firebase.Error) -> (result: CommandResult, log: String) {
        guard !Self.canShowAToken(arguments) else {
            throw .failed("The commands of the login run without --json and --debug, which can show a token")
        }
        guard let executable = locateExecutable() else { throw .notInstalled }
        return try await inFolder { folder in
            for (name, text) in files { try Data(text.utf8).write(to: folder.appending(path: name)) }
            let environment = Self.environment(
                app: ProcessInfo.processInfo.environment, executable: executable, usualFolders: Self.usualFoldersOnThisMac(),
                folder: folder, runsScripts: Self.runsScripts(arguments)
            )
            let result = try await runner.run(
                Command(
                    executable: executable, arguments: arguments, environment: environment, folder: folder, timeout: timeout.asTimeLimit
                )
            )
            let log = readsLog ? try? Data(contentsOf: WorkFolder.log(in: folder)) : nil
            return (result, String(decoding: log ?? Data(), as: UTF8.self))
        }
    }

    /// Does `work` in a new folder, which is gone afterwards, and says what went wrong as a `Firebase.Error`.
    func inFolder<Output>(_ work: (URL) async throws -> Output) async throws(Firebase.Error) -> Output {
        do {
            let folder = try WorkFolder()
            defer { folder.remove() }
            return try await work(folder.url)
        } catch CommandError.notFound {
            throw .notInstalled
        } catch CommandError.timedOut {
            throw .timedOut
        } catch is CancellationError {
            throw .cancelled
        } catch {
            throw .failed(error.localizedDescription, underlying: error)
        }
    }

    /// Whether a token can be in what this command prints or logs. In JSON, `login:list` has the tokens of every account,
    /// and the debug lines of `logout` have the one that it revokes.
    private static func canShowAToken(_ arguments: [String]) -> Bool {
        let command = arguments.first { !$0.hasPrefix("-") } ?? ""
        guard command == "login" || command.hasPrefix("login:") || command == "logout" else { return false }
        return arguments.contains { ["--json", "-j", "--debug"].contains($0) }
    }

    /// The commands that run the scripts of a project.
    private static func runsScripts(_ arguments: [String]) -> Bool {
        ["deploy", "hosting:channel:deploy"].contains(arguments.first)
    }
}
