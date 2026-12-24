import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct RunTests {
    private let stub = StubFirebase()

    @Test func aCommandInWordsGoesAsGiven() async throws {
        stub.answer = { .text("✔  Done\n") }
        let printed = try await stub.cli.run(["functions:config:get", "--note=-it's \"done\"\n$HOME"], project: "my-app")
        #expect(printed == "✔  Done\n")
        #expect(stub.arguments == [["functions:config:get", "--note=-it's \"done\"\n$HOME", "--project=my-app"]])
        #expect(stub.calls.first?.command.executable == "/bin/firebase")
    }

    @Test func eachCommandHasAFolderOfItsOwnThatIsGoneAfterwards() async throws {
        let cli = stub.cli
        async let one = cli.run(["login:list"])
        async let two = cli.run(["login:list"])
        _ = try await (one, two)
        #expect(Set(stub.calls.map(\.command.folder)).count == 2)
        for call in stub.calls {
            #expect(call.files == ["firebase.json": "{}"])
            #expect(call.permissions == 0o700)
            #expect(!FileManager.default.fileExists(atPath: call.command.folder.path))
        }
    }

    @Test func aCallUsesTheSettingsUnlessItGivesALimit() async throws {
        let cli = FirebaseCLI(runner: stub, locate: { "/bin/firebase" }, settings: Firebase.Settings(timeout: 5))
        for timeout in [nil, 7, 0] as [TimeInterval?] { _ = try await cli.run(["login:list"], timeout: timeout) }
        #expect(stub.calls.map(\.command.timeout) == [5, 7, 1])
    }

    /// `firebase --version` comes after a command that failed. It never gets more time than that one had.
    @Test func askingForTheVersionHasTheShorterLimit() async {
        stub.answer = { .stopped("") }
        let cli = FirebaseCLI(runner: stub, locate: { "/bin/firebase" }, settings: Firebase.Settings(timeout: 20))
        for timeout in [5, 600] as [TimeInterval] {
            await #expect(throws: Firebase.Error.self) { try await cli.run(["login"], timeout: timeout) }
            await #expect(throws: Firebase.Error.self) { let _: String = try await cli.json(["use"], timeout: timeout) }
        }
        #expect(stub.calls.map(\.command.timeout) == [5, 5, 5, 5, 600, 20, 600, 20])
    }

    @Test(arguments: ["", "-x"])
    func aProjectThatCannotExistIsNotFoundAndNothingRuns(project: String) async {
        await #expect(throws: Firebase.Error.notFound) { try await stub.cli.run(["apps:list"], project: project) }
        #expect(stub.calls.isEmpty)
    }

    @Test func aMacWithoutFirebaseRunsNothing() async {
        let cli = FirebaseCLI(runner: stub, locate: { nil })
        #expect(!cli.isInstalled && stub.cli.isInstalled)
        await #expect(throws: Firebase.Error.notInstalled) { try await cli.run(["login:list"]) }
        #expect(stub.calls.isEmpty)
    }

    @Test func theEnvironmentKeepsOtherLoginsOut() {
        let app = ["PATH": "/usr/bin:/bin", "FIREBASE_CLI_EXPERIMENTS": "webframeworks", "FIREBASE_TOKEN": "secret"]
        let environment = FirebaseCLI.environment(
            app: app, executable: "/x/bin/firebase", usualFolders: ["/u/bin"], folder: URL(filePath: "/work/"), runsScripts: false
        )
        #expect(environment == [
            "PATH": "/x/bin:/usr/bin:/bin:/u/bin", "NO_COLOR": "1", "NO_UPDATE_NOTIFIER": "1", "FIREBASE_TOKEN": "",
            "FIREBASE_DEBUG_PATH": "/work/firebase-debug.log", "FIREBASE_CLI_EXPERIMENTS": "webframeworks,crashlyticswritecli",
            "GOOGLE_APPLICATION_CREDENTIALS": "/work/no-credentials.json", "DEBUG": "",
        ])
        let bare = FirebaseCLI.environment(app: [:], executable: "/x/bin/firebase", usualFolders: ["/u/bin"], folder: URL(filePath: "/work/"), runsScripts: false)
        #expect(bare["PATH"] == "/x/bin:/u/bin" && bare["FIREBASE_CLI_EXPERIMENTS"] == "crashlyticswritecli")
    }

    @Test func onlyADeploysScriptsKeepGooglesDefaultCredentials() async throws {
        for command in ["deploy", "hosting:channel:deploy", "hosting:channel:list"] { _ = try await stub.cli.run([command]) }
        #expect(stub.calls.map { $0.command.environment["GOOGLE_APPLICATION_CREDENTIALS"] == nil } == [true, true, false])
        #expect(stub.calls.allSatisfy { $0.command.environment["FIREBASE_TOKEN"] == "" })
    }

    /// With any value in DEBUG, the CLI prints its debug lines too, and `logout` has the token in one of them. A deploy's
    /// scripts keep the app's own value.
    @Test func whatLogoutPrintsHasNoToken() async throws {
        for command in ["logout", "login:list", "deploy"] { _ = try await stub.cli.run([command]) }
        #expect(stub.calls.map { $0.command.environment["DEBUG"] } == ["", "", nil])
    }

    @Test(arguments: [
        (StubFirebase.Answer.stopped("env: node: No such file or directory\n", exitCode: 127), Firebase.Error.notInstalled),
        (.stopped("Error: CLI is out of date (on 16.0.1 , need at least 17.0.0)\n\nRun npm install -g firebase-tools to upgrade.\n"),
         .outdated("firebase 16.0.1")),
        (.stopped("Firebase CLI v16.0.1 is incompatible with Node.js v20.1.0 Please upgrade Node.js to version >=22.0.0 || >=24.0.0\n"),
         .outdated("Node.js 20.1.0")),
        (.stopped("node:internal/modules/cjs/loader:1228\n  throw err;\n\nError: Cannot find module 'semver'\nRequire stack:\n"),
         .failed("Cannot find module 'semver'")),
        (.stopped("error: unknown option '--bogus'\n"), .failed("unknown option '--bogus'")),
        (.stopped("(node:7) Warning: old\nerror: missing required argument 'site'\n"), .failed("missing required argument 'site'")),
        (.stopped("", exitCode: 9), .failed("firebase gave no answer to login")),
        (.text("\nError: Failed to start login: Failed to make request to https://auth.firebase.tools/attest\n", exitCode: 1),
         .failed("Firebase can't be reached")),
        (.text("\nError: foo is not a Firebase command\n\nDid you mean use?\n", exitCode: 1),
         .failed("foo is not a Firebase command\n\nDid you mean use?")),
    ])
    func eachFailureSaysWhatWentWrong(answer: StubFirebase.Answer, expected: Firebase.Error) async {
        stub.answer = { answer }
        await #expect(throws: expected) { try await stub.cli.run(["login"]) }
    }

    @Test func aFailureOfAnOldCLIIsItsAge() async {
        stub.answer = { .text("\nError: Cannot run login in non-interactive mode. See login:ci to generate a token.\n", exitCode: 1) }
        stub.version = { .output("15.20.0\n") }
        await #expect(throws: Firebase.Error.outdated("firebase 15.20.0")) { try await stub.cli.run(["login"]) }
        #expect(stub.arguments == [["login"], ["--version"]])
    }

    @Test func aVersionThatCannotBeReadLeavesTheFirstFailure() async {
        stub.answer = { .text("\nError: foo is not a Firebase command\n", exitCode: 1) }
        for version in [{ throw CommandError.timedOut }, { .output("next\n") }] as [@Sendable () throws -> CommandResult] {
            stub.version = version
            await #expect(throws: Firebase.Error.failed("foo is not a Firebase command")) { try await stub.cli.run(["foo"]) }
        }
    }

    @Test func theRunnersErrorsAreTranslated() async {
        struct Broken: LocalizedError { var errorDescription: String? { "The disk is full" } }
        for (thrown, expected) in [
            (CommandError.timedOut, .timedOut), (CommandError.notFound, .notInstalled), (CancellationError(), .cancelled),
            (Broken(), .failed("The disk is full")),
        ] as [(any Error, Firebase.Error)] {
            stub.answer = { throw thrown }
            await #expect(throws: expected) { try await stub.cli.run(["login:list"]) }
        }
    }

    @Test func aCancelWhileTheVersionIsReadIsACancel() async {
        stub.answer = { .stopped("") }
        stub.version = { throw CancellationError() }
        await #expect(throws: Firebase.Error.cancelled) { try await stub.cli.run(["login"]) }
    }
}
