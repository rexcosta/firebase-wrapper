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

/// Keeps what it is asked for, in words.
private actor FakeHosting: Firebase.HostingClient {
    private(set) var deploys: [String] = []

    func sites(in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.Site] { [] }
    func channels(of site: Firebase.Site.ID, in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.Channel] { [] }
    func deployPreview(
        from folder: URL, to channel: Firebase.Channel.ID, in project: Firebase.Project.ID, targets: [String], expiresIn: TimeInterval?
    ) async throws(Firebase.Error) -> [Firebase.Preview] {
        deploys.append("\(channel) \(targets) \(expiresIn.map { "\($0)" } ?? "nil")")
        return []
    }
    func deleteChannel(
        _ channel: Firebase.Channel.ID, of site: Firebase.Site.ID, in project: Firebase.Project.ID
    ) async throws(Firebase.Error) {}
}

private actor FakeFunctions: Firebase.FunctionsClient {
    private(set) var logs: [String] = []

    func list(in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.Function] { [] }
    func logs(in project: Firebase.Project.ID, functions: [String], limit: Int) async throws(Firebase.Error) -> [Firebase.LogLine] {
        logs.append("\(functions) \(limit)")
        return []
    }
}

private actor FakeAppDistribution: Firebase.AppDistributionClient {
    private(set) var asked: [String] = []
    let release: Firebase.Release

    init(release: Firebase.Release) { self.release = release }

    func distribute(
        _ file: URL, to app: Firebase.AppID, releaseNotes: String?, testers: [String], groups: [Firebase.TesterGroup.ID]
    ) async throws(Firebase.Error) -> Firebase.Release {
        asked.append("\(releaseNotes ?? "nil") \(testers) \(groups)")
        return release
    }
    func testers(in project: Firebase.Project.ID, group: Firebase.TesterGroup.ID?) async throws(Firebase.Error) -> [Firebase.Tester] {
        asked.append("testers \(group ?? "nil")")
        return []
    }
    func groups(in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.TesterGroup] { [] }
}

