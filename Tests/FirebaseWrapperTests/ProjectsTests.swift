import Testing
@testable import FirebaseWrapper

@Suite struct ProjectsTests {
    private let stub = StubFirebase()

    @Test func everyProjectIsRead() async throws {
        stub.answers = [.fixture("projects")]
        #expect(try await stub.firebase.projects.list() == [
            Firebase.Project(id: "my-app-1a2b3", number: "1234567890", name: "My App", defaultSite: "my-app-1a2b3"),
            Firebase.Project(id: "bare", number: "", name: nil, defaultSite: nil),
        ])
        #expect(stub.arguments == [["projects:list", "--json", "--debug"]])
    }

    @Test func anAccountWithoutProjectsHasNone() async throws {
        stub.answers = [.success("[]")]
        #expect(try await stub.firebase.projects.list().isEmpty)
    }

    @Test func aProjectWithoutAnIDCannotBeRead() async {
        stub.answers = [.success(#"[{"projectNumber": "1"}]"#)]
        await #expect(throws: Firebase.Error.failed("Firebase sent an answer this app cannot read")) { try await stub.firebase.projects.list() }
    }
}
