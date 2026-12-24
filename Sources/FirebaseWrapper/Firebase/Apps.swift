extension Firebase {
    /// `apple` is every Apple platform: Firebase lists Mac apps as iOS apps.
    public enum Platform: Sendable, Hashable { case apple, android, web }

    /// An app's ID in Firebase, "1:1234567890:ios:321abc456def7890": a number, the project's number, the platform
    /// (ios, android or web) and a hexadecimal number.
    public struct AppID: Sendable, Hashable, CustomStringConvertible, ExpressibleByStringLiteral {
        public let projectNumber: String
        public let platform: Platform
        public let description: String

        /// nil when the text is not in that form.
        public init?(_ text: String) {
            guard let parts = text.wholeMatch(of: /[0-9]+:([0-9]+):(ios|android|web):[0-9a-fA-F]+/) else { return nil }
            projectNumber = String(parts.1)
            platform = switch parts.2 {
            case "ios": .apple
            case "android": .android
            default: .web
            }
            description = text
        }

        /// A literal in another form is a programming error: it stops the app.
        public init(stringLiteral text: String) {
            guard let id = Self(text) else { preconditionFailure("\"\(text)\" is not the ID of a Firebase app") }
            self = id
        }
    }

    public struct App: Sendable, Hashable, Identifiable {
        public let id: AppID
        public let name: String?
        /// The bundle ID of an Apple app, or the package name of an Android app; nil for a web app.
        public let bundleID: String?

        public init(id: AppID, name: String?, bundleID: String?) {
            self.id = id
            self.name = name
            self.bundleID = bundleID
        }
    }

    /// GoogleService-Info.plist, google-services.json or, for a web app, its settings as JSON.
    public struct SDKConfig: Sendable, Hashable {
        public let fileName: String
        public let contents: String

        public init(fileName: String, contents: String) {
            self.fileName = fileName
            self.contents = contents
        }
    }

    public protocol AppsClient: Sendable {
        /// `platform` nil: the apps of every platform.
        func list(in project: Project.ID, platform: Platform?) async throws(Error) -> [App]
        func sdkConfig(for app: AppID) async throws(Error) -> SDKConfig
    }
}

extension Firebase.AppsClient {
    /// The apps of every platform.
    public func list(in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.App] {
        try await list(in: project, platform: nil)
    }
}
