import Testing
@testable import FirebaseWrapper

@Suite struct AppIDTests {
    @Test(arguments: [("1:1234567890:ios:321abc456def7890", Firebase.Platform.apple), ("1:1234567890:android:0a1B2c", .android), ("2:1234567890:web:f", .web)])
    func anIDNamesItsProjectAndItsPlatform(text: String, platform: Firebase.Platform) throws {
        let id = try #require(Firebase.AppID(text))
        #expect(id.projectNumber == "1234567890" && id.platform == platform && id.description == text)
    }

    @Test(arguments: [
        "", "1:123:ios:", "1:123:ios", "1:abc:ios:1a", "1:123:IOS:1a", "1:123:windows:1a", "1:123:ios:xyz", " 1:123:ios:1a", "1:123:ios:1a\n",
        "-1:123:ios:1a", "1:١٢٣:ios:1a", "1:123:ios:1a:2",
    ])
    func textInAnotherFormIsNotAnID(text: String) {
        #expect(Firebase.AppID(text) == nil)
    }
}

@Suite struct AppsTests {
    private let stub = StubFirebase()
    private var apps: any Firebase.AppsClient { stub.firebase.apps }

    /// Without a platform, Google calls the bundle ID `namespace`, and gives a web app one too.
    @Test func theAppsOfEveryPlatformAreRead() async throws {
        stub.answers = [.fixture("apps")]
        #expect(try await apps.list(in: "my-app") == [
            Firebase.App(id: "1:1234567890:ios:321abc456def7890", name: "My App", bundleID: "com.example.app"),
            Firebase.App(id: "1:1234567890:android:0a1b2c", name: nil, bundleID: "com.example.android"),
            Firebase.App(id: "1:1234567890:web:99ff", name: "Site", bundleID: nil),
        ])
        #expect(stub.arguments == [["apps:list", "--project=my-app", "--json", "--debug"]])
    }

    @Test(arguments: [
        (Firebase.Platform.apple, "IOS", #"[{"appId": "1:1:ios:a", "bundleId": "com.example.app", "platform": "IOS"}]"#, "com.example.app"),
        (.android, "ANDROID", #"[{"appId": "1:1:android:a", "packageName": "com.example.android", "platform": "ANDROID"}]"#, "com.example.android"),
        (.web, "WEB", #"[{"appId": "1:1:web:a", "webId": "abc", "platform": "WEB"}]"#, nil),
    ] as [(Firebase.Platform, String, String, String?)])
    func onePlatformIsAskedForByItsName(platform: Firebase.Platform, argument: String, result: String, bundleID: String?) async throws {
        stub.answers = [.success(result)]
        #expect(try await apps.list(in: "my-app", platform: platform).map(\.bundleID) == [bundleID])
        #expect(stub.arguments == [["apps:list", argument, "--project=my-app", "--json", "--debug"]])
    }

    @Test(arguments: [#"{"appId": "1:1:windows:a"}"#, #"{"displayName": "My App"}"#])
    func anAppWithoutAnIDInItsFormCannotBeRead(app: String) async {
        stub.answers = [.success("[\(app)]")]
        await #expect(throws: Firebase.Error.failed("Firebase sent an answer this app cannot read")) { try await apps.list(in: "my-app") }
    }

    @Test func theConfigIsTheFileThatFirebaseMakes() async throws {
        stub.answers = [.fixture("sdkconfig")]
        #expect(try await apps.sdkConfig(for: "1:1234567890:ios:321abc456def7890") == Firebase.SDKConfig(
            fileName: "GoogleService-Info.plist",
            contents: "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\">\n<dict>\n\t<key>BUNDLE_ID</key>\n\t<string>com.example.app</string>\n</dict>\n</plist>\n"
        ))
        #expect(stub.arguments == [["apps:sdkconfig", "IOS", "1:1234567890:ios:321abc456def7890", "--json", "--debug"]])
    }

    @Test func theAppsOfAMissingProjectAreNotFound() async {
        stub.answers = [.error("Failed to list Firebase apps. See firebase-debug.log for more info.", log: CLILog.answer(CLILog.apps, 404))]
        await #expect(throws: Firebase.Error.notFound) { try await apps.list(in: "no-such-app") }
    }
}
