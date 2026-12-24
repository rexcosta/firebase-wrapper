extension Firebase {
    /// The `displayName` of these three is what `CrashFilter` takes.
    public struct AppVersion: Sendable, Hashable {
        /// "1.2.3 (456)", or "1.2.3" for a web app.
        public let displayName: String?
        public let version: String?
        public let build: String?

        public init(displayName: String?, version: String?, build: String?) {
            self.displayName = displayName
            self.version = version
            self.build = build
        }
    }

    public struct Device: Sendable, Hashable {
        /// "Apple (iPhone16,2)".
        public let displayName: String?
        /// "iPhone 15 Pro Max".
        public let marketingName: String?
        /// "Chrome (123)", for a web app.
        public let browser: String?

        public init(displayName: String?, marketingName: String?, browser: String?) {
            self.displayName = displayName
            self.marketingName = marketingName
            self.browser = browser
        }
    }

    public struct OperatingSystem: Sendable, Hashable {
        /// "iOS (19.2)".
        public let displayName: String?
        public let name: String?
        public let version: String?
        /// "mobile", "tablet", "desktop", …
        public let deviceType: String?

        public init(displayName: String?, name: String?, version: String?, deviceType: String?) {
            self.displayName = displayName
            self.name = name
            self.version = version
            self.deviceType = deviceType
        }
    }

    /// Counts for an app, grouped by issue, version, device and so on.
    public struct CrashReport: Sendable, Hashable {
        public struct Name: Sendable, Hashable, CustomStringConvertible, ExpressibleByStringLiteral {
            public let description: String

            public init(_ text: String) { description = text }
            public init(stringLiteral text: String) { description = text }

            /// The app as a whole, crash-free users and sessions included.
            public static let appSummary: Self = "appSummary"
            public static let topIssues: Self = "topIssues"
            /// The newest versions.
            public static let releaseVersions: Self = "releaseVersions"
            public static let topVersions: Self = "topVersions"
            public static let topOperatingSystems: Self = "topOperatingSystems"
            public static let topAppleDevices: Self = "topAppleDevices"
            public static let topAndroidDevices: Self = "topAndroidDevices"
            /// These three need an issue. The last two are for web apps.
            public static let topVariants: Self = "topVariants"
            public static let topBrowsers: Self = "topBrowsers"
            public static let topCustomKeys: Self = "topCustomKeys"
        }

        /// A report an app has.
        public struct Info: Sendable, Hashable, Identifiable {
            public let id: Name
            public let title: String?
            /// What it counts, in Google's words.
            public let usage: String?

            public init(id: Name, title: String?, usage: String?) {
                self.id = id
                self.title = title
                self.usage = usage
            }
        }

        /// What a row counts.
        public enum Subject: Sendable, Hashable {
            case issue(CrashIssue)
            case variant(CrashIssue.Variant)
            case version(AppVersion)
            case device(Device)
            case operatingSystem(OperatingSystem)
            case browser(String)
            case customKey(String, value: String)
            case other(String)
        }

        public struct Counts: Sendable, Hashable {
            public let events: Int
            public let affectedUsers: Int
            /// These are nil when the report doesn't have them.
            public let affectedSessions: Int?
            public let totalUsers: Int?
            public let totalSessions: Int?
            /// In percent: 99.8.
            public let crashFreeUsers: Double?
            public let crashFreeSessions: Double?

            public init(
                events: Int, affectedUsers: Int, affectedSessions: Int?, totalUsers: Int?, totalSessions: Int?, crashFreeUsers: Double?,
                crashFreeSessions: Double?
            ) {
                self.events = events
                self.affectedUsers = affectedUsers
                self.affectedSessions = affectedSessions
                self.totalUsers = totalUsers
                self.totalSessions = totalSessions
                self.crashFreeUsers = crashFreeUsers
                self.crashFreeSessions = crashFreeSessions
            }
        }

        public struct Row: Sendable, Hashable {
            /// nil when the row counts everything.
            public let subject: Subject?
            /// nil when only its finer rows have counts.
            public let counts: Counts?
            /// A finer split, such as the versions of an operating system.
            public let rows: [Row]

            public init(subject: Subject?, counts: Counts?, rows: [Row]) {
                self.subject = subject
                self.counts = counts
                self.rows = rows
            }
        }

        public let name: Name
        public let rows: [Row]
        /// How many rows there are in all; nil when the answer doesn't say.
        public let totalRows: Int?

        public init(name: Name, rows: [Row], totalRows: Int?) {
            self.name = name
            self.rows = rows
            self.totalRows = totalRows
        }
    }
}
