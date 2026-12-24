import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct CancellingTests {
    @Test(arguments: [
        "account.isAuthenticated", "account.currentAccount", "account.startLogIn", "account.finishLogIn", "account.logOut", "projects.list",
        "apps.list", "apps.sdkConfig", "hosting.sites", "hosting.channels", "hosting.deployPreview", "hosting.deleteChannel",
        "functions.list", "functions.logs", "appDistribution.distribute", "appDistribution.testers", "appDistribution.groups",
        "crashlytics.issue", "crashlytics.setState", "crashlytics.reports", "crashlytics.report",
        "crashlytics.events(ofIssue:)", "crashlytics.events", "crashlytics.notes", "crashlytics.addNote", "crashlytics.deleteNote",
        "crashlytics.uploadSymbols",
    ])
    func aCancelledTaskThrowsCancelledAndLeavesNoFolder(call: String) async {
        let stub = StubFirebase()
        stub.answer = { throw CancellationError() }
        let firebase = stub.firebase
        await #expect(throws: Firebase.Error.cancelled) {
            switch call {
            case "account.isAuthenticated": _ = try await firebase.account.isAuthenticated()
            case "account.currentAccount": _ = try await firebase.account.currentAccount()
            case "account.startLogIn": _ = try await firebase.account.startLogIn()
            case "account.finishLogIn": try await firebase.account.finishLogIn(code: "4/0AbC")
            case "account.logOut": try await firebase.account.logOut()
            case "projects.list": _ = try await firebase.projects.list()
            case "apps.list": _ = try await firebase.apps.list(in: "my-app")
            case "apps.sdkConfig": _ = try await firebase.apps.sdkConfig(for: "1:1:ios:a")
            case "hosting.sites": _ = try await firebase.hosting.sites(in: "my-app")
            case "hosting.channels": _ = try await firebase.hosting.channels(of: "my-blog", in: "my-app")
            case "hosting.deployPreview": _ = try await firebase.hosting.deployPreview(from: URL(filePath: "/Sites/Shop"), to: "pr-7", in: "my-app")
            case "hosting.deleteChannel": try await firebase.hosting.deleteChannel("pr-7", of: "my-blog", in: "my-app")
            case "functions.list": _ = try await firebase.functions.list(in: "my-app")
            case "functions.logs": _ = try await firebase.functions.logs(in: "my-app")
            case "appDistribution.distribute":
                let build = URL(filePath: "/Builds/Shop.ipa")
                try await firebase.appDistribution.distribute(build, to: Crash.app, releaseNotes: "Faster", testers: [])
            case "appDistribution.testers": _ = try await firebase.appDistribution.testers(in: "my-app")
            case "appDistribution.groups": _ = try await firebase.appDistribution.groups(in: "my-app")
            case "crashlytics.issue": _ = try await firebase.crashlytics.issue("a1", for: Crash.app)
            case "crashlytics.setState": try await firebase.crashlytics.setState(.closed, ofIssue: "a1", for: Crash.app)
            case "crashlytics.reports": _ = try await firebase.crashlytics.reports(for: Crash.app)
            case "crashlytics.report": _ = try await firebase.crashlytics.report(.topIssues, for: Crash.app)
            case "crashlytics.events(ofIssue:)": _ = try await firebase.crashlytics.events(ofIssue: "a1", for: Crash.app)
            case "crashlytics.events": _ = try await firebase.crashlytics.events(["e1"], for: Crash.app)
            case "crashlytics.notes": _ = try await firebase.crashlytics.notes(onIssue: "a1", for: Crash.app)
            case "crashlytics.addNote": try await firebase.crashlytics.addNote("Fixed", toIssue: "a1", for: Crash.app)
            case "crashlytics.deleteNote": try await firebase.crashlytics.deleteNote("n1", fromIssue: "a1", for: Crash.app)
            case "crashlytics.uploadSymbols":
                let dSYM = URL(filePath: "/Builds/App.app.dSYM")
                try await firebase.crashlytics.uploadSymbols([dSYM], for: Crash.app, platform: .iOS, tool: URL(filePath: "/usr/bin/true"))
            default: Issue.record("no such call: \(call)")
            }
        }
        #expect(stub.calls.count == 1)
        #expect(stub.calls.allSatisfy { !FileManager.default.fileExists(atPath: $0.command.folder.path) })
    }

    /// With a program that runs, not a stub.
    @Test func aCancelStopsTheProgramAndLeavesNoFolder() async throws {
        let folder = try TemporaryFolder()
        let program = try folder.addScript("firebase", """
            #!/bin/sh
            pwd > "\(folder.url.path)/work"
            echo $$ > "\(folder.url.path)/pid"
            exec sleep 20
            """)
        let cli = FirebaseCLI(runner: ProcessRunner(), locate: { program })
        let task = Task { try await cli.run(["login:list"]) }
        let process = try #require(try await folder.processID())
        task.cancel()
        await #expect(throws: Firebase.Error.cancelled) { try await task.value }
        #expect(kill(process, 0) != 0)
        let work = try #require(folder.text(of: "work")?.split(separator: "\n").first)
        #expect(!FileManager.default.fileExists(atPath: String(work)))
    }
}
