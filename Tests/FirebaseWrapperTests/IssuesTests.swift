import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct IssuesTests {
    private let stub = StubFirebase()
    private var crashlytics: any Firebase.CrashlyticsClient { stub.firebase.crashlytics }

    @Test func everyValueOfAnIssueIsRead() async throws {
        stub.answers = [.fixture("issue")]
        #expect(try await crashlytics.issue("a1b2c3", for: Crash.app) == Firebase.CrashIssue(
            id: "a1b2c3", title: "ContentView.swift", subtitle: "ContentView.body.getter", kind: .crash, state: .open, signals: [.fresh],
            firstVersion: "1.0 (1)", lastVersion: "1.2.3 (456)", firstSeenAt: Crash.date, lastSeenAt: Crash.date + 0.5, sampleEvent: "e1_DNE",
            variants: [Firebase.CrashIssue.Variant(id: "v1", sampleEvent: "e2_DNE"), Firebase.CrashIssue.Variant(id: "v2", sampleEvent: nil)],
            url: URL(string: "https://console.firebase.google.com/project/my-app/crashlytics/app/ios:com.example.app/issues/a1b2c3")
        ))
        #expect(stub.arguments == [["crashlytics:issues:get", "a1b2c3", Crash.option, "--json", "--debug"]])
    }

    @Test func anIssueWithAlmostNothingIsRead() async throws {
        stub.answers = [.success("""
            {"name": "projects/1/apps/1:1:ios:a/issues/a1", "subtitle": "", "state": "STATE_UNSPECIFIED", "errorType": "ERROR_TYPE_UNSPECIFIED"}
            """)]
        #expect(try await crashlytics.issue("a1", for: Crash.app) == Firebase.CrashIssue(
            id: "a1", title: "", subtitle: nil, kind: nil, state: nil, signals: [], firstVersion: nil, lastVersion: nil, firstSeenAt: nil,
            lastSeenAt: nil, sampleEvent: nil, variants: [], url: nil
        ))
    }

    @Test(arguments: [
        ("NON_FATAL", "CLOSED", "SIGNAL_EARLY", Firebase.CrashIssue.Kind.nonFatal, Firebase.CrashIssue.State.closed, Firebase.CrashIssue.Signal.early),
        ("ANR", "MUTED", "SIGNAL_REGRESSED", .anr, .muted, .regressed),
        ("HANG", "ARCHIVED", "SIGNAL_REPETITIVE", .other("HANG"), .other("ARCHIVED"), .repetitive),
        ("FATAL", "OPEN", "SIGNAL_LOUD", .crash, .open, .other("SIGNAL_LOUD")),
    ])
    func eachOfGooglesNamesIsKnown(
        errorType: String, stateName: String, signalName: String, kind: Firebase.CrashIssue.Kind, state: Firebase.CrashIssue.State,
        signal: Firebase.CrashIssue.Signal
    ) async throws {
        stub.answers = [.success(#"{"id": "a1", "errorType": "\#(errorType)", "state": "\#(stateName)", "signals": [{"signal": "\#(signalName)"}]}"#), .success("{}")]
        let issue = try await crashlytics.issue("a1", for: Crash.app)
        #expect(issue.kind == kind && issue.state == state && issue.signals == [signal])
        try await crashlytics.setState(state, ofIssue: "a1", for: Crash.app)
        #expect(stub.arguments.last == ["crashlytics:issues:update", "a1", Crash.option, "--state=\(stateName)", "--json", "--debug"])
    }

    @Test(arguments: [#"{"title": "ContentView.swift"}"#, #"{"name": "projects/1/apps/1:1:ios:a/issues/"}"#])
    func anIssueWithoutAnIDCannotBeRead(issue: String) async {
        stub.answers = [.success(issue)]
        await #expect(throws: Crash.unreadable) { try await crashlytics.issue("a1", for: Crash.app) }
    }

    @Test func aMissingIssueIsNotFound() async {
        let words = "Request to https://firebasecrashlytics.googleapis.com/v1alpha/projects/1/apps/a/issues/a1 had HTTP Error: 404, Not found"
        stub.answer = { .error(words) }
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.issue("a1", for: Crash.app) }
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.setState(.closed, ofIssue: "a1", for: Crash.app) }
    }

    @Test(arguments: WrongIDs.all)
    func anIDThatCannotExistIsNotFoundAndNothingRuns(id: String) async {
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.issue(id, for: Crash.app) }
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.setState(.closed, ofIssue: id, for: Crash.app) }
        #expect(stub.calls.isEmpty)
    }
}
