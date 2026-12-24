import Foundation

extension Firebase {
    /// What a person needs to log in.
    public struct LoginSession: Sendable, Hashable {
        /// Five characters, such as "5D3AB". The page shows them too, and the person checks that they match.
        public let id: String
        public let url: URL

        public init(id: String, url: URL) {
            self.id = id
            self.url = url
        }
    }

    /// The account the Firebase CLI works as. It is the whole Mac's: a change here changes Terminal's `firebase` too.
    public protocol AccountClient: Sendable {
        /// Whether `firebase` is on this Mac. Looks at the disk only.
        var isInstalled: Bool { get }
        /// Whether an account is logged in, as the CLI remembers it. A login that Google has ended since still counts,
        /// until a call throws `loggedOut`.
        func isAuthenticated() async throws(Error) -> Bool
        /// The email of the account in use; nil when no one is logged in.
        func currentAccount() async throws(Error) -> String?
        /// Starts a login, also when someone is logged in. Show the session's ID and open its URL: the page gives the
        /// person a code.
        func startLogIn() async throws(Error) -> LoginSession
        /// Finishes the login with that code. The new account takes the place of the one in use. A wrong code ends the
        /// session: call `startLogIn` again.
        func finishLogIn(code: String) async throws(Error)
        /// Logs out every account. Does nothing when no one is logged in.
        func logOut() async throws(Error)
    }
}