/// Keeps the limits and the filters that it gets.
private actor FakeCrashlytics: Firebase.CrashlyticsClient {
    private(set) var limits: [Int] = []
    private(set) var filters: [Firebase.CrashFilter] = []

    func reports(for app: Firebase.AppID) async throws(Firebase.Error) -> [Firebase.CrashReport.Info] { [] }
    func report(
        _ name: Firebase.CrashReport.Name, for app: Firebase.AppID, issue: Firebase.CrashIssue.ID?, filter: Firebase.CrashFilter, limit: Int
    ) async throws(Firebase.Error) -> Firebase.CrashReport {
        limits.append(limit)
        filters.append(filter)
        return Firebase.CrashReport(name: name, rows: [], totalRows: nil)
    }
    func issue(_ issue: Firebase.CrashIssue.ID, for app: Firebase.AppID) async throws(Firebase.Error) -> Firebase.CrashIssue {
        throw .notFound
    }
    func setState(
        _ state: Firebase.CrashIssue.State, ofIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID
    ) async throws(Firebase.Error) {}
    func events(
        ofIssue issue: Firebase.CrashIssue.ID, variant: Firebase.CrashIssue.Variant.ID?, for app: Firebase.AppID,
        filter: Firebase.CrashFilter, limit: Int
    ) async throws(Firebase.Error) -> [Firebase.CrashEvent] {
        limits.append(limit)
        filters.append(filter)
        return []
    }
    func events(_ events: [Firebase.CrashEvent.ID], for app: Firebase.AppID) async throws(Firebase.Error) -> [Firebase.CrashEvent] { [] }
    func notes(
        onIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID, limit: Int
    ) async throws(Firebase.Error) -> [Firebase.CrashNote] {
        limits.append(limit)
        return []
    }
    func addNote(
        _ text: String, toIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID
    ) async throws(Firebase.Error) -> Firebase.CrashNote {
        Firebase.CrashNote(id: "n1", author: nil, body: text, createdAt: .now)
    }
    func deleteNote(
        _ note: Firebase.CrashNote.ID, fromIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID
    ) async throws(Firebase.Error) {}
    func uploadSymbols(
        _ dSYMs: [URL], for app: Firebase.AppID, platform: Firebase.ApplePlatform, tool: URL
    ) async throws(Firebase.Error) {}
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

    @Test func anAppCanMakeEveryModelOfTheOtherAreas() throws {
        let url = try #require(URL(string: "https://my-shop.web.app"))
        #expect(Firebase.Site(id: "my-shop", url: url, app: app.id).app == "1:42:web:99ff")
        #expect(Firebase.Channel(id: "live", url: url, releasedAt: .now, expiresAt: nil).id == "live")
        #expect(Firebase.Preview(site: "my-shop", target: nil, url: url, expiresAt: .now).site == "my-shop")
        let function = Firebase.Function(
            name: "pay", region: "us-central1", generation: .second, trigger: .https, runtime: "nodejs22", memory: 256, url: url
        )
        #expect(function.id == "us-central1/pay")
        #expect(Firebase.LogLine(date: .now, severity: .error, function: function.name, message: "No card").severity == .error)
        #expect(Firebase.Tester(email: "ann@example.com", name: nil, groups: ["qa-team"], lastActivityAt: nil).id == "ann@example.com")
        #expect(Firebase.TesterGroup(id: "qa-team", name: "QA team", testerCount: 3, releaseCount: 12, inviteLinkCount: 1).id == "qa-team")
    }

    @Test func theShorterCallsOfTheOtherAreasReachAFake() async throws {
        let url = try #require(URL(string: "https://example.com"))
        let release = Firebase.Release(
            version: "1.2.0", build: "345", notes: nil, createdAt: .now, consoleURL: url, testingURL: url, downloadURL: url
        )
        let (fakeHosting, fakeFunctions, fakeDistribution) = (FakeHosting(), FakeFunctions(), FakeAppDistribution(release: release))
        let hosting: any Firebase.HostingClient = fakeHosting
        let functions: any Firebase.FunctionsClient = fakeFunctions
        let appDistribution: any Firebase.AppDistributionClient = fakeDistribution

        #expect(try await hosting.deployPreview(from: URL(filePath: "/Sites/Shop"), to: "pr-7", in: "my-app").isEmpty)
        #expect(await fakeHosting.deploys == ["pr-7 [] nil"])
        #expect(try await functions.logs(in: "my-app").isEmpty)
        #expect(try await functions.logs(in: "my-app", functions: ["pay"]).isEmpty)
        #expect(await fakeFunctions.logs == ["[] 30", #"["pay"] 30"#])

        let build = URL(filePath: "/Builds/Shop.ipa")
        #expect(try await appDistribution.distribute(build, to: app.id, releaseNotes: "Faster", testers: ["ann@example.com"]) == release)
        // An app that doesn't need the release can leave it.
        try await appDistribution.distribute(build, to: app.id, releaseNotes: nil, groups: ["qa-team"])
        #expect(try await appDistribution.testers(in: "my-app").isEmpty)
        #expect(await fakeDistribution.asked == [#"Faster ["ann@example.com"] []"#, #"nil [] ["qa-team"]"#, "testers nil"])
    }

    @Test func anAppCanMakeEveryCrashlyticsModel() {
        let version = Firebase.AppVersion(displayName: "2.4.0 (240)", version: "2.4.0", build: "240")
        let device = Firebase.Device(displayName: "Apple (iPhone16,2)", marketingName: "iPhone 15 Pro Max", browser: nil)
        let system = Firebase.OperatingSystem(displayName: "iOS (19.2)", name: "iOS", version: "19.2", deviceType: "mobile")
        let variant = Firebase.CrashIssue.Variant(id: "v1", sampleEvent: "e1")
        let issue = Firebase.CrashIssue(
            id: "a1", title: "Cart.swift", subtitle: "Cart.total()", kind: .crash, state: .open, signals: [.fresh],
            firstVersion: "2.3.0 (230)", lastVersion: "2.4.0 (240)", firstSeenAt: .now, lastSeenAt: .now, sampleEvent: "e1",
            variants: [variant], url: nil
        )
        let counts = Firebase.CrashReport.Counts(
            events: 3, affectedUsers: 2, affectedSessions: nil, totalUsers: 500, totalSessions: nil, crashFreeUsers: 99.6,
            crashFreeSessions: nil
        )
        let row = Firebase.CrashReport.Row(subject: .issue(issue), counts: counts, rows: [])
        let info = Firebase.CrashReport.Info(id: .topIssues, title: "Top issues", usage: nil)
        #expect(Firebase.CrashReport(name: info.id, rows: [row], totalRows: 1).rows.first?.subject == .issue(issue))

        let frame = Firebase.CrashEvent.Frame(symbol: "Cart.total()", file: "Cart.swift", line: 12, library: "Shop", isBlamed: true)
        let trace = Firebase.CrashEvent.StackTrace(
            source: .thread, name: "main", title: nil, subtitle: nil, message: nil, isCrashed: true, isBlamed: true, frames: [frame]
        )
        let usage = Firebase.CrashEvent.Usage(used: 1, free: 2)
        let event = Firebase.CrashEvent(
            id: "e1", date: .now, issue: issue.id, variant: variant.id, version: version, device: device, operatingSystem: system,
            memory: usage, storage: usage, user: nil, customKeys: ["env": "prod"],
            logs: [Firebase.CrashEvent.Log(date: .now, message: "Cart opened")],
            breadcrumbs: [Firebase.CrashEvent.Breadcrumb(date: .now, title: "screen_view", parameters: [:])], stackTraces: [trace],
            blamedFrame: frame
        )
        #expect(event.issue == "a1" && event.stackTraces.first?.frames == [frame])

        var filter = Firebase.CrashFilter(versions: ["2.4.0 (240)"])
        filter.kinds = [.crash]
        #expect(filter == Firebase.CrashFilter(versions: ["2.4.0 (240)"], kinds: [.crash]))
    }

    @Test func theShorterCrashlyticsCallsReachAFake() async throws {
        let fake = FakeCrashlytics()
        let crashlytics: any Firebase.CrashlyticsClient = fake
        let filter = Firebase.CrashFilter(versions: ["2.4.0 (240)"])
        #expect(try await crashlytics.report(.topIssues, for: app.id).name == .topIssues)
        #expect(try await crashlytics.report(.topVersions, for: app.id, filter: filter).rows.isEmpty)
        #expect(try await crashlytics.events(ofIssue: "a1", for: app.id).isEmpty)
        #expect(try await crashlytics.notes(onIssue: "a1", for: app.id).isEmpty)
        #expect(await fake.limits == [30, 30, 30, 30])
        #expect(await fake.filters == [Firebase.CrashFilter(), filter, Firebase.CrashFilter()])
        // An app that doesn't need the new note can leave it.
        try await crashlytics.addNote("Fixed", toIssue: "a1", for: app.id)
    }

    @Test func anAppCanRunFirebaseItsOwnWay() async throws {
        struct Runner: CommandRunner {
            func run(_ command: Command) async throws -> CommandResult {
                CommandResult(exitCode: 0, stdout: Data("{\n  \"status\": \"success\",\n  \"result\": [\"\(command.arguments[0])\"]\n}".utf8))
            }
        }
        let firebase = Firebase(cli: FirebaseCLI(runner: Runner(), locate: { "/bin/firebase" }))
        let answer: [String] = try await firebase.cli.json(["firestore:databases:list"], project: "my-app")
        #expect(answer == ["firestore:databases:list"])
    }
}
