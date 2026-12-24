import FirebaseWrapper
import Foundation
import Testing

/// An app's own stand-ins, as its tests would write them.
private struct FakeAccount: Firebase.AccountClient {
    var isInstalled: Bool { true }
    func isAuthenticated() async throws(Firebase.Error) -> Bool { false }
    func currentAccount() async throws(Firebase.Error) -> String? { nil }
    func startLogIn() async throws(Firebase.Error) -> Firebase.LoginSession { throw .timedOut }
    func finishLogIn(code: String) async throws(Firebase.Error) {}
    func logOut() async throws(Firebase.Error) {}
}

private struct FakeProjects: Firebase.ProjectsClient {
    var projects: [Firebase.Project]
    func list() async throws(Firebase.Error) -> [Firebase.Project] { projects }
}

private struct FakeApps: Firebase.AppsClient {
    var apps: [Firebase.App]
    func list(in project: Firebase.Project.ID, platform: Firebase.Platform?) async throws(Firebase.Error) -> [Firebase.App] {
        apps.filter { platform == nil || $0.id.platform == platform }
    }
    func sdkConfig(for app: Firebase.AppID) async throws(Firebase.Error) -> Firebase.SDKConfig { throw .notFound }
}

/// Uses the package as another project would: through its public API, from the main actor.
@MainActor @Suite struct MainActorUseTests {
    private let app = Firebase.App(id: "1:42:web:99ff", name: "Site", bundleID: nil)

    @Test func anAppCanMakeEveryModel() throws {
        let url = try #require(URL(string: "https://auth.firebase.tools/login"))
        #expect(Firebase.LoginSession(id: "5D3AB", url: url).id == "5D3AB")
        #expect(Firebase.Project(id: "my-app", number: "42", name: nil, defaultSite: nil).number == "42")
        #expect(Firebase.SDKConfig(fileName: "a.json", contents: "{}").contents == "{}")
        #expect(app.id.projectNumber == "42" && app.id.platform == .web)
        var settings = Firebase.Settings.defaults
        settings.timeout = 5
        #expect(settings == Firebase.Settings(timeout: 5))
    }

    @Test func anAppCanStandInForEachClient() async throws {
        let account: any Firebase.AccountClient = FakeAccount()
        let projects: any Firebase.ProjectsClient = FakeProjects(projects: [])
        let apps: any Firebase.AppsClient = FakeApps(apps: [app])
        #expect(try await account.currentAccount() == nil)
        #expect(try await projects.list().isEmpty)
        #expect(try await apps.list(in: "my-app") == [app])
        #expect(try await apps.list(in: "my-app", platform: .apple).isEmpty)
        await #expect(throws: Firebase.Error.notFound) { try await apps.sdkConfig(for: "1:42:web:99ff") }
    }

    @Test func anAppCanRunFirebaseItsOwnWay() async throws {
        struct Runner: CommandRunner {
            func run(_ command: Command) async throws -> CommandResult {
                CommandResult(exitCode: 0, stdout: Data("{\n  \"status\": \"success\",\n  \"result\": [\"\(command.arguments[0])\"]\n}".utf8))
            }
        }
        let firebase = Firebase(cli: FirebaseCLI(runner: Runner(), locate: { "/bin/firebase" }))
        let answer: [String] = try await firebase.cli.json(["functions:list"], project: "my-app")
        #expect(answer == ["functions:list"])
    }
}
