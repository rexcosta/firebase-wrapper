import Foundation
import Testing
@testable import FirebaseWrapper

private typealias Event = Firebase.CrashEvent

@Suite struct CrashEventsTests {
    private let stub = StubFirebase()
    private var crashlytics: any Firebase.CrashlyticsClient { stub.firebase.crashlytics }

    @Test func everyValueOfAnEventIsRead() async throws {
        stub.answers = [.fixture("events")]
        let blamed = Event.Frame(symbol: "ContentView.body.getter", file: "ContentView.swift", line: 42, library: "MyApp", isBlamed: true)
        #expect(try await crashlytics.events(ofIssue: "a1b2c3", for: Crash.app) == [
            Event(
                id: "e1_DNE", date: Crash.date, issue: "a1b2c3", variant: "v1",
                version: Firebase.AppVersion(displayName: "1.2.3 (456)", version: "1.2.3", build: "456"),
                device: Firebase.Device(displayName: "Apple (iPhone16,2)", marketingName: "iPhone 15 Pro Max", browser: nil),
                operatingSystem: Firebase.OperatingSystem(displayName: "iOS (19.2)", name: "iOS", version: "19.2", deviceType: "mobile"),
                memory: Event.Usage(used: 5_368_709_120, free: 1024), storage: Event.Usage(used: nil, free: 2048),
                user: "user-7", customKeys: ["env": "prod"],
                logs: [Event.Log(date: Crash.date, message: "Loading"), Event.Log(date: Crash.date, message: "")],
                breadcrumbs: [
                    Event.Breadcrumb(date: Crash.date, title: "screen_view", parameters: ["screen": "Home"]),
                    Event.Breadcrumb(date: Crash.date, title: "tap", parameters: [:]),
                ],
                stackTraces: [
                    Event.StackTrace(
                        source: .exception, name: "java.lang.IllegalStateException", title: nil, subtitle: nil, message: "boom",
                        isCrashed: false, isBlamed: false, frames: []
                    ),
                    Event.StackTrace(
                        source: .error, name: nil, title: "MyApp.LoadError", subtitle: "Code: 7", message: nil, isCrashed: false,
                        isBlamed: false, frames: []
                    ),
                    Event.StackTrace(
                        source: .thread, name: "main", title: "Crashed: com.apple.main-thread", subtitle: "EXC_BREAKPOINT", message: nil,
                        isCrashed: true, isBlamed: true,
                        frames: [blamed, Event.Frame(symbol: "start", file: nil, line: nil, library: "dyld", isBlamed: false)]
                    ),
                    Event.StackTrace(
                        source: .thread, name: nil, title: nil, subtitle: nil, message: nil, isCrashed: false, isBlamed: false, frames: []
                    ),
                ],
                blamedFrame: blamed
            ),
            Event(
                id: "e2_DNE", date: Crash.date, issue: nil, variant: nil, version: nil, device: nil, operatingSystem: nil, memory: nil,
                storage: nil, user: nil, customKeys: [:], logs: [], breadcrumbs: [], stackTraces: [], blamedFrame: nil
            ),
        ])
        #expect(stub.arguments == [["crashlytics:events:list", Crash.option, "--issue-id=a1b2c3", "--limit=30", "--json", "--debug"]])
    }

    @Test func aVariantAndAFilterNarrowTheEvents() async throws {
        stub.answers = [.success(#"{"events": []}"#)]
        let filter = Firebase.CrashFilter(kinds: [.crash], customKeys: "custom_keys.beta:*")
        #expect(try await crashlytics.events(ofIssue: "a1", variant: "v1", for: Crash.app, filter: filter, limit: 101).isEmpty)
        #expect(stub.arguments == [[
            "crashlytics:events:list", Crash.option, "--issue-id=a1", "--variant-id=v1", "--error-types=FATAL", "--filter=custom_keys.beta:*",
            "--limit=100", "--json", "--debug",
        ]])
        #expect(try await crashlytics.events(ofIssue: "a1", variant: nil, for: Crash.app, filter: filter, limit: 0).isEmpty)
        #expect(stub.calls.count == 1)
    }

    /// What `firebase` answers with these events, in this order.
    private func events(_ ids: String...) -> StubFirebase.Answer {
        .success(#"{"events": [\#(ids.map { #"{"eventId": "\#($0)", "eventTime": "2026-12-01T09:30:00Z"}"# }.joined(separator: ", "))]}"#)
    }

    /// `firebase` takes 100 IDs at most.
    @Test func manyEventsComeAHundredAtATime() async throws {
        stub.answers = [events("id1"), events("id101"), events("id201")]
        let ids = (1...201).map { "id\($0)" }
        #expect(try await crashlytics.events(ids, for: Crash.app).map(\.id) == ["id1", "id101", "id201"])
        #expect(stub.arguments.map(\.count) == [104, 104, 5])
        #expect(stub.arguments.last == ["crashlytics:events:get", "id201", Crash.option, "--json", "--debug"])
        #expect(stub.arguments.flatMap { $0.filter { $0.hasPrefix("id") } } == ids)
    }

    /// `firebase` passes on what Google sends: the order can differ, an event can be missing, and one can have another ID.
    @Test func eventsHaveTheOrderOfTheirIDs() async throws {
        stub.answers = [events("e3", "other", "e2", "e1")]
        let ids = ["e1", "projects/1234567890/apps/\(Crash.app)/events/e2?sessionEventKey=x%2Fy", "gone", "e3", "e1"]
        #expect(try await crashlytics.events(ids, for: Crash.app).map(\.id) == ["e1", "e2", "e3", "other"])
    }

    @Test func theBrowserOfAWebAppsEventIsRead() async throws {
        stub.answers = [.success("""
            {"events": [{"eventId": "e1", "eventTime": "2026-12-01T09:30:00Z", "device": {"browser": {"displayName": "Chrome (123)"}}}]}
            """)]
        #expect(try await crashlytics.events(["e1"], for: Crash.webApp).map(\.device?.browser) == ["Chrome (123)"])
    }

    @Test(arguments: [#"{"eventTime": "2026-12-01T09:30:00Z"}"#, #"{"eventId": "e1"}"#])
    func anEventWithoutItsIDOrItsDateCannotBeRead(event: String) async {
        stub.answers = [.success(#"{"events": [\#(event)]}"#)]
        await #expect(throws: Crash.unreadable) { try await crashlytics.events(["e1"], for: Crash.app) }
    }

    @Test func noEventsRunNothing() async throws {
        #expect(try await crashlytics.events([], for: Crash.app).isEmpty)
        #expect(stub.calls.isEmpty)
    }

    @Test(arguments: WrongIDs.all)
    func anIDThatCannotExistIsNotFoundAndNothingRuns(id: String) async {
        let filter = Firebase.CrashFilter()
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.events(ofIssue: id, for: Crash.app) }
        await #expect(throws: Firebase.Error.notFound) {
            try await crashlytics.events(ofIssue: "a1", variant: id, for: Crash.app, filter: filter, limit: 30)
        }
        #expect(stub.calls.isEmpty)
    }

    /// An event can also have its whole name here, with "/" and "?": `firebase` puts it into no address.
    @Test(arguments: WrongIDs.names)
    func anEventThatCannotExistIsNotFoundAndNothingRuns(id: String) async {
        await #expect(throws: Firebase.Error.notFound) {
            try await crashlytics.events(Array(repeating: "e1", count: 100) + [id], for: Crash.app)
        }
        #expect(stub.calls.isEmpty)
    }
}
