import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct AppDistributionTests {
    private let stub = StubFirebase()
    private var appDistribution: any Firebase.AppDistributionClient { stub.firebase.appDistribution }
    private let build = URL(filePath: "/Builds/My App.ipa")
    private static let api = "https://firebaseappdistribution.googleapis.com/v1/projects/1234567890/apps/1:1234567890:ios:321abc456def7890"
    private static let upload = api.replacing(".com/v1/", with: ".com/upload/v1/") + "/releases:upload"
    private let release = StubFirebase.Answer.success("""
        {"name": "projects/1234567890/apps/1:1234567890:ios:321abc456def7890/releases/2h3j", "releaseNotes": {"text": "Faster."},
         "displayVersion": "1.2.0", "buildVersion": "345", "createTime": "2026-12-01T09:30:00.123456Z",
         "firebaseConsoleUri": "https://console.firebase.google.com/project/my-app/appdistribution/app/ios:com.example.app/releases/2h3j",
         "testingUri": "https://appdistribution.firebase.google.com/testerapps/1:1234567890:ios:321abc456def7890/releases/2h3j",
         "binaryDownloadUri": "https://firebaseappdistribution.googleapis.com/app-binary-downloads/x.ipa?token=y"}
        """)

    @Test func aBuildIsSentToTestersAndGroups() async throws {
        stub.answers = [release]
        let notes = "-Faster \"start\"\n\\n is two characters, é"
        let sent = try await appDistribution.distribute(
            build, to: Crash.app, releaseNotes: notes, testers: ["ann@example.com", "b+c%d@example.com"], groups: ["qa-team"]
        )
        #expect(sent.version == "1.2.0" && sent.build == "345" && sent.notes == "Faster.")
        #expect(sent.createdAt == Crash.date + 0.123456)
        #expect(sent.consoleURL.lastPathComponent == "2h3j" && sent.testingURL.host() == "appdistribution.firebase.google.com")
        #expect(sent.downloadURL.query() == "token=y")
        #expect(stub.arguments == [[
            "appdistribution:distribute", "/Builds/My App.ipa", Crash.option, "--release-notes-file=release-notes.txt",
            "--testers=ann@example.com,b+c%d@example.com", "--groups=qa-team", "--json", "--debug",
        ]])
        #expect(stub.calls.first?.files["release-notes.txt"] == notes)
        #expect(stub.calls.map(\.command.timeout) == [30 * 60])
    }

    @Test(arguments: [nil, ""])
    func aBuildCanBeUploadedOnly(notes: String?) async throws {
        stub.answers = [release]
        // A path that isn't given in full starts at the app's current folder, not at the command's own.
        try await appDistribution.distribute(URL(filePath: "My App.ipa"), to: Crash.app, releaseNotes: notes, testers: [])
        let path = "\(FileManager.default.currentDirectoryPath)/My App.ipa"
        #expect(stub.arguments == [["appdistribution:distribute", path, Crash.option, "--json", "--debug"]])
        #expect(stub.calls.first?.files.keys.sorted() == ["firebase.json"])
    }

    /// The CLI uploads the build, waits until Google has read it, asks about an .aab again, saves the notes, then sends it.
    @Test(arguments: [
        ("Failed to upload release. Failed to make request to \(api)/releases/-/operations/9f8e", "", "Firebase can't be reached"),
        ("Failed to upload release. Request to \(api)/releases/-/operations/9f8e had HTTP Error: 502, Unknown Error", "",
         "Google refused the request (HTTP 502)"),
        ("Failed to upload release. Task index 0 failed: timed out after 300000ms.", "", "Firebase took too long to answer"),
        ("Failed to make request to \(api)/aabInfo", "", "Firebase can't be reached"),
        ("Request to \(api)/aabInfo had HTTP Error: 503, Try again", "", "Try again (HTTP 503)"),
        ("failed to distribute to testers/groups: invalid testers", "", "invalid testers"),
        ("failed to update release notes with Request to https://firebaseappdistribution.googleapis.com/v1/x had HTTP Error: 403, No permission", "",
         "No permission (HTTP 403)"),
        ("failed to distribute to testers/groups: Your credentials are no longer valid. Please run firebase login --reauth",
         CLILog.noAnswer("https://www.googleapis.com/oauth2/v3/token", "TypeError: fetch failed"), "Firebase can't be reached"),
    ])
    func aFailureAfterTheUploadSaysThatTheBuildIsThere(words: String, log: String, reason: String) async {
        stub.answers = [.error(words, log: log)]
        await #expect(throws: Firebase.Error.failed("The build was uploaded, but not sent: \(reason)")) {
            try await appDistribution.distribute(build, to: Crash.app, releaseNotes: "Faster", testers: ["ann@example.com"])
        }
    }

    /// Then the build isn't there. "Failed to upload release" can also have Google's words about the build itself.
    @Test(arguments: [
        ("failed to determine AAB info. Failed to make request to \(api)/aabInfo", "Firebase can't be reached"),
        ("failed to determine AAB info. Request to \(api)/aabInfo had HTTP Error: 403, No permission", "No permission (HTTP 403)"),
        ("Failed to upload release. Failed to make request to \(upload)", "Firebase can't be reached"),
        ("Failed to upload release. Request to \(upload) had HTTP Error: 400, Not an app", "Not an app (HTTP 400)"),
        ("Failed to upload release. The bundle ID is wrong in projects/1/operations/9f8e", "Failed to upload release. The bundle ID is wrong in projects/1/operations/9f8e"),
    ])
    func aFailureBeforeTheBuildIsThereSaysOnlyItsReason(words: String, reason: String) async {
        stub.answers = [.error(words)]
        await #expect(throws: Firebase.Error.failed(reason)) {
            try await appDistribution.distribute(build, to: Crash.app, releaseNotes: "Faster", testers: ["ann@example.com"])
        }
    }

    @Test func whatCannotBeSentRunsNothing() async throws {
        let page = try #require(URL(string: "https://example.com/App.ipa"))
        await #expect(throws: Firebase.Error.failed("The build has to be a file on this Mac")) {
            try await appDistribution.distribute(page, to: Crash.app, releaseNotes: nil, testers: [])
        }
        for email in WrongIDs.names {
            await #expect(throws: Firebase.Error.failed("\"\(email)\" can't be the email of a tester")) {
                try await appDistribution.distribute(build, to: Crash.app, releaseNotes: nil, testers: ["ann@example.com", email])
            }
        }
        for alias in WrongIDs.all {
            await #expect(throws: Firebase.Error.notFound) {
                try await appDistribution.distribute(build, to: Crash.app, releaseNotes: nil, groups: ["qa-team", alias])
            }
        }
        #expect(stub.calls.isEmpty)
    }

    @Test func theTestersOfAProjectAreRead() async throws {
        stub.answers = [.success("""
            {"testers": [
              {"name": "projects/1234567890/testers/ann@example.com", "displayName": "Ann",
               "groups": ["projects/1234567890/groups/qa-team", "projects/1234567890/groups/beta"], "lastActivityTime": "2026-12-01T09:30:00.000Z"},
              {"name": "projects/1234567890/testers/b+c%d@example.com", "lastActivityTime": null}
            ]}
            """), .success("{}")]
        #expect(try await appDistribution.testers(in: "my-app") == [
            Firebase.Tester(email: "ann@example.com", name: "Ann", groups: ["qa-team", "beta"], lastActivityAt: Crash.date),
            Firebase.Tester(email: "b+c%d@example.com", name: nil, groups: [], lastActivityAt: nil),
        ])
        #expect(try await appDistribution.testers(in: "my-app", group: "qa-team").isEmpty)
        #expect(stub.arguments == [
            ["appdistribution:testers:list", "--project=my-app", "--json", "--debug"],
            ["appdistribution:testers:list", "qa-team", "--project=my-app", "--json", "--debug"],
        ])
    }

    @Test func theGroupsOfAProjectAreRead() async throws {
        stub.answers = [.success("""
            {"groups": [
              {"name": "projects/1234567890/groups/qa-team", "displayName": "QA team", "testerCount": 3, "releaseCount": "12", "inviteLinkCount": 1},
              {"name": "projects/1234567890/groups/empty"}
            ]}
            """), .success("{}")]
        #expect(try await appDistribution.groups(in: "my-app") == [
            Firebase.TesterGroup(id: "qa-team", name: "QA team", testerCount: 3, releaseCount: 12, inviteLinkCount: 1),
            Firebase.TesterGroup(id: "empty", name: "", testerCount: 0, releaseCount: 0, inviteLinkCount: 0),
        ])
        #expect(try await appDistribution.groups(in: "my-app").isEmpty)
        #expect(stub.arguments == Array(repeating: ["appdistribution:groups:list", "--project=my-app", "--json", "--debug"], count: 2))
    }

    /// "*" would mean every group, and an empty one every tester.
    @Test(arguments: WrongIDs.all)
    func aGroupThatCannotExistIsNotFoundAndNothingRuns(group: String) async {
        await #expect(throws: Firebase.Error.notFound) { try await appDistribution.testers(in: "my-app", group: group) }
        #expect(stub.calls.isEmpty)
    }

    /// The CLI says only "Failed to list testers."
    @Test func aRefusedListSaysWhy() async {
        let refused = CLILog.answer("https://firebaseappdistribution.googleapis.com/v1/projects/1/testers", 403, #"{"error":{"message":"No permission"}}"#)
        stub.answers = [.error("Failed to list testers.", log: refused), .error("Failed to list groups.", log: refused)]
        await #expect(throws: Firebase.Error.failed("No permission (HTTP 403)")) { try await appDistribution.testers(in: "my-app") }
        await #expect(throws: Firebase.Error.failed("No permission (HTTP 403)")) { try await appDistribution.groups(in: "my-app") }
    }

    @Test(arguments: ["createTime", "firebaseConsoleUri", "testingUri", "binaryDownloadUri"])
    func aReleaseThatIsNotCompleteCannotBeRead(missing: String) async {
        var answer = release
        answer.result.stdout = Data(String(decoding: release.result.stdout, as: UTF8.self).replacing("\"\(missing)\"", with: "\"other\"").utf8)
        stub.answers = [answer]
        await #expect(throws: Crash.unreadable) { try await appDistribution.distribute(build, to: Crash.app, releaseNotes: nil, testers: []) }
    }
}
