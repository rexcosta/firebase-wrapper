import Foundation
import Testing
@testable import FirebaseWrapper

private typealias Row = Firebase.CrashReport.Row
private typealias Counts = Firebase.CrashReport.Counts

@Suite struct CrashReportsTests {
    private let stub = StubFirebase()
    private var crashlytics: any Firebase.CrashlyticsClient { stub.firebase.crashlytics }

    @Test func theReportsOfAnAppAreListed() async throws {
        stub.answers = [.success("""
            {"reports": [
              {"name": "projects/1/apps/1:1:ios:a/reports/topIssues", "displayName": "Top Issues", "usage": "Metrics grouped by issue."},
              {"name": "projects/1/apps/1:1:ios:a/reports/topMoons"}
            ]}
            """)]
        #expect(try await crashlytics.reports(for: Crash.app) == [
            Firebase.CrashReport.Info(id: .topIssues, title: "Top Issues", usage: "Metrics grouped by issue."),
            Firebase.CrashReport.Info(id: "topMoons", title: nil, usage: nil),
        ])
        #expect(stub.arguments == [["crashlytics:reports:list", Crash.option, "--json", "--debug"]])
    }

    /// Google sends whole numbers as text, and leaves out a 0.
    @Test func theCountsOfARowAreRead() async throws {
        stub.answers = [.success("""
            {"name": "projects/1/apps/1:1:ios:a/reports/appSummary", "totalSize": "25", "groups": [
              {"metrics": [{"startTime": "2026-12-01T00:00:00Z", "eventsCount": "120", "impactedUsersCount": 45, "impactedSessionsCount": "50",
                            "sessionsCount": "7", "totalUsersCount": "800", "totalSessionsCount": 900, "crashFreeUsersPercentage": 99.5,
                            "crashFreeSessionsPercentage": 100}, {"eventsCount": "1"}]},
              {"metrics": [{"sessionsCount": "7", "crashFreeUsersPercentage": "NaN", "crashFreeSessionsPercentage": "99.25"}]},
              {"metrics": []}
            ]}
            """)]
        #expect(try await crashlytics.report(.appSummary, for: Crash.app) == Firebase.CrashReport(name: .appSummary, rows: [
            Row(subject: nil, counts: Counts(
                events: 120, affectedUsers: 45, affectedSessions: 50, totalUsers: 800, totalSessions: 900, crashFreeUsers: 99.5, crashFreeSessions: 100
            ), rows: []),
            Row(subject: nil, counts: Counts(
                events: 0, affectedUsers: 0, affectedSessions: 7, totalUsers: nil, totalSessions: nil, crashFreeUsers: nil, crashFreeSessions: 99.25
            ), rows: []),
            Row(subject: nil, counts: nil, rows: []),
        ], totalRows: 25))
    }

    @Test(arguments: [
        (#""issue": {"id": "a1", "title": "A.swift"}"#, .issue(Firebase.CrashIssue(
            id: "a1", title: "A.swift", subtitle: nil, kind: nil, state: nil, signals: [], firstVersion: nil, lastVersion: nil, firstSeenAt: nil,
            lastSeenAt: nil, sampleEvent: nil, variants: [], url: nil
        ))),
        (#""variant": {"id": "v1", "sampleEvent": "projects/1/apps/a/events/e1"}"#, .variant(Firebase.CrashIssue.Variant(id: "v1", sampleEvent: "e1"))),
        (#""version": {"displayName": "1.2 (3)", "displayVersion": "1.2", "buildVersion": "3"}"#,
         .version(Firebase.AppVersion(displayName: "1.2 (3)", version: "1.2", build: "3"))),
        (#""version": {"displayVersion": "2.4.0"}"#, .version(Firebase.AppVersion(displayName: "2.4.0", version: "2.4.0", build: nil))),
        (#""device": {"model": "iPhone16,2", "displayName": "Apple (iPhone16,2)", "marketingName": "iPhone 15 Pro Max"}"#,
         .device(Firebase.Device(displayName: "Apple (iPhone16,2)", marketingName: "iPhone 15 Pro Max", browser: nil))),
        (#""operatingSystem": {"displayName": "iOS (19.2)", "os": "iOS", "displayVersion": "19.2"}"#,
         .operatingSystem(Firebase.OperatingSystem(displayName: "iOS (19.2)", name: "iOS", version: "19.2", deviceType: nil))),
        (#""operatingSystem": {"deviceType": "CATEGORY_TABLET"}"#,
         .operatingSystem(Firebase.OperatingSystem(displayName: nil, name: nil, version: nil, deviceType: "tablet"))),
        (#""operatingSystem": {"os": "iOS", "type": "IOS", "deviceType": "CATEGORY_UNSPECIFIED"}"#,
         .operatingSystem(Firebase.OperatingSystem(displayName: nil, name: "iOS", version: nil, deviceType: nil))),
        (#""browser": {"browser": "Chrome", "displayName": "Chrome (123)"}"#, .browser("Chrome (123)")),
        (#""browser": {"browser": "Safari"}"#, .browser("Safari")),
        (#""customAttribute": {"key": "env", "value": "prod"}"#, .customKey("env", value: "prod")),
        (#""operatingSystem": {"type": "iPadOS"}"#,
         .operatingSystem(Firebase.OperatingSystem(displayName: nil, name: "iPadOS", version: nil, deviceType: nil))),
        (#""webMetricsGroup": {"id": "all"}"#, .other("all")),
        (#""webMetricsGroup": {}"#, .other("webMetricsGroup")),
        (#""country": {"code": "SE"}"#, .other("country")),
        (#""device": {"displayName": "Apple (Mac16,1)"}, "operatingSystem": {"os": "macOS"}"#,
         .operatingSystem(Firebase.OperatingSystem(displayName: nil, name: "macOS", version: nil, deviceType: nil))),
    ] as [(String, Firebase.CrashReport.Subject)])
    func eachSubjectOfARowIsRead(json: String, subject: Firebase.CrashReport.Subject) async throws {
        stub.answers = [.success(#"{"groups": [{\#(json), "subgroups": [{\#(json)}]}]}"#)]
        #expect(try await crashlytics.report("topMoons", for: Crash.app) == Firebase.CrashReport(
            name: "topMoons", rows: [Row(subject: subject, counts: nil, rows: [Row(subject: subject, counts: nil, rows: [])])], totalRows: nil
        ))
    }

    @Test func aCountThatIsNoNumberCannotBeRead() async {
        stub.answers = [.success(#"{"groups": [{"metrics": [{"eventsCount": "many"}]}]}"#)]
        await #expect(throws: Crash.unreadable) { try await crashlytics.report(.topIssues, for: Crash.app) }
    }

    @Test func aReportWithoutRowsIsEmpty() async throws {
        stub.answers = [.success("{}")]
        #expect(try await crashlytics.report(.topIssues, for: Crash.app) == Firebase.CrashReport(name: .topIssues, rows: [], totalRows: nil))
    }

    @Test func aFilterGoesAsOptions() async throws {
        stub.answer = { .success("{}") }
        let everything = Firebase.CrashFilter(
            start: Crash.date + 0.9, end: Crash.date + 3600, versions: ["2.4.0 (240)", "2.4.0"], osNames: ["iOS (19.2)"],
            kinds: [.crash, .nonFatal, .anr, .other("HANG")], signals: [.early, .fresh, .regressed, .repetitive],
            deviceNames: ["Apple (iPhone16,2)", "Google (Pixel 8)"], formFactors: [.phone, .tablet, .desktop, .tv, .watch],
            browserNames: ["Chrome (123)"], customKeys: #"custom_keys.env = "prod""#
        )
        _ = try await crashlytics.report(.topVariants, for: Crash.app, issue: "a1", filter: everything, limit: 5)
        _ = try await crashlytics.report(.topIssues, for: Crash.app)
        #expect(stub.arguments == [
            [
                "crashlytics:reports:get", "topVariants", Crash.option, "--issue-id=a1", "--start-time=2026-12-01T09:30:00Z",
                "--end-time=2026-12-01T10:30:00Z", "--versions=2.4.0 (240),2.4.0", "--error-types=FATAL,NON_FATAL,ANR,HANG",
                "--signals=SIGNAL_EARLY,SIGNAL_FRESH,SIGNAL_REGRESSED,SIGNAL_REPETITIVE", "--os-names=iOS (19.2)",
                "--device-names=Apple (iPhone16,2),Google (Pixel 8)", "--device-form-factors=PHONE,TABLET,DESKTOP,TV,WATCH",
                "--browser-names=Chrome (123)", #"--filter=custom_keys.env = "prod""#, "--limit=5", "--json", "--debug",
            ],
            ["crashlytics:reports:get", "topIssues", Crash.option, "--limit=30", "--json", "--debug"],
        ])
    }

    /// `firebase` splits names at commas outside parentheses, and drops an empty one: the filter would count something else.
    @Test(arguments: ["", " ", "1.0, 2.0", "1.0 (1", "1.0)(1", "Apple (iPhone16,2), Google"])
    func aNameThatWouldNotArriveWholeIsRefusedAndNothingRuns(name: String) async {
        let filters = [
            Firebase.CrashFilter(versions: ["1.0 (1)", name]), Firebase.CrashFilter(osNames: [name]), Firebase.CrashFilter(kinds: [.other(name)]),
            Firebase.CrashFilter(signals: [.other(name)]), Firebase.CrashFilter(deviceNames: [name]), Firebase.CrashFilter(browserNames: [name]),
        ]
        for filter in filters {
            await #expect(throws: Firebase.Error.failed("\"\(name)\" can't be a name in a filter")) {
                try await crashlytics.report(.topIssues, for: Crash.app, filter: filter)
            }
        }
        #expect(stub.calls.isEmpty)
    }

    /// The CLI gives 100 rows at most, and refuses a limit of 0.
    @Test func aLimitGoesFromOneToAHundred() async throws {
        stub.answer = { .success("{}") }
        for limit in [1, 100, 101, .max] {
            _ = try await crashlytics.report(.topIssues, for: Crash.app, issue: nil, filter: Firebase.CrashFilter(), limit: limit)
        }
        #expect(stub.arguments.map { $0[3] } == ["--limit=1", "--limit=100", "--limit=100", "--limit=100"])
        for limit in [0, -1, .min] {
            let report = try await crashlytics.report(.topIssues, for: Crash.app, issue: nil, filter: Firebase.CrashFilter(), limit: limit)
            #expect(report == Firebase.CrashReport(name: .topIssues, rows: [], totalRows: nil))
        }
        #expect(stub.calls.count == 4)
    }

    @Test(arguments: WrongIDs.all)
    func aNameOrAnIDThatCannotExistIsNotFoundAndNothingRuns(id: String) async {
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.report(Firebase.CrashReport.Name(id), for: Crash.app) }
        await #expect(throws: Firebase.Error.notFound) {
            try await crashlytics.report(.topVariants, for: Crash.app, issue: id, filter: Firebase.CrashFilter(), limit: 30)
        }
        #expect(stub.calls.isEmpty)
    }
}
