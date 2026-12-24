import Foundation
import Testing
@testable import FirebaseWrapper

private struct Item: Decodable, Equatable {
    var name: String
    var at: Date?
}

@Suite struct JSONTests {
    private let stub = StubFirebase()
    private let unreadable = Firebase.Error.failed("Firebase sent an answer this app cannot read")

    @Test func jsonAddsItsOptionsLastAndReadsTheResult() async throws {
        stub.answer = { .success(#"[{"name": "one"}, {"name": "two"}]"#) }
        let items: [Item] = try await stub.cli.json(["functions:list"], project: "my-app")
        #expect(items == [Item(name: "one"), Item(name: "two")])
        #expect(stub.arguments == [["functions:list", "--project=my-app", "--json", "--debug"]])
    }

    @Test(arguments: ["deploy", "hosting:channel:deploy"])
    func aDeploysScriptsGetNoDebugSetting(command: String) async throws {
        stub.answer = { .success("{}") }
        let _: [String: String] = try await stub.cli.json([command, "--only=hosting"], project: "my-app")
        #expect(stub.arguments == [[command, "--only=hosting", "--project=my-app", "--json"]])
    }

    @Test func theLastAnswerCountsWhateverComesBeforeIt() async throws {
        var answer = StubFirebase.Answer.success(#"{"name": "real"}"#)
        answer.result.stdout = Data("> build\n{\n  \"status\": \"error\",\n  \"error\": \"a script's\"\n}\n".utf8) + answer.result.stdout
        answer.result.exitCode = 2
        stub.answers = [answer]
        let item: Item = try await stub.cli.json(["functions:list"])
        #expect(item.name == "real")
    }

    @Test func aStatusInsideTheResultIsNotTheAnswers() async throws {
        stub.answer = { .success("{\n    \"status\": \"error\",\n    \"name\": \"inner\"\n  }") }
        let item: Item = try await stub.cli.json(["functions:list"])
        #expect(item.name == "inner")
    }

    @Test func aCommandWithoutAResultGivesNil() async throws {
        stub.answer = { .text("{\n  \"status\": \"success\"\n}") }
        let nothing: Item? = try await stub.cli.json(["use"])
        #expect(nothing == nil)
        await #expect(throws: unreadable) { let _: [Item] = try await stub.cli.json(["use"]) }
    }

    @Test(arguments: [
        StubFirebase.Answer.success(#"{"title": "one"}"#), .success(#"{"name": "one", "at": "yesterday"}"#), .text("{\n  \"status\": \"new\"\n}"),
    ])
    func anAnswerThatCannotBeReadKeepsTheDecodingError(answer: StubFirebase.Answer) async throws {
        stub.answer = { answer }
        let error = await #expect(throws: Firebase.Error.self) { let _: Item = try await stub.cli.json(["use"]) }
        #expect(error == unreadable)
        guard case .failed(_, underlying: is DecodingError)? = error else {
            Issue.record("no DecodingError underneath")
            return
        }
    }

    @Test(arguments: [
        ("2026-12-01T09:30:00Z", 1_796_117_400), ("2026-12-01T09:30:00.5Z", 1_796_117_400.5), ("2026-12-01T09:30:00.120Z", 1_796_117_400.12),
        ("2026-12-01T09:30:00.123456Z", 1_796_117_400.123456), ("2026-12-01T09:30:00.123456789Z", 1_796_117_400.123456789),
    ] as [(String, TimeInterval)])
    func eachFormOfGooglesDatesIsRead(text: String, seconds: TimeInterval) async throws {
        stub.answer = { .success(#"{"name": "x", "at": "\#(text)"}"#) }
        let item: Item = try await stub.cli.json(["use"])
        #expect(abs(try #require(item.at).timeIntervalSince1970 - seconds) < 0.000_01)
    }

    @Test(arguments: [
        "Failed to list Firebase IOS apps. See firebase-debug.log for more info.", "Failed to list functions for my-app", "",
        "Failed to create note for issue a1, app 1:1:ios:a: Unable to parse JSON: SyntaxError: Unexpected token '<'",
    ])
    func wordsThatLeaveOutTheReasonGetItFromTheLog(words: String) async {
        stub.answers = [.error(words, log: CLILog.refused)]
        await #expect(throws: Firebase.Error.failed("No permission (HTTP 403)")) { let _: [Item] = try await stub.cli.json(["apps:list"]) }
        #expect(stub.arguments.count == 1)
    }

    @Test func wordsThatTellTheReasonDontNeedTheLog() async {
        stub.answers = [.error("Invalid project id: My App.", log: CLILog.refused)]
        await #expect(throws: Firebase.Error.failed("Invalid project id: My App.")) {
            let _: [Item] = try await stub.cli.json(["apps:list"], project: "My App")
        }
    }

    /// The CLI's token lasts an hour. Offline it can't get a new one, and it says that the login has ended.
    @Test func aPersonWhoIsOnlyOfflineIsNotToldToLogInAgain() async {
        let words = "Authentication Error: Your credentials are no longer valid. Please run firebase login --reauth"
        for (log, expected) in [
            (CLILog.noAnswer(CLILog.token), .failed("Firebase can't be reached")),
            (CLILog.answer(CLILog.token, 400, method: "POST"), .loggedOut), ("", .loggedOut),
        ] as [(String, Firebase.Error)] {
            stub.answers = [.error(words, log: log)]
            await #expect(throws: expected) { let _: [Item] = try await stub.cli.json(["projects:list"]) }
        }
    }

    @Test(arguments: [("15.38.0", Firebase.Error.outdated("firebase 15.38.0")), ("16.0.1", .failed("firebase gave no answer to crashlytics:notes:list"))])
    func noAnswerAsksForTheVersion(version: String, expected: Firebase.Error) async {
        stub.answer = { .stopped("- Loading\n") }
        stub.version = { .output("\(version)\n") }
        await #expect(throws: expected) { let _: [Item] = try await stub.cli.json(["crashlytics:notes:list"]) }
        #expect(stub.arguments == [["crashlytics:notes:list", "--json", "--debug"], ["--version"]])
    }

    /// With `--json`, the CLI's own words are in its answer or on standard error. Standard output has a script's.
    @Test func withoutAnAnswerTheWordsOfAScriptDontCount() async {
        stub.answer = { .text("Error: a script's words\n", exitCode: 1) }
        await #expect(throws: Firebase.Error.failed("firebase gave no answer to deploy")) { let _: [Item] = try await stub.cli.json(["deploy"]) }
    }

    /// The real `firebase` is a Node.js script, and an app opened in the Finder has no PATH to Node.js. Here both are scripts.
    @Test func aRealProcessFindsNodeAndLeavesItsLog() async throws {
        let tools = try TemporaryFolder()
        let firebase = try tools.addScript("firebase", "#!/usr/bin/env node\n")
        let log = try tools.addScript("refused.log", CLILog.refused)
        _ = try tools.addScript("node", """
            #!/bin/sh
            [ "$2 $3 $4" = "apps:list --json --debug" ] && cp '\(log)' firebase-debug.log
            printf '{\\n  "status": "error",\\n  "error": "Failed to list Firebase apps. See firebase-debug.log for more info."\\n}'
            exit 2
            """)
        let cli = FirebaseCLI(runner: ProcessRunner(), locate: { firebase })
        await #expect(throws: Firebase.Error.failed("No permission (HTTP 403)")) { let _: [Item] = try await cli.json(["apps:list"]) }
    }
}
