extension Firebase {
    public struct Project: Sendable, Hashable, Identifiable {
        /// "my-app-1a2b3".
        public let id: String
        public let number: String
        public let name: String?
        /// nil when Google doesn't name one. The project can have sites all the same: `hosting.sites` lists them.
        public let defaultSite: Site.ID?

        public init(id: String, number: String, name: String?, defaultSite: Site.ID?) {
            self.id = id
            self.number = number
            self.name = name
            self.defaultSite = defaultSite
        }
    }

    public protocol ProjectsClient: Sendable {
        /// Every project the account can see.
        func list() async throws(Error) -> [Project]
    }
}
