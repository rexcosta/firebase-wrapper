import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct DeployTests {
    private let stub = StubFirebase()
    private let folder = URL(filePath: "/Sites/My Shop", directoryHint: .isDirectory)
    private static let config = "--config=/Sites/My Shop/firebase.json"
    /// Only its success counts.
    private static let sites = StubFirebase.Answer.success(#"{"sites": [{"name": "in a new form"}]}"#)
    private static let done = StubFirebase.Answer.success(#"{"my-shop": {"site": "my-shop", "url": "https://my-shop--pr-7-1a2b.web.app"}}"#)

    private func deploy(to channel: String = "pr-7", targets: [String] = [], expiresIn: TimeInterval? = nil) async throws(Firebase.Error) -> [Firebase.Preview] {
        try await stub.firebase.hosting.deployPreview(from: folder, to: channel, in: "my-app", targets: targets, expiresIn: expiresIn)
    }

    @Test func aPreviewIsDeployedForEachSite() async throws {
        stub.answers = [Self.sites, .success("""
            {"shop": {"target": "shop", "site": "my-shop", "url": "https://my-shop--pr-7-1a2b.web.app", "version": "3c4d",
                      "expireTime": "2026-12-01T09:30:00.500Z"},
             "my-blog": {"site": "my-blog", "url": "https://my-blog--pr-7-5e6f.web.app", "version": ""}}
            """)]
        #expect(try await deploy(to: "pr/7", targets: ["shop", "a/b"], expiresIn: 90) == [
            Firebase.Preview(site: "my-blog", target: nil, url: try #require(URL(string: "https://my-blog--pr-7-5e6f.web.app")), expiresAt: nil),
            Firebase.Preview(
                site: "my-shop", target: "shop", url: try #require(URL(string: "https://my-shop--pr-7-1a2b.web.app")), expiresAt: Crash.date + 0.5
            ),
        ])
        // The deploy's scripts would get `--debug` too.
        #expect(stub.arguments == [
            ["hosting:sites:list", Self.config, "--project=my-app", "--json", "--debug"],
            ["hosting:channel:deploy", "pr-7", Self.config, "--only=shop,a/b", "--expires=2m", "--project=my-app", "--json"],
        ])
        #expect(stub.calls.map(\.command.timeout) == [60, 30 * 60])
    }

    @Test func theShorterCallLeavesTheRestToTheCLI() async throws {
        stub.answers = [Self.sites, Self.done]
        // A folder that isn't given in full is one in the app's current folder.
        let previews = try await stub.firebase.hosting.deployPreview(from: URL(filePath: "Shop"), to: "pr-7", in: "my-app")
        #expect(previews.map(\.site) == ["my-shop"])
        let config = "--config=\(FileManager.default.currentDirectoryPath)/Shop/firebase.json"
        #expect(stub.arguments.last == ["hosting:channel:deploy", "pr-7", config, "--project=my-app", "--json"])
    }

    /// The CLI would make its channel and deploy it twice, at the same time.
    @Test func aTargetThatIsGivenTwiceIsDeployedOnce() async throws {
        stub.answers = [Self.sites, Self.done]
        _ = try await deploy(targets: ["shop", "blog", "shop"])
        #expect(stub.arguments.last == ["hosting:channel:deploy", "pr-7", Self.config, "--only=shop,blog", "--project=my-app", "--json"])
    }

    /// The CLI remembers the account of a folder by the path that a program in Terminal gets for it.
    @Test func aFolderBehindASymbolicLinkGoesInByItsRealPath() async throws {
        let here = try TemporaryFolder()
        let shop = here.url.appending(path: "My Shop"), link = here.url.appending(path: "Link")
        try FileManager.default.createDirectory(at: shop, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: shop)
        let pwd = Command(executable: "/bin/pwd", arguments: ["-P"], environment: [:], folder: link, timeout: 10)
        let path = try await String(decoding: ProcessRunner().run(pwd).stdout, as: UTF8.self).trimmingCharacters(in: .newlines)

        stub.answers = [Self.sites, Self.done]
        _ = try await stub.firebase.hosting.deployPreview(from: link, to: "pr-7", in: "my-app")
        let configs = stub.arguments.map { $0.filter { $0.hasPrefix("--config=") } }
        #expect(configs == [["--config=\(path)/firebase.json"], ["--config=\(path)/firebase.json"]])
    }

    @Test(arguments: [(0.5, "1m"), (60, "1m"), (61, "2m"), (7 * 24 * 3600, "10080m"), (30 * 24 * 3600, "43200m")] as [(TimeInterval, String)])
    func theTimeOfAPreviewGoesInWholeMinutes(seconds: TimeInterval, option: String) async throws {
        stub.answers = [Self.sites, Self.done]
        _ = try await deploy(expiresIn: seconds)
        #expect(stub.arguments.last?.contains("--expires=\(option)") == true)
    }

    @Test(arguments: [0, -60, 30 * 24 * 3600 + 1, .nan, .infinity, -.infinity] as [TimeInterval])
    func aTimeThatTheCLICannotGiveIsRefusedAndNothingRuns(seconds: TimeInterval) async {
        await #expect(throws: Firebase.Error.failed("A preview can last from 1 minute to 30 days")) { try await deploy(expiresIn: seconds) }
        #expect(stub.calls.isEmpty)
    }

    @Test func whatCannotBeDeployedRunsNothing() async throws {
        for name in WrongIDs.all where !["a/b", "a#b"].contains(name) {
            await #expect(throws: Firebase.Error.failed("\"\(name)\" can't be the name of a channel")) { try await deploy(to: name) }
        }
        for name in WrongIDs.names {
            await #expect(throws: Firebase.Error.failed("\"\(name)\" can't be the name of a target")) { try await deploy(targets: ["shop", name]) }
        }
        for name in ["live", "Live"] {
            await #expect(throws: Firebase.Error.failed("A preview can't go to the live channel")) { try await deploy(to: name) }
        }
        let page = try #require(URL(string: "https://example.com/shop"))
        await #expect(throws: Firebase.Error.failed("The folder to deploy has to be on this Mac")) {
            try await stub.firebase.hosting.deployPreview(from: page, to: "pr-7", in: "my-app")
        }
        #expect(stub.calls.isEmpty)
    }

    /// A deploy keeps Google's default credentials for its scripts, so it can't tell that no one is logged in. The first
    /// command can. It gets the folder's firebase.json too: the CLI can remember another account for that folder.
    @Test func withoutALoginNoScriptRuns() async {
        stub.answers = [.error("Failed to authenticate, have you run firebase login?")]
        await #expect(throws: Firebase.Error.loggedOut) { try await deploy() }
        #expect(stub.arguments.map(\.first) == ["hosting:sites:list"])
    }

    /// The CLI calls it a success.
    @Test func aFolderWithoutHostingIsAnError() async {
        stub.answers = [Self.sites, .success("{}")]
        await #expect(throws: Firebase.Error.failed("firebase.json has no site to deploy")) { try await deploy() }
    }

    /// The CLI says only the exit code of a project's script. The reason is in what the script printed.
    @Test func aFailedScriptSaysItsLastLines() async {
        var answer = StubFirebase.Answer.error("hosting predeploy error: Command terminated with non-zero exit code 2")
        let build = "> tsc\n\n" + (1...20).map { "\u{1B}[31mcart.ts(\($0),1)\u{1B}[0m: error TS2322\n" }.joined()
        answer.result.stdout = Data(build.utf8) + answer.result.stdout
        answer.result.stderr = "npm error code 2\r\n  \nnpm error command sh -c tsc\n"
        stub.answers = [Self.sites, answer]
        let words = ["hosting predeploy error: Command terminated with non-zero exit code 2"] + (1...20).map { "cart.ts(\($0),1): error TS2322" }
            + ["npm error code 2", "npm error command sh -c tsc"]
        await #expect(throws: Firebase.Error.failed(words.joined(separator: "\n"))) { try await deploy() }
    }

    /// The reason stands above a stack trace, which can be longer than what is shown. These are as Node.js 22, Ruby,
    /// Flutter and Deno print them. Of a tool that is one very long line, Node.js shows all of it.
    @Test(arguments: [
        ("""
         node:internal/modules/cjs/loader:1433
           throw err;
           ^

         Error: Cannot find module 'esbuild'
         Require stack:
         - /Sites/My Shop/build/bundle.js
         - /Sites/My Shop/build.js
             at Function._resolveFilename (node:internal/modules/cjs/loader:1430:15)
         \((1...9).map { "    at step\($0) (/Sites/My Shop/build/bundle.js:\($0):1)" }.joined(separator: "\n")) {
           code: 'MODULE_NOT_FOUND',
           requireStack: [
             '/Sites/My Shop/build/bundle.js',
             '/Sites/My Shop/build.js'
           ]
         }

         Node.js v22.22.3

         """, """
         node:internal/modules/cjs/loader:1433
           throw err;
           ^
         Error: Cannot find module 'esbuild'
         Require stack:
         - /Sites/My Shop/build/bundle.js
         - /Sites/My Shop/build.js
             at Function._resolveFilename (node:internal/modules/cjs/loader:1430:15)
           code: 'MODULE_NOT_FOUND',
           requireStack: [
             '/Sites/My Shop/build/bundle.js',
             '/Sites/My Shop/build.js'
           ]
         }
         Node.js v22.22.3
         """),
        ("build.rb:2:in `a': API_URL is not set (RuntimeError)\n" + (3...40).map { "\tfrom build.rb:\($0):in `a'\n" }.joined(),
         "build.rb:2:in `a': API_URL is not set (RuntimeError)\n\tfrom build.rb:3:in `a'"),
        ("""
         lib/main.dart:9:24:
         Error: Expected ';' after this.
         #0      RunResult.throwException (package:flutter_tools/src/base/process.dart:118:5)
         \((1...19).map { "#\($0)".padding(toLength: 8, withPad: " ", startingAt: 0) + "run (package:flutter_tools/runner.dart:98:11)\n<asynchronous suspension>" }.joined(separator: "\n"))

         Error: Failed to compile application for the Web.
         """, """
         lib/main.dart:9:24:
         Error: Expected ';' after this.
         #0      RunResult.throwException (package:flutter_tools/src/base/process.dart:118:5)
         Error: Failed to compile application for the Web.
         """),
        ("error: Module not found \"file:///Sites/cart.ts\".\n    at file:///Sites/build.ts:1:19\n",
         "error: Module not found \"file:///Sites/cart.ts\".\n    at file:///Sites/build.ts:1:19"),
        ("\(String(repeating: "x", count: 501))\n\(String(repeating: "y", count: 500))\nError: API_URL is not set\n",
         "\(String(repeating: "x", count: 500))…\n\(String(repeating: "y", count: 500))\nError: API_URL is not set"),
    ])
    func neitherAStackTraceNorALongLineHidesTheReason(printed: String, shown: String) async {
        var answer = StubFirebase.Answer.error("hosting predeploy error: Command terminated with non-zero exit code 1")
        answer.result.stderr = printed
        stub.answers = [Self.sites, answer]
        await #expect(throws: Firebase.Error.failed("hosting predeploy error: Command terminated with non-zero exit code 1\n\(shown)")) { try await deploy() }
    }

    /// No typed call deploys to the live channel, but `run` can.
    @Test func aFailedScriptOfADeployInWordsSaysItsLastLinesToo() async {
        var answer = StubFirebase.Answer.text("""
            Running command: npm run build
            Error: a line of the script

            Error: hosting predeploy error: Command terminated with non-zero exit code 2

            """, exitCode: 1)
        answer.result.stderr = "npm error code 2\n"
        stub.answers = [answer]
        await #expect(throws: Firebase.Error.failed("""
            hosting predeploy error: Command terminated with non-zero exit code 2
            Running command: npm run build
            Error: a line of the script
            npm error code 2
            """)) { try await stub.cli.run(["deploy", Self.config], project: "my-app") }
        #expect(stub.arguments == [["deploy", Self.config, "--project=my-app"]])
    }

    @Test(arguments: [
        ("hosting[shop] postdeploy error: Command terminated with signal SIGKILL", "Killed\n",
         .failed("hosting[shop] postdeploy error: Command terminated with signal SIGKILL\nKilled")),
        ("hosting predeploy error: Command terminated with non-zero exit code 1", "\n",
         .failed("hosting predeploy error: Command terminated with non-zero exit code 1")),
        // The words of a script never make it another error.
        ("functions predeploy error: Command terminated with non-zero exit code 1", "HTTP Error: 401\n",
         .failed("functions predeploy error: Command terminated with non-zero exit code 1\nHTTP Error: 401")),
        ("Request to https://firebasehosting.googleapis.com/x had HTTP Error: 403, No permission", "> tsc\n", .failed("No permission (HTTP 403)")),
    ] as [(String, String, Firebase.Error)])
    func onlyAFailedScriptAddsWhatWasPrinted(words: String, printed: String, expected: Firebase.Error) async {
        var answer = StubFirebase.Answer.error(words)
        answer.result.stderr = printed
        stub.answers = [Self.sites, answer]
        await #expect(throws: expected) { try await deploy() }
    }
}
