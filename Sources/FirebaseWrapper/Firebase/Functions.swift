import Foundation

extension Firebase {
    public struct Function: Sendable, Hashable, Identifiable {
        public enum Generation: Sendable, Hashable { case first, second, other(String) }
        public enum Trigger: Sendable, Hashable {
            case https, callable, schedule, taskQueue
            /// Runs on an event: "google.cloud.firestore.document.v1.written", …
            case event(String)
            /// Runs inside something else, such as a sign-up or a sign-in, and can stop it.
            case blocking(String)
            case other(String)
        }

        public let name: String
        public let region: String
        public let generation: Generation
        public let trigger: Trigger
        /// "nodejs22", …
        public let runtime: String?
        /// In megabytes.
        public let memory: Int?
        /// nil when it has no address of its own.
        public let url: URL?

        public init(name: String, region: String, generation: Generation, trigger: Trigger, runtime: String?, memory: Int?, url: URL?) {
            self.name = name
            self.region = region
            self.generation = generation
            self.trigger = trigger
            self.runtime = runtime
            self.memory = memory
            self.url = url
        }

        /// The region and the name: a name can be used once per region.
        public var id: String { "\(region)/\(name)" }
    }

    public struct LogLine: Sendable, Hashable {
        public enum Severity: Sendable, Hashable {
            case debug, info, notice, warning, error, critical, alert, emergency, other(String)
        }

        public let date: Date
        /// nil when the line has none.
        public let severity: Severity?
        /// The name you asked for. When you asked for all, a second-generation function has the name of its Cloud Run
        /// service: in lower case, with "-" for "_".
        public let function: String?
        /// Of a structured line, only its field "message": the others are left out. Without that field, all of them, as
        /// JSON. Of a web request, "GET 200 https://…".
        public let message: String

        public init(date: Date, severity: Severity?, function: String?, message: String) {
            self.date = date
            self.severity = severity
            self.function = function
            self.message = message
        }
    }

    public protocol FunctionsClient: Sendable {
        /// Every deployed function. When Google can't reach a region, the CLI leaves its functions out without a word. A
        /// project that never had functions can throw: Google's API for them is off there.
        func list(in project: Project.ID) async throws(Error) -> [Function]
        /// Newest first. `functions`: their names; empty for all. `limit`: 1000 at most. There can be fewer lines, also
        /// when Google has more: the CLI asks only once.
        func logs(in project: Project.ID, functions: [String], limit: Int) async throws(Error) -> [LogLine]
    }
}

extension Firebase.FunctionsClient {
    /// The newest 30 lines. `functions`: their names; empty for all.
    public func logs(in project: Firebase.Project.ID, functions: [String] = []) async throws(Firebase.Error) -> [Firebase.LogLine] {
        try await logs(in: project, functions: functions, limit: 30)
    }
}
