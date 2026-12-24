import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct CrashNotesTests {
    private let stub = StubFirebase()
    private var crashlytics: any Firebase.CrashlyticsClient { stub.firebase.crashlytics }

    @Test func theNotesOfAnIssueAreRead() async throws {
        stub.answers = [.success(#"""
            {"notes": [
              {"name": "projects/1/apps/1:1:ios:a/issues/a1/notes/n-1_x", "author": "dev@example.com", "createTime": "2026-12-01T09:30:00.500Z",
               "body": "Cause: no user.\nFixed in #123."},
              {"name": "projects/1/apps/1:1:ios:a/issues/a1/notes/n2", "createTime": "2026-12-01T09:30:00Z"}
            ], "nextPageToken": "more"}
            """#), .success("{}")]
        #expect(try await crashlytics.notes(onIssue: "a1", for: Crash.app) == [
            Firebase.CrashNote(id: "n-1_x", author: "dev@example.com", body: "Cause: no user.\nFixed in #123.", createdAt: Crash.date + 0.5),
            Firebase.CrashNote(id: "n2", author: nil, body: "", createdAt: Crash.date),
        ])
        #expect(stub.arguments == [["crashlytics:notes:list", Crash.option, "--issue-id=a1", "--limit=30", "--json", "--debug"]])

        #expect(try await crashlytics.notes(onIssue: "a1", for: Crash.app, limit: 500).isEmpty)
        #expect(stub.arguments.last == ["crashlytics:notes:list", Crash.option, "--issue-id=a1", "--limit=100", "--json", "--debug"])
        #expect(try await crashlytics.notes(onIssue: "a1", for: Crash.app, limit: 0).isEmpty)
        #expect(stub.calls.count == 2)
    }

    @Test(arguments: ["Fixed", "-closed\n\"twice\" --force", " ", "é 👩‍💻"])
    func aNoteGoesAsItIs(text: String) async throws {
        stub.answers = [.success("""
            {"name": "projects/1/apps/1:1:ios:a/issues/a1/notes/n1", "author": "dev@example.com", "createTime": "2026-12-01T09:30:00Z", "body": "Kept"}
            """)]
        let note = try await crashlytics.addNote(text, toIssue: "a1", for: Crash.app)
        #expect(note == Firebase.CrashNote(id: "n1", author: "dev@example.com", body: "Kept", createdAt: Crash.date))
        #expect(stub.arguments == [["crashlytics:notes:create", Crash.option, "--issue-id=a1", "--note=\(text)", "--json", "--debug"]])
    }

    /// `firebase` asks first, and without a terminal it refuses.
    @Test func aNoteIsDeletedWithoutAQuestion() async throws {
        stub.answers = [.success(#"{"appId": "1:1:ios:a", "issueId": "a1", "noteId": "n1"}"#)]
        try await crashlytics.deleteNote("n1", fromIssue: "a1", for: Crash.app)
        #expect(stub.arguments == [["crashlytics:notes:delete", "n1", Crash.option, "--issue-id=a1", "--force", "--json", "--debug"]])
    }

    @Test func aNoteThatIsGoneIsNotFound() async {
        stub.answers = [.error("""
            Request to https://firebasecrashlytics.googleapis.com/v1alpha/projects/1/apps/a/issues/a1/notes/n1 had HTTP Error: 404, Note not found
            Run 'firebase crashlytics:notes:list --app a --issue-id a1' to find note IDs.
            """)]
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.deleteNote("n1", fromIssue: "a1", for: Crash.app) }
    }

    @Test(arguments: WrongIDs.all)
    func anIDThatCannotExistIsNotFoundAndNothingRuns(id: String) async {
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.notes(onIssue: id, for: Crash.app) }
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.addNote("Fixed", toIssue: id, for: Crash.app) }
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.deleteNote("n1", fromIssue: id, for: Crash.app) }
        await #expect(throws: Firebase.Error.notFound) { try await crashlytics.deleteNote(id, fromIssue: "a1", for: Crash.app) }
        #expect(stub.calls.isEmpty)
    }
}
