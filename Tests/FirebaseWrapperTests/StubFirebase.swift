import Foundation
@testable import FirebaseWrapper

/// Stands in for `firebase`. `--version` gets `version`, and every other command gets the next of `answers`, then
/// `answer`. Records each command, and what was in its folder while it ran.
final class StubFirebase: CommandRunner, @unchecked Sendable {
    struct Answer: Sendable {
        var result: CommandResult
        /// What the command writes to its log.
        var log = ""
    }

    struct Call {
        var command: Command
        /// The files in the folder, by name.
        var files: [String: String]
        var permissions: Int?
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    /// What `firebase --version` prints.
    var version: @Sendable () throws -> CommandResult = { .output("16.0.1\n") }
    /// Answers for the other commands, one each, in turn, before `answer` answers the rest.
    var answers: [Answer] = []
    var answer: @Sendable () throws -> Answer = { .text("") }

    /// Every command, in the order they came.
    var calls: [Call] { lock.withLock { recorded } }
    var arguments: [[String]] { calls.map(\.command.arguments) }
    /// A CLI over this stub, as if `firebase` were installed at /bin/firebase.
    var cli: FirebaseCLI { FirebaseCLI(runner: self, locate: { "/bin/firebase" }) }
    /// The typed clients, over this stub.
    var firebase: Firebase { Firebase(cli: cli) }

    func run(_ command: Command) async throws -> CommandResult {
        let names = try FileManager.default.contentsOfDirectory(atPath: command.folder.path)
        let files = try names.map { ($0, try String(contentsOf: command.folder.appending(path: $0), encoding: .utf8)) }
        let attributes = try FileManager.default.attributesOfItem(atPath: command.folder.path)
        let call = Call(command: command, files: Dictionary(uniqueKeysWithValues: files), permissions: attributes[.posixPermissions] as? Int)
        let isVersion = command.arguments == ["--version"]
        let queued = lock.withLock {
            recorded.append(call)
            return isVersion || answers.isEmpty ? nil : answers.removeFirst()
        }
        if isVersion { return try version() }

        let next = try queued ?? answer()
        if !next.log.isEmpty, let path = command.environment["FIREBASE_DEBUG_PATH"] {
            try Data(next.log.utf8).write(to: URL(filePath: path))
        }
        return next.result
    }
}

extension CommandResult {
    /// What a command that worked prints.
    static func output(_ text: String) -> CommandResult { CommandResult(exitCode: 0, stdout: Data(text.utf8)) }
}

extension StubFirebase.Answer {
    /// A command that answers in words.
    static func text(_ text: String, exitCode: Int32 = 0) -> Self { Self(result: CommandResult(exitCode: exitCode, stdout: Data(text.utf8))) }

    /// A command that could not start: words on standard error only.
    static func stopped(_ words: String, exitCode: Int32 = 1) -> Self { Self(result: CommandResult(exitCode: exitCode, stderr: words)) }

    /// What `--json` prints for a command that worked, with this JSON as its `result`.
    static func success(_ result: String) -> Self { text("{\n  \"status\": \"success\",\n  \"result\": \(result)\n}") }

    /// What `--json` prints for a command that failed with these words.
    static func error(_ words: String, log: String = "", exitCode: Int32 = 1) -> Self {
        let words = String(decoding: try! JSONEncoder().encode(words), as: UTF8.self)
        var answer = text("{\n  \"status\": \"error\",\n  \"error\": \(words)\n}", exitCode: exitCode)
        answer.log = log
        return answer
    }
}
