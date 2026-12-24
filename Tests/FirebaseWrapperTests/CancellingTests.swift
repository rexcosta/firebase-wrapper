import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct CancellingTests {
    @Test(arguments: [
        "account.isAuthenticated", "account.currentAccount", "account.startLogIn", "account.finishLogIn", "account.logOut", "projects.list",
        "apps.list", "apps.sdkConfig",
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
