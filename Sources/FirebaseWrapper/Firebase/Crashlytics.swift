import Foundation

extension Firebase {
    public struct CrashNote: Sendable, Hashable, Identifiable {
        public let id: String
        /// An email.
        public let author: String?
        public let body: String
        public let createdAt: Date

        public init(id: String, author: String?, body: String, createdAt: Date) {
            self.id = id
            self.author = author
            self.body = body
            self.createdAt = createdAt
        }
    }

    /// Which events count. The values of one field are alternatives, and every field has to match. The names are the
    /// `displayName` that reports and events give.
    public struct CrashFilter: Sendable, Hashable {
        public enum FormFactor: Sendable, Hashable { case phone, tablet, desktop, tv, watch }

        /// Less than 90 days ago; nil for 7 days ago. `firebase` refuses exactly 90 days, because its clock is a little later.
        public var start: Date?
        /// nil for now. It needs a `start`.
        public var end: Date?
        /// "2.4.0 (240)", or "2.4.0" for a web app.
        public var versions: [String]
        public var osNames: [String]
        /// This and the next three are for Apple and Android apps only.
        public var kinds: [CrashIssue.Kind]
        public var signals: [CrashIssue.Signal]
        public var deviceNames: [String]
        public var formFactors: [FormFactor]
        /// For web apps only.
        public var browserNames: [String]
        /// Custom keys, in Google's filter language: `custom_keys.env = "prod"`. Reports take it for web apps only, and
        /// `topIssues` never does.
        public var customKeys: String?

        public init(
            start: Date? = nil, end: Date? = nil, versions: [String] = [], osNames: [String] = [], kinds: [CrashIssue.Kind] = [],
            signals: [CrashIssue.Signal] = [], deviceNames: [String] = [], formFactors: [FormFactor] = [], browserNames: [String] = [],
            customKeys: String? = nil
        ) {
            self.start = start
            self.end = end
            self.versions = versions
            self.osNames = osNames
            self.kinds = kinds
            self.signals = signals
            self.deviceNames = deviceNames
            self.formFactors = formFactors
            self.browserNames = browserNames
            self.customKeys = customKeys
        }
    }

    /// The platform an app was built for: Crashlytics needs it to read the symbols. A Mac Catalyst app is `macOS`.
    public enum ApplePlatform: Sendable, Hashable { case iOS, macOS, tvOS, watchOS, visionOS }

    /// Crashlytics. A `limit` is 100 at most: the CLI can't read further. Every call but `uploadSymbols` turns on the
    /// Crashlytics API in the project when it is off, as the CLI does. `setState` and the notes use commands that Google
    /// still hides, so a later CLI can break them.
    public protocol CrashlyticsClient: Sendable {
        /// The reports the app has: they differ between Apple, Android and web apps.
        func reports(for app: AppID) async throws(Error) -> [CrashReport.Info]
        /// `issue`: needed for some reports, and refused by `topIssues`.
        func report(
            _ name: CrashReport.Name, for app: AppID, issue: CrashIssue.ID?, filter: CrashFilter, limit: Int
        ) async throws(Error) -> CrashReport
        func issue(_ issue: CrashIssue.ID, for app: AppID) async throws(Error) -> CrashIssue
        func setState(_ state: CrashIssue.State, ofIssue issue: CrashIssue.ID, for app: AppID) async throws(Error)
        /// Newest first. `variant` nil: the events of every variant. Only Apple and Android apps have variants.
        func events(
            ofIssue issue: CrashIssue.ID, variant: CrashIssue.Variant.ID?, for app: AppID, filter: CrashFilter, limit: Int
        ) async throws(Error) -> [CrashEvent]
        /// In the order of the IDs. An event that is gone can be missing, so look at each `id`.
        func events(_ events: [CrashEvent.ID], for app: AppID) async throws(Error) -> [CrashEvent]
        /// Newest first. Notes are for Apple and Android apps only.
        func notes(onIssue issue: CrashIssue.ID, for app: AppID, limit: Int) async throws(Error) -> [CrashNote]
        /// 8192 bytes at most.
        @discardableResult
        func addNote(_ text: String, toIssue issue: CrashIssue.ID, for app: AppID) async throws(Error) -> CrashNote
        func deleteNote(_ note: CrashNote.ID, fromIssue issue: CrashIssue.ID, for app: AppID) async throws(Error)
        /// Uploads an Apple app's dSYMs with `tool`, the `upload-symbols` that comes with the Crashlytics SDK. Each URL is a
        /// dSYM, a folder with dSYMs in it, or a zip archive of them. When a dSYM has no symbols, or a URL has no dSYM, the
        /// others are uploaded all the same, and the call throws. Uploading twice does no harm.
        func uploadSymbols(_ dSYMs: [URL], for app: AppID, platform: ApplePlatform, tool: URL) async throws(Error)
    }
}

extension Firebase.CrashlyticsClient {
    /// 30 rows at most. They count the last 7 days, unless the filter says otherwise.
    public func report(
        _ name: Firebase.CrashReport.Name, for app: Firebase.AppID, filter: Firebase.CrashFilter = Firebase.CrashFilter()
    ) async throws(Firebase.Error) -> Firebase.CrashReport {
        try await report(name, for: app, issue: nil, filter: filter, limit: 30)
    }

    /// The newest 30 events of the last 7 days, of every variant.
    public func events(ofIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID) async throws(Firebase.Error) -> [Firebase.CrashEvent] {
        try await events(ofIssue: issue, variant: nil, for: app, filter: Firebase.CrashFilter(), limit: 30)
    }

    /// The newest 30.
    public func notes(onIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID) async throws(Firebase.Error) -> [Firebase.CrashNote] {
        try await notes(onIssue: issue, for: app, limit: 30)
    }
}
