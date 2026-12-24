import Foundation
import Testing
@testable import FirebaseWrapper

private typealias Function = Firebase.Function
private typealias LogLine = Firebase.LogLine

@Suite struct FunctionsTests {
    private let stub = StubFirebase()
    private var functions: any Firebase.FunctionsClient { stub.firebase.functions }

    @Test func everyValueOfAFunctionIsRead() async throws {
        stub.answers = [.fixture("functions")]
        #expect(try await functions.list(in: "my-app") == [
            Function(
                name: "newOrder", region: "europe-west1", generation: .second, trigger: .event("google.cloud.firestore.document.v1.created"),
                runtime: "nodejs22", memory: 244, url: URL(string: "https://neworder-1a2b3c-ew.a.run.app")
            ),
            Function(
                name: "pay", region: "us-central1", generation: .first, trigger: .https, runtime: "nodejs20", memory: 256,
                url: URL(string: "https://us-central1-my-app.cloudfunctions.net/pay")
            ),
        ])
        #expect(stub.arguments == [["functions:list", "--project=my-app", "--json", "--debug"]])
        #expect(Function(name: "pay", region: "us-central1", generation: .first, trigger: .https, runtime: nil, memory: nil, url: nil).id == "us-central1/pay")
    }

    @Test(arguments: [
        (#""callableTrigger": {}"#, .callable), (#""scheduleTrigger": {"schedule": "every 5 minutes"}"#, .schedule),
        (#""taskQueueTrigger": {}"#, .taskQueue), (#""eventTrigger": {"retry": false}"#, .event("")),
        (#""blockingTrigger": {"eventType": "providers/cloud.auth/eventTypes/user.beforeSignIn"}"#,
         .blocking("providers/cloud.auth/eventTypes/user.beforeSignIn")),
        (#""blockingTrigger": {}"#, .blocking("")), (#""dataConnectGraphqlTrigger": {}"#, .other("dataConnectGraphql")),
    ] as [(String, Firebase.Function.Trigger)])
    func eachTriggerIsRead(json: String, trigger: Firebase.Function.Trigger) async throws {
        stub.answers = [.success(#"[{"id": "f", "region": "us-central1", "platform": "run", \#(json)}]"#)]
        #expect(try await functions.list(in: "my-app") == [
            Function(name: "f", region: "us-central1", generation: .other("run"), trigger: trigger, runtime: nil, memory: nil, url: nil),
        ])
    }

    @Test(arguments: [#"{"region": "us-central1", "httpsTrigger": {}}"#, #"{"id": "f", "region": "us-central1"}"#])
    func aFunctionWithoutItsNameOrItsTriggerCannotBeRead(function: String) async {
        stub.answers = [.success("[\(function)]")]
        await #expect(throws: Crash.unreadable) { try await functions.list(in: "my-app") }
    }

    /// The CLI's words leave out the reason, such as an API that is off because the project never had functions.
    @Test func aRefusedListSaysWhy() async {
        let refused = CLILog.debug("[functions] Request to https://cloudfunctions.googleapis.com/x had HTTP Error: 403, Cloud Functions API is disabled.")
        stub.answers = [.error("Failed to list functions for my-app", log: refused)]
        await #expect(throws: Firebase.Error.failed("Cloud Functions API is disabled. (HTTP 403)")) { try await functions.list(in: "my-app") }
    }

    @Test func theLinesOfTheLogAreRead() async throws {
        stub.answers = [.fixture("logs")]
        let date = Crash.date
        #expect(try await functions.logs(in: "my-app") == [
            LogLine(date: date + 0.5, severity: .error, function: "pay", message: "Error: no card\n    at pay (/workspace/index.js:7:9)"),
            LogLine(date: date, severity: .info, function: "neworder", message: "Order 7"),
            LogLine(date: date, severity: .warning, function: "neworder", message: #"{"items":[1,2.5,true,null,"a/b"],"message":7}"#),
            LogLine(date: date, severity: nil, function: "neworder", message: "GET 200 https://neworder-1a2b3c-ew.a.run.app/"),
            LogLine(date: date, severity: .notice, function: nil, message: #"{"methodName":"google.cloud.functions.v2.FunctionService.UpdateFunction"}"#),
            LogLine(date: date, severity: .other("LOUD"), function: nil, message: ""),
        ])
        #expect(stub.arguments == [["functions:log", "--lines=30", "--project=my-app", "--json", "--debug"]])
    }

    @Test(arguments: [
        ("DEBUG", .debug), ("INFO", .info), ("NOTICE", .notice), ("WARNING", .warning), ("ERROR", .error), ("CRITICAL", .critical),
        ("ALERT", .alert), ("EMERGENCY", .emergency), ("DEFAULT", nil),
    ] as [(String, Firebase.LogLine.Severity?)])
    func eachSeverityIsKnown(name: String, severity: Firebase.LogLine.Severity?) async throws {
        stub.answers = [.success(#"[{"timestamp": "2026-12-01T09:30:00Z", "severity": "\#(name)", "textPayload": "x"}]"#)]
        #expect(try await functions.logs(in: "my-app").map(\.severity) == [severity])
    }

    /// Google has the lines of a second-generation function under the name of its Cloud Run service.
    @Test func aFunctionIsFoundUnderBothOfItsNames() async throws {
        stub.answers = [.success("""
            [{"timestamp": "2026-12-01T09:30:00Z", "resource": {"labels": {"service_name": "new-order"}}, "textPayload": "2"},
             {"timestamp": "2026-12-01T09:30:00Z", "resource": {"labels": {"function_name": "New_Order"}}, "textPayload": "1"},
             {"timestamp": "2026-12-01T09:30:00Z", "resource": {"labels": {"function_name": "new-order"}}, "textPayload": "1"},
             {"timestamp": "2026-12-01T09:30:00Z", "resource": {"labels": {"service_name": "pay"}}, "textPayload": "0"}]
            """)]
        let lines = try await functions.logs(in: "my-app", functions: ["New_Order", "pay", "pay"], limit: 2000)
        #expect(lines.map(\.function) == ["New_Order", "New_Order", "new-order", "pay"])
        #expect(stub.arguments == [["functions:log", "--only=New_Order,new-order,pay", "--lines=1000", "--project=my-app", "--json", "--debug"]])
    }

    @Test func aLineWithoutADateCannotBeRead() async {
        stub.answers = [.success(#"[{"textPayload": "x"}]"#)]
        await #expect(throws: Crash.unreadable) { try await functions.logs(in: "my-app") }
    }

    @Test(arguments: [0, -1, .min])
    func noLinesRunNothing(limit: Int) async throws {
        #expect(try await functions.logs(in: "my-app", functions: [], limit: limit).isEmpty)
        #expect(stub.calls.isEmpty)
    }

    /// A blank name would be dropped, and then the lines of every function would come.
    @Test(arguments: WrongIDs.all)
    func aNameThatCannotExistIsNotFoundAndNothingRuns(name: String) async {
        await #expect(throws: Firebase.Error.notFound) { try await functions.logs(in: "my-app", functions: ["pay", name]) }
        #expect(stub.calls.isEmpty)
    }
}
