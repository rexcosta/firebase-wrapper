import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct HostingTests {
    private let stub = StubFirebase()
    private var hosting: any Firebase.HostingClient { stub.firebase.hosting }

    @Test func theSitesOfAProjectAreRead() async throws {
        stub.answers = [.success("""
            {"sites": [
              {"name": "projects/my-app/sites/my-app", "defaultUrl": "https://my-app.web.app", "appId": "1:1234567890:web:99ff", "type": "DEFAULT_SITE"},
              {"name": "projects/my-app/sites/my-blog", "defaultUrl": "https://my-blog.web.app", "labels": {}, "type": "USER_SITE"}
            ]}
            """), .success("{}")]
        #expect(try await hosting.sites(in: "my-app") == [
            Firebase.Site(id: "my-app", url: try #require(URL(string: "https://my-app.web.app")), app: "1:1234567890:web:99ff"),
            Firebase.Site(id: "my-blog", url: try #require(URL(string: "https://my-blog.web.app")), app: nil),
        ])
        #expect(try await hosting.sites(in: "my-app").isEmpty)
        #expect(stub.arguments == Array(repeating: ["hosting:sites:list", "--project=my-app", "--json", "--debug"], count: 2))
    }

    @Test func theChannelsOfASiteAreRead() async throws {
        stub.answers = [.success("""
            {"channels": [
              {"name": "projects/my-app/sites/my-blog/channels/live", "url": "https://my-blog.web.app",
               "release": {"name": "projects/my-app/sites/my-blog/channels/live/releases/1", "releaseTime": "2026-12-01T09:30:00.500Z"},
               "createTime": "2026-11-01T09:30:00Z", "updateTime": "2026-11-01T09:30:00Z"},
              {"name": "projects/my-app/sites/my-blog/channels/new-menu", "url": "https://my-blog--new-menu-1a2b.web.app",
               "updateTime": "2026-11-01T09:30:00Z", "expireTime": "2026-12-01T09:30:00Z"}
            ]}
            """), .success("{}")]
        #expect(try await hosting.channels(of: "my-blog", in: "my-app") == [
            Firebase.Channel(id: "live", url: try #require(URL(string: "https://my-blog.web.app")), releasedAt: Crash.date + 0.5, expiresAt: nil),
            Firebase.Channel(
                id: "new-menu", url: try #require(URL(string: "https://my-blog--new-menu-1a2b.web.app")), releasedAt: nil, expiresAt: Crash.date
            ),
        ])
        #expect(try await hosting.channels(of: "my-blog", in: "my-app").isEmpty)
        #expect(stub.arguments == Array(repeating: ["hosting:channel:list", "--site=my-blog", "--project=my-app", "--json", "--debug"], count: 2))
    }

    @Test(arguments: [
        #"{"name": "projects/my-app/sites/my-app"}"#, #"{"defaultUrl": "https://my-app.web.app"}"#,
        #"{"name": "projects/my-app/sites/my-app", "defaultUrl": "https://my-app.web.app", "appId": "new-form"}"#,
    ])
    func aSiteThatIsNotCompleteCannotBeRead(site: String) async {
        stub.answers = [.success(#"{"sites": [\#(site)]}"#)]
        await #expect(throws: Crash.unreadable) { try await hosting.sites(in: "my-app") }
    }

    @Test func whatIsGoneIsNotFound() async {
        stub.answers = [.error(#"could not find sites for project "my-app""#), .error(#"could not find channels for site "my-blog""#)]
        await #expect(throws: Firebase.Error.notFound) { try await hosting.sites(in: "my-app") }
        await #expect(throws: Firebase.Error.notFound) { try await hosting.channels(of: "my-blog", in: "my-app") }
    }

    /// Without `--force`, `firebase` deletes nothing and says that all went well. It gives the channel the name that the
    /// deploy gave it.
    @Test(arguments: ["new-menu", "new/menu", "new_menu", "new:menu", "new#menu"])
    func aChannelIsDeletedWithoutAQuestion(channel: String) async throws {
        stub.answers = [.text("{\n  \"status\": \"success\"\n}")]
        try await hosting.deleteChannel(channel, of: "my-blog", in: "my-app")
        #expect(stub.arguments == [["hosting:channel:delete", "new-menu", "--site=my-blog", "--force", "--project=my-app", "--json", "--debug"]])
    }

    @Test(arguments: ["live", "LIVE"])
    func theLiveChannelIsNeverDeleted(channel: String) async {
        await #expect(throws: Firebase.Error.failed("The live channel can't be deleted")) {
            try await hosting.deleteChannel(channel, of: "my-blog", in: "my-app")
        }
        #expect(stub.calls.isEmpty)
    }

    /// `firebase` puts a name into an address as it is. A channel named ".." would be the address of the whole site.
    @Test(arguments: WrongIDs.all)
    func aNameThatCannotExistIsNotFoundAndNothingRuns(name: String) async {
        await #expect(throws: Firebase.Error.notFound) { try await hosting.channels(of: name, in: "my-app") }
        await #expect(throws: Firebase.Error.notFound) { try await hosting.deleteChannel("new-menu", of: name, in: "my-app") }
        if !["a/b", "a#b"].contains(name) {
            await #expect(throws: Firebase.Error.notFound) { try await hosting.deleteChannel(name, of: "my-blog", in: "my-app") }
        }
        #expect(stub.calls.isEmpty)
    }
}
