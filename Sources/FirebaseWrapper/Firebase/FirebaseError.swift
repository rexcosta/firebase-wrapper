extension Firebase {
    /// What every call throws. Inside `extension Firebase`, `Error` is this type.
    public enum Error: Swift.Error, Equatable {
        /// `firebase`, the Node.js it runs on, or `upload-symbols` isn't there.
        case notInstalled
        /// `firebase`, or the Node.js it runs on, is too old. Names it and its version: "firebase 15.38.0".
        case outdated(String)
        case loggedOut
        /// No answer in time: Firebase may still have done what it was asked.
        case timedOut
        /// No such item, or the account can't see it.
        case notFound
        /// A method added later that this client doesn't implement. Names the method.
        case notSupported(String)
        case cancelled
        /// Anything else: the tool's words, and the error underneath when there is one.
        case failed(String, underlying: (any Swift.Error)? = nil)

        /// Words an app can show to people.
        public var message: String {
            switch self {
            case .notInstalled: "The Firebase tools this app needs are not installed"
            case .outdated(let tool): "\(tool) is too old for this app"
            case .loggedOut: "Not logged in to Firebase"
            case .timedOut: "Firebase took too long to answer"
            case .notFound: "Not found, or this account can't see it"
            case .notSupported(let method): "\(method) is not supported"
            case .cancelled: "Cancelled"
            case .failed(let message, _): message
            }
        }

        /// Whether nothing works until the person installs, updates or logs in: the first three cases.
        public var isSetupProblem: Bool {
            switch self {
            case .notInstalled, .outdated, .loggedOut: true
            case .timedOut, .notFound, .notSupported, .cancelled, .failed: false
            }
        }

        /// Compares the case and the message. `underlying` is left out: errors can't be compared.
        public static func == (lhs: Self, rhs: Self) -> Bool {
            switch (lhs, rhs) {
            case (.notInstalled, .notInstalled), (.loggedOut, .loggedOut), (.timedOut, .timedOut), (.notFound, .notFound),
                 (.cancelled, .cancelled):
                true
            case (.outdated(let a), .outdated(let b)), (.notSupported(let a), .notSupported(let b)),
                 (.failed(let a, _), .failed(let b, _)):
                a == b
            default:
                false
            }
        }
    }
}
