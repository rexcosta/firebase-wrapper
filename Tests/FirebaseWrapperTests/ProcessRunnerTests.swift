import FirebaseWrapper
import Foundation
import Testing

@Suite struct ProcessRunnerTests {
    private func sh(
        _ script: String, environment: [String: String] = [:], in folder: TemporaryFolder? = nil, timeout: TimeInterval = 10
    ) async throws -> CommandResult {
        let folder = try folder ?? TemporaryFolder()
        return try await ProcessRunner().run(
            Command(executable: "/bin/sh", arguments: ["-c", script], environment: environment, folder: folder.url, timeout: timeout)
        )
    }

    @Test func outputErrorsAndExitCodeComeBackApart() async throws {
        let result = try await sh("echo out; echo err >&2; exit 3")
        #expect(result.exitCode == 3)
        #expect(String(decoding: result.stdout, as: UTF8.self) == "out\n")
        #expect(result.stderr == "err\n")
    }

    @Test func aCommandRunsInItsFolder() async throws {
        let folder = try TemporaryFolder()
        _ = try await sh("echo here > made", in: folder)
        #expect(folder.text(of: "made") == "here\n")
    }

    @Test func theEnvironmentIsAddedToTheAppsOwn() async throws {
        let home = try #require(ProcessInfo.processInfo.environment["HOME"])
        let result = try await sh(#"printf '%s|%s|%s' "$TEXT" "${EMPTY+set}" "$HOME""#, environment: ["TEXT": "a \"b\" = é\nc", "EMPTY": ""])
        #expect(String(decoding: result.stdout, as: UTF8.self) == "a \"b\" = é\nc|set|\(home)")
    }

    @Test func outputLargerThanAPipeDoesNotHang() async throws {
        let result = try await sh("head -c 1000000 /dev/zero; head -c 1000000 /dev/zero >&2")
        #expect(result.stdout.count == 1_000_000)
        #expect(result.stderr.utf8.count == 1_000_000)
    }

    @Test func aSlowCommandIsStopped() async {
        let start = ContinuousClock.now
        await #expect(throws: CommandError.timedOut) { try await sh("exec sleep 20", timeout: 1) }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test(arguments: [0, -5, .nan, 0.2] as [TimeInterval])
    func aTimeLimitUnderOneSecondIsOneSecond(timeout: TimeInterval) async {
        let start = ContinuousClock.now
        await #expect(throws: CommandError.timedOut) { try await sh("exec sleep 3", timeout: timeout) }
        #expect(ContinuousClock.now - start >= .milliseconds(950))
    }

    /// Apart from the others: before the rule, it stopped the whole test run.
    @Test func minusInfinityIsOneSecondToo() async {
        let start = ContinuousClock.now
        await #expect(throws: CommandError.timedOut) { try await sh("exec sleep 3", timeout: -.infinity) }
        #expect(ContinuousClock.now - start >= .milliseconds(950))
    }

    @Test func anInfiniteTimeoutLetsTheCommandFinish() async throws {
        let result = try await sh("echo done", timeout: .infinity)
        #expect(String(decoding: result.stdout, as: UTF8.self) == "done\n")
    }

    @Test func cancellingTheTaskStopsTheCommand() async {
        let start = ContinuousClock.now
        let task = Task { try await sh("exec sleep 20", timeout: 30) }
        try? await Task.sleep(for: .milliseconds(100))
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func aCommandThatLeavesAChildRunningStillReturns() async throws {
        let start = ContinuousClock.now
        let result = try await sh("sleep 10 & echo done")
        #expect(String(decoding: result.stdout, as: UTF8.self) == "done\n")
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func aCommandStartsInASessionOfItsOwnWithoutTheAppsTerminal() async throws {
        let folder = try TemporaryFolder()
        let task = Task { try await sh("echo $$ > pid; exec sleep 20", in: folder, timeout: 30) }
        let pid = try #require(try await folder.processID())
        #expect(getsid(pid) == pid)
        #expect(getsid(pid) != getsid(0))
        task.cancel()
        _ = await task.result
    }

    @Test func aStoppedCommandIsStoppedWithTheProgramsItStarted() async throws {
        let folder = try TemporaryFolder()
        await #expect(throws: CommandError.timedOut) {
            try await sh("sleep 30 </dev/null >/dev/null 2>&1 & echo $! > pid; wait", in: folder, timeout: 1)
        }
        let sleep = try #require(try await folder.processID())
        defer { kill(sleep, SIGKILL) }
        let deadline = ContinuousClock.now + .seconds(3)
        while kill(sleep, 0) == 0, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(kill(sleep, 0) != 0)
    }

    /// The shell ends at SIGTERM, and what it started doesn't.
    @Test(arguments: [(#"trap "" TERM"#, false), (#"trap "sleep 1; echo done > cleaned; exit" TERM"#, true)])
    func aProgramThatGoesOnAfterTheSignalGetsTwoSeconds(trap: String, cleansUp: Bool) async throws {
        let folder = try TemporaryFolder()
        let script = try folder.addScript("script", "#!/bin/sh\n\(trap)\necho $$ > pid\nwhile :; do sleep 0.1; done\n")
        let start = ContinuousClock.now
        await #expect(throws: CommandError.timedOut) { try await sh("'\(script)' </dev/null >/dev/null 2>&1 & wait", in: folder, timeout: 1) }
        #expect(ContinuousClock.now - start < .seconds(5))
        let program = try #require(try await folder.processID())
        defer { kill(program, SIGKILL) }
        let deadline = ContinuousClock.now + .seconds(1)
        while kill(program, 0) == 0, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(kill(program, 0) != 0)
        #expect((folder.text(of: "cleaned") != nil) == cleansUp)
    }

    @Test func aProgramThatIsGoneIsNotFound() async throws {
        let folder = try TemporaryFolder()
        let command = Command(executable: "/no/such/command", arguments: [], environment: [:], folder: folder.url, timeout: 1)
        await #expect(throws: CommandError.notFound) { try await ProcessRunner().run(command) }
    }

    @Test func anotherProblemWithTheStartIsNamedInTheError() async throws {
        let command = Command(executable: "/bin/sh", arguments: [], environment: [:], folder: URL(filePath: "/no/such/folder"), timeout: 1)
        let error = await #expect(throws: (any Error).self) { try await ProcessRunner().run(command) }
        #expect(error?.localizedDescription.contains("/no/such/folder") == true)
    }
}
