import Foundation

extension Firebase {
    public struct Release: Sendable, Hashable {
        /// "1.2.0".
        public let version: String
        /// "345".
        public let build: String
        public let notes: String?
        public let createdAt: Date
        public let consoleURL: URL
        /// Where testers who have access get it.
        public let testingURL: URL
        /// The file itself. The link works for an hour.
        public let downloadURL: URL

        public init(version: String, build: String, notes: String?, createdAt: Date, consoleURL: URL, testingURL: URL, downloadURL: URL) {
            self.version = version
            self.build = build
            self.notes = notes
            self.createdAt = createdAt
            self.consoleURL = consoleURL
            self.testingURL = testingURL
            self.downloadURL = downloadURL
        }
    }

    public struct Tester: Sendable, Hashable, Identifiable {
        public let email: String
        public let name: String?
        public let groups: [TesterGroup.ID]
        /// When the tester last installed a build, or else was added; nil when Google doesn't say.
        public let lastActivityAt: Date?

        public init(email: String, name: String?, groups: [TesterGroup.ID], lastActivityAt: Date?) {
            self.email = email
            self.name = name
            self.groups = groups
            self.lastActivityAt = lastActivityAt
        }

        public var id: String { email }
    }

    public struct TesterGroup: Sendable, Hashable, Identifiable {
        /// The alias that `distribute` takes: "qa-team".
        public let id: String
        public let name: String
        public let testerCount: Int
        public let releaseCount: Int
        public let inviteLinkCount: Int

        public init(id: String, name: String, testerCount: Int, releaseCount: Int, inviteLinkCount: Int) {
            self.id = id
            self.name = name
            self.testerCount = testerCount
            self.releaseCount = releaseCount
            self.inviteLinkCount = inviteLinkCount
        }
    }

    /// `testers` and `groups` turn on the Cloud Resource Manager API in the project when it is off, as the CLI does.
    public protocol AppDistributionClient: Sendable {
        /// Uploads an .ipa, .apk or .aab, then sends it to `testers` (emails) and `groups` (aliases). With neither, it
        /// only uploads. There is no progress to show: the CLI doesn't give any.
        ///
        /// When it throws, the build can be there all the same, also after a cancel or a time limit. Uploading it again
        /// does no harm: it isn't added twice, and without new notes it keeps the ones it has.
        @discardableResult
        func distribute(
            _ file: URL, to app: AppID, releaseNotes: String?, testers: [String], groups: [TesterGroup.ID]
        ) async throws(Error) -> Release
        /// `group` nil: every tester of the project.
        func testers(in project: Project.ID, group: TesterGroup.ID?) async throws(Error) -> [Tester]
        func groups(in project: Project.ID) async throws(Error) -> [TesterGroup]
    }
}

extension Firebase.AppDistributionClient {
    /// Sends the build to these testers, and to no group.
    @discardableResult
    public func distribute(
        _ file: URL, to app: Firebase.AppID, releaseNotes: String?, testers: [String]
    ) async throws(Firebase.Error) -> Firebase.Release {
        try await distribute(file, to: app, releaseNotes: releaseNotes, testers: testers, groups: [])
    }

    /// Sends the build to these groups.
    @discardableResult
    public func distribute(
        _ file: URL, to app: Firebase.AppID, releaseNotes: String?, groups: [Firebase.TesterGroup.ID]
    ) async throws(Firebase.Error) -> Firebase.Release {
        try await distribute(file, to: app, releaseNotes: releaseNotes, testers: [], groups: groups)
    }

    /// Every tester of the project.
    public func testers(in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.Tester] {
        try await testers(in: project, group: nil)
    }
}
