import Foundation

extension Firebase {
    /// Times are in seconds. A time under 1 second, or NaN, becomes 1 second, and `.infinity` means no limit.
    public struct Settings: Sendable, Equatable {
        /// For each command: 60 seconds by default.
        public var timeout: TimeInterval { didSet { timeout = timeout.asTimeLimit } }
        /// For `uploadSymbols`: 30 minutes by default. Deploys and uploads of builds, which come later, will use it too.
        public var longTimeout: TimeInterval { didSet { longTimeout = longTimeout.asTimeLimit } }

        public init(timeout: TimeInterval = 60, longTimeout: TimeInterval = 30 * 60) {
            self.timeout = timeout.asTimeLimit
            self.longTimeout = longTimeout.asTimeLimit
        }

        public static let defaults = Settings()
    }
}
