import Foundation
import Subprocess
import System

/// A command to run, and where.
public struct Command: Sendable, Equatable {
    public var executable: String
    public var arguments: [String]
    /// Added to the app's own environment.
    public var environment: [String: String]
    public var folder: URL
    public var timeout: TimeInterval

    public init(executable: String, arguments: [String], environment: [String: String], folder: URL, timeout: TimeInterval) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.folder = folder
        self.timeout = timeout
    }
}

public struct CommandResult: Sendable {
    public var exitCode: Int32
    public var stdout: Data
    public var stderr: String

    public init(exitCode: Int32, stdout: Data = Data(), stderr: String = "") {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
    }
}

public enum CommandError: Error, Equatable {
    case timedOut
    /// There is no program at the command's path.
    case notFound
}

/// Starts a command and waits for it: `ProcessRunner` in the app, a stub in tests.
public protocol CommandRunner: Sendable {
    func run(_ command: Command) async throws -> CommandResult
}

extension TimeInterval {
    /// A time limit of at least 1 second. A shorter one, 0, a negative one or NaN becomes 1 second: it would end a
    /// command at once, never end it, or crash. `.infinity` stays: no limit.
    var asTimeLimit: TimeInterval { self >= 1 ? self : 1 }
}

/// Runs a command with swift-subprocess.
///
/// Each command starts in a session of its own, without the app's terminal: a program that would ask the person
/// something there fails at once instead of waiting. A command that is cancelled or runs out of time is stopped with
/// the programs it started, which get 2 seconds to clean up. A time limit under 1 second, or NaN, is 1 second, and
/// `.infinity` means no limit.
public struct ProcessRunner: CommandRunner {
    /// About 30 years: longer timeouts never end.
    private static let longestTimeout: TimeInterval = 1e9
    /// How long a stopped command and the programs it started can go on after SIGTERM.
    private static let timeToCleanUp: Duration = .seconds(2)

    public init() {}

    public func run(_ command: Command) async throws -> CommandResult {
        let timeout = command.timeout.asTimeLimit
        return try await withThrowingTaskGroup(of: CommandResult?.self) { group in
            group.addTask { try await launch(command) }
            // `Task.sleep` crashes on a timeout too long to count, such as `.infinity`: that one never ends.
            if timeout < Self.longestTimeout {
                group.addTask {
                    try await Task.sleep(for: .seconds(timeout))
                    return nil  // The time is up.
                }
            }
            // The first to finish wins, and the other is cancelled: a cancelled command is stopped.
            defer { group.cancelAll() }

            guard let result = try await group.next() ?? nil else { throw CommandError.timedOut }
            return result
        }
    }

    private func launch(_ command: Command) async throws -> CommandResult {
        // A task cancelled before the command starts runs nothing.
        try Task.checkCancellation()

        var added: [Environment.Key: String?] = [:]
        for (name, value) in command.environment {
            // Only the signature of `init?(rawValue:)` can fail: any name makes a key.
            added[Environment.Key(rawValue: name)!] = value
        }

        var options = PlatformOptions()
        // A session of its own has no terminal: opening /dev/tty fails ("Device not configured").
        options.createSession = true
        // A cancelled command gets SIGTERM, and SIGKILL if it still runs 2 seconds later. In a session of its own, it
        // leads its own process group, so the programs it started (Node.js, a deploy's scripts) get them too.
        options.teardownSequence = [.gracefulShutDown(toProcessGroup: true, allowedDurationToNextStep: Self.timeToCleanUp)]

        do {
            let result = try await Subprocess.run(
                .path(FilePath(command.executable)), arguments: Arguments(command.arguments), environment: .inherit.updating(added),
                workingDirectory: FilePath(command.folder.path(percentEncoded: false)), platformOptions: options,
                input: .none, output: .sequence, error: .sequence
            ) { execution in
                do {
                    // Both pipes are read at once: a full pipe nobody reads would block the process.
                    async let errors = execution.standardError.collect()
                    let output = try await execution.standardOutput.collect()
                    let printed = try await (output, errors)
                    if Task.isCancelled { await Self.endGroup(of: execution.processIdentifier.value) }
                    return printed
                } catch {
                    if Task.isCancelled { await Self.endGroup(of: execution.processIdentifier.value) }
                    throw error
                }
            }
            // A cancelled command is stopped, but what it printed until then still comes back.
            try Task.checkCancellation()

            let (output, errors) = result.closureResult
            return CommandResult(
                exitCode: result.terminationStatus.code, stdout: output, stderr: String(decoding: errors, as: UTF8.self)
            )
        } catch let error as SubprocessError {
            throw error.code == .executableNotFound ? CommandError.notFound : SubprocessFailure(error: error)
        }
    }

    /// Waits until no program of a stopped command runs any more, and stops the ones that go on after `timeToCleanUp`.
    /// swift-subprocess sends SIGKILL only when the command itself still runs, and not when only a script of it does.
    /// The command's own process is not reaped yet, so no other group can have its number.
    private static func endGroup(of process: pid_t) async {
        // Not in the cancelled task: there, a sleep ends at once.
        await Task {
            let end = ContinuousClock.now + timeToCleanUp
            // This fails when only the command's own process is left, which has ended.
            while kill(-process, 0) == 0, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(20)) }
            kill(-process, SIGKILL)
        }.value
    }
}

/// Says in words what went wrong: for a `SubprocessError`, Foundation shows only its type and a number.
private struct SubprocessFailure: LocalizedError {
    var error: SubprocessError
    var errorDescription: String? { error.description }
}

extension TerminationStatus {
    /// The exit code or, for a command stopped by a signal, the signal: what Foundation's `Process` gave.
    fileprivate var code: Int32 {
        switch self {
        case .exited(let code), .signaled(let code): code
        }
    }
}

extension SubprocessOutputSequence {
    /// Reads until the other side closes.
    fileprivate func collect() async throws -> Data {
        var data = Data()
        for try await buffer in self {
            buffer.withUnsafeBytes { data.append(contentsOf: $0) }
        }
        return data
    }
}
