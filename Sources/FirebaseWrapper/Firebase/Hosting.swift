import Foundation

extension Firebase {
    public struct Site: Sendable, Hashable, Identifiable {
        /// The first part of its web.app address.
        public let id: String
        public let url: URL
        /// The web app it belongs to; nil when none is set.
        public let app: AppID?

        public init(id: String, url: URL, app: AppID?) {
            self.id = id
            self.url = url
            self.app = app
        }
    }

    public struct Channel: Sendable, Hashable, Identifiable {
        /// "live", or the name of a preview.
        public let id: String
        public let url: URL
        /// nil when nothing was deployed to it.
        public let releasedAt: Date?
        /// When Firebase deletes it; nil for never.
        public let expiresAt: Date?

        public init(id: String, url: URL, releasedAt: Date?, expiresAt: Date?) {
            self.id = id
            self.url = url
            self.releasedAt = releasedAt
            self.expiresAt = expiresAt
        }
    }

    /// What a deploy put on one site.
    public struct Preview: Sendable, Hashable {
        public let site: Site.ID
        /// The target's name in firebase.json; nil when it has none.
        public let target: String?
        public let url: URL
        public let expiresAt: Date?

        public init(site: Site.ID, target: String?, url: URL, expiresAt: Date?) {
            self.site = site
            self.target = target
            self.url = url
            self.expiresAt = expiresAt
        }
    }

    /// Any call turns on the Hosting API in the project when it is off, as the CLI does.
    public protocol HostingClient: Sendable {
        func sites(in project: Project.ID) async throws(Error) -> [Site]
        /// The live channel included.
        func channels(of site: Site.ID, in project: Project.ID) async throws(Error) -> [Channel]
        /// Deploys a folder that has a firebase.json to a preview channel, made if needed. It runs the scripts that
        /// firebase.json names, so deploy only folders you trust. The preview's address is added to the domains that
        /// Firebase Authentication allows. In the channel's name, "/", ":", "_" and "#" become "-".
        /// `targets`: empty for every site in firebase.json. `expiresIn`: in seconds, 30 days at most; nil leaves it to
        /// the CLI, which gives 7 days, or what the channel has left when that is more.
        ///
        /// When it throws, the channel can be there all the same, and after a failed postdeploy script the preview too. A
        /// function that a rewrite pins to the site is deployed for everyone, not only for the preview.
        func deployPreview(
            from folder: URL, to channel: Channel.ID, in project: Project.ID, targets: [String], expiresIn: TimeInterval?
        ) async throws(Error) -> [Preview]
        /// The live channel can't be deleted.
        func deleteChannel(_ channel: Channel.ID, of site: Site.ID, in project: Project.ID) async throws(Error)
    }
}

extension Firebase.HostingClient {
    /// Every site in firebase.json, for the 7 days that the CLI gives.
    public func deployPreview(
        from folder: URL, to channel: Firebase.Channel.ID, in project: Firebase.Project.ID
    ) async throws(Firebase.Error) -> [Firebase.Preview] {
        try await deployPreview(from: folder, to: channel, in: project, targets: [], expiresIn: nil)
    }
}
