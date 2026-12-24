import Foundation

extension Firebase {
    /// Events with the same cause: a crash, an error the app reported, or an app that stopped answering.
    public struct CrashIssue: Sendable, Hashable, Identifiable {
        /// `anr`: "application not responding", on Android only.
        public enum Kind: Sendable, Hashable { case crash, nonFatal, anr, other(String) }
        public enum State: Sendable, Hashable { case open, closed, muted, other(String) }
        public enum Signal: Sendable, Hashable { case early, fresh, regressed, repetitive, other(String) }

        /// Events of the issue with nearly the same stack trace.
        public struct Variant: Sendable, Hashable, Identifiable {
            public let id: String
            public let sampleEvent: CrashEvent.ID?

            public init(id: String, sampleEvent: CrashEvent.ID?) {
                self.id = id
                self.sampleEvent = sampleEvent
            }
        }

        public let id: String
        /// Usually the file or the method it happened in.
        public let title: String
        public let subtitle: String?
        /// This and the values below are nil when the answer doesn't have them.
        public let kind: Kind?
        public let state: State?
        public let signals: [Signal]
        public let firstVersion: String?
        public let lastVersion: String?
        public let firstSeenAt: Date?
        public let lastSeenAt: Date?
        /// An event that shows it, for `events(_:for:)`.
        public let sampleEvent: CrashEvent.ID?
        public let variants: [Variant]
        /// Its page in the Firebase console.
        public let url: URL?

        public init(
            id: String, title: String, subtitle: String?, kind: Kind?, state: State?, signals: [Signal], firstVersion: String?,
            lastVersion: String?, firstSeenAt: Date?, lastSeenAt: Date?, sampleEvent: CrashEvent.ID?, variants: [Variant], url: URL?
        ) {
            self.id = id
            self.title = title
            self.subtitle = subtitle
            self.kind = kind
            self.state = state
            self.signals = signals
            self.firstVersion = firstVersion
            self.lastVersion = lastVersion
            self.firstSeenAt = firstSeenAt
            self.lastSeenAt = lastSeenAt
            self.sampleEvent = sampleEvent
            self.variants = variants
            self.url = url
        }
    }
}
