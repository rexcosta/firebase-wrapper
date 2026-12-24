import Foundation

extension Firebase {
    /// One crash or error, on one device.
    public struct CrashEvent: Sendable, Hashable, Identifiable {
        public struct Frame: Sendable, Hashable {
            public let symbol: String?
            public let file: String?
            public let line: Int?
            public let library: String?
            /// Whether Crashlytics thinks the cause is here.
            public let isBlamed: Bool

            public init(symbol: String?, file: String?, line: Int?, library: String?, isBlamed: Bool) {
                self.symbol = symbol
                self.file = file
                self.line = line
                self.library = library
                self.isBlamed = isBlamed
            }
        }

        public struct StackTrace: Sendable, Hashable {
            /// `exception` is Android's, and `error` is one an Apple app reported.
            public enum Source: Sendable, Hashable { case thread, exception, error }

            public let source: Source
            /// The thread's name, or the exception's type.
            public let name: String?
            public let title: String?
            public let subtitle: String?
            /// What the exception says; nil for a thread or an error.
            public let message: String?
            public let isCrashed: Bool
            public let isBlamed: Bool
            public let frames: [Frame]

            public init(
                source: Source, name: String?, title: String?, subtitle: String?, message: String?, isCrashed: Bool, isBlamed: Bool,
                frames: [Frame]
            ) {
                self.source = source
                self.name = name
                self.title = title
                self.subtitle = subtitle
                self.message = message
                self.isCrashed = isCrashed
                self.isBlamed = isBlamed
                self.frames = frames
            }
        }

        public struct Log: Sendable, Hashable {
            public let date: Date
            public let message: String

            public init(date: Date, message: String) {
                self.date = date
                self.message = message
            }
        }

        /// An Analytics event from the same session.
        public struct Breadcrumb: Sendable, Hashable {
            public let date: Date
            public let title: String
            public let parameters: [String: String]

            public init(date: Date, title: String, parameters: [String: String]) {
                self.date = date
                self.title = title
                self.parameters = parameters
            }
        }

        /// In bytes.
        public struct Usage: Sendable, Hashable {
            public let used: Int?
            public let free: Int?

            public init(used: Int?, free: Int?) {
                self.used = used
                self.free = free
            }
        }

        public let id: String
        public let date: Date
        public let issue: CrashIssue.ID?
        public let variant: CrashIssue.Variant.ID?
        public let version: AppVersion?
        public let device: Device?
        public let operatingSystem: OperatingSystem?
        public let memory: Usage?
        public let storage: Usage?
        /// The ID the app gave the user; nil when it gave none.
        public let user: String?
        public let customKeys: [String: String]
        public let logs: [Log]
        public let breadcrumbs: [Breadcrumb]
        public let stackTraces: [StackTrace]
        public let blamedFrame: Frame?

        public init(
            id: String, date: Date, issue: CrashIssue.ID?, variant: CrashIssue.Variant.ID?, version: AppVersion?, device: Device?,
            operatingSystem: OperatingSystem?, memory: Usage?, storage: Usage?, user: String?, customKeys: [String: String], logs: [Log],
            breadcrumbs: [Breadcrumb], stackTraces: [StackTrace], blamedFrame: Frame?
        ) {
            self.id = id
            self.date = date
            self.issue = issue
            self.variant = variant
            self.version = version
            self.device = device
            self.operatingSystem = operatingSystem
            self.memory = memory
            self.storage = storage
            self.user = user
            self.customKeys = customKeys
            self.logs = logs
            self.breadcrumbs = breadcrumbs
            self.stackTraces = stackTraces
            self.blamedFrame = blamedFrame
        }
    }
}
