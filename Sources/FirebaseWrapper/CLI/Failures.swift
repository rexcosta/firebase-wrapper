import Foundation

extension FirebaseCLI {
    /// The oldest `firebase` that this package supports is 16.0.0.
    private static let oldestMajorVersion = 16

    /// Why a command failed. `words`: the CLI's own on standard output; nil when it has none there. An old `firebase`
    /// often doesn't know a command and doesn't say so, so its version is asked before the words count. `timeout`: the
    /// limit that the command had.
    func failure(of result: CommandResult, to command: String?, words: String? = nil, timeout: TimeInterval) async -> Firebase.Error {
        // `env` ends with this code when it can't find Node.js.
        if result.exitCode == 127 { return .notInstalled }
        if let age = Firebase.Error(ageIn: result.stderr) { return age }

        do {
            if let version = try await outdatedVersion(timeout: min(timeout, settings.timeout)) { return .outdated("firebase \(version)") }
        } catch {
            // Whatever else happened to that second command, the first failure counts.
            if error == .cancelled { return .cancelled }
        }

        guard let words = words ?? Self.words(onStandardError: result.stderr) else {
            return .failed("firebase gave no answer" + (command.map { " to \($0)" } ?? ""))
        }
        return Firebase.Error(words: words)
    }

    /// The version of a `firebase` that is too old; nil when it is new enough, or doesn't say.
    private func outdatedVersion(timeout: TimeInterval) async throws(Firebase.Error) -> String? {
        let (result, _) = try await execute(["--version"], timeout: timeout)
        let printed = String(decoding: result.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let version = printed.prefixMatch(of: /([0-9]+)\.[0-9]+\.[0-9]+\S*/), let major = Int(version.1),
            major < Self.oldestMajorVersion
        else { return nil }
        return String(version.0)
    }

    /// The words of a command that answers in words and failed: from the last line that starts with "Error: " to the end.
    /// `before`: what it printed until then. nil when it has no words.
    static func words(inAnswer printed: String) -> (words: String, before: Substring)? {
        let lines = printed.split(separator: "\n", omittingEmptySubsequences: false)
        guard let start = lines.last(where: { $0.hasPrefix("Error: ") })?.startIndex else { return nil }
        let words = printed[start...].dropFirst("Error: ".count)
        return (words.trimmingCharacters(in: .whitespacesAndNewlines), printed[..<start])
    }

    /// The words of a `firebase` that couldn't start, or gave no answer. They are in one line among others, such as a
    /// stack trace or progress lines. For an option or an argument that is wrong, that line starts with "error: ".
    private static func words(onStandardError printed: String) -> String? {
        let lines = printed.split(separator: "\n")
        let words = lines.lazy.compactMap { line in line.range(of: "Error: ").map { line[$0.upperBound...] } }.first
        return (words ?? lines.first { $0.hasPrefix("error: ") }?.dropFirst("error: ".count)).map(String.init)
    }
}

extension Firebase.Error {
    static let unreachable = Self.failed("Firebase can't be reached")

    /// A request that Google refused without words of its own.
    static func refused(status: some StringProtocol) -> Self { .failed("Google refused the request (HTTP \(status))") }

    static func unreadable(_ error: (any Error)? = nil) -> Self {
        .failed("Firebase sent an answer this app cannot read", underlying: error)
    }

    /// What the CLI says on standard error when it, or its Node.js, is too old to start; nil when it doesn't say that.
    fileprivate init?(ageIn text: String) {
        if let version = text.firstMatch(of: /CLI is out of date \(on ([^ ,)]+)/) {
            self = .outdated("firebase \(version.1)")
        } else if let version = text.firstMatch(of: /is incompatible with Node\.js v([^ ]+)/) {
            self = .outdated("Node.js \(version.1)")
        } else {
            return nil
        }
    }

    /// A deploy that stopped because a script of the project failed; nil when it was something else. `words`: the CLI's,
    /// which have only the exit code of the script. The reason is in the last lines that were printed: `before` those
    /// words on standard output, and on standard error.
    init?(script words: String, before printed: some StringProtocol, standardError: String) {
        guard [" predeploy error: ", " postdeploy error: "].contains(where: words.contains) else { return nil }
        self = .failed(([words] + Self.lastLines(of: printed) + Self.lastLines(of: standardError)).joined(separator: "\n"))
    }

    /// The last 20 lines that aren't blank, in plain words. The reason stands above a stack trace, so only the first line
    /// of one counts. A tool that is one very long line can be shown whole, so a line is cut. It starts at the end,
    /// because a build can print a lot.
    private static func lastLines(of printed: some StringProtocol) -> [String] {
        // As JavaScript and Java, Ruby, and Dart write them.
        let trace = /\s+(?:at|from) |#[0-9]+ {2,}|<asynchronous suspension>/
        var lines: [String] = []
        for line in printed.split(whereSeparator: \.isNewline).reversed() {
            let line = String(line).withoutTerminalCodes
            if line.allSatisfy(\.isWhitespace) { continue }
            if line.prefixMatch(of: trace) != nil, lines.last?.prefixMatch(of: trace) != nil { lines.removeLast() }
            if lines.count == 20 { break }
            lines.append(line.count > 500 ? line.prefix(500) + "…" : line)
        }
        return lines.reversed()
    }

    /// What the CLI's words mean. The first rule that fits counts.
    init(words: String) {
        // Such a hint only names a command for Terminal. It goes on to the end of its line.
        let words = words.replacing(/\s(?:Run|See) 'firebase .*/, with: "")
        let loggedOut = [
            "have you run firebase login", "firebase login --reauth", "Command requires authentication", "HTTP Error: 401",
        ]
        if loggedOut.contains(where: words.contains) {
            self = .loggedOut
        } else if words.contains("Failed to make request") {
            self = .unreachable
        } else if ["Timeout reached", "failed: timed out after"].contains(where: words.contains) {
            self = .timedOut
        } else if let status = words.firstMatch(of: /HTTP Error: ([0-9]+),?/) {
            self.init(status: String(status.1), googlesWords: words[status.range.upperBound...])
        } else if ["could not find channels for site", "could not find sites for project"].contains(where: words.contains) {
            self = .notFound
        } else if words.contains("Unable to parse JSON") {
            self = .unreadable()  // Such as a web page, with a code that says that all is well.
        } else {
            // That file is gone with the command's folder.
            let words = words.replacing("See firebase-debug.log for more info.", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
            self = .failed(words.isEmpty ? "firebase gave no reason" : words)
        }
    }

    /// What a failed command says, with its log.
    init(words: String, log: String) {
        if let reason = Self.reasonAfterTheUpload(words) {
            self = .failed("The build was uploaded, but not sent: \(Self(reasonIn: String(reason), log: log).message)")
        } else {
            self.init(reasonIn: words, log: log)
        }
    }

    /// The CLI's words about a step of `distribute` that comes after the upload; nil for any other failure.
    private static func reasonAfterTheUpload(_ words: String) -> Substring? {
        let steps = [
            // Waiting until Google has read the build. When Google refuses it, its own words follow the same start.
            #/Failed to upload release\. (?=Task index |[A-Z][a-z ]* to https:\S+/operations/)/#,
            // Asking about an .aab again. The CLI has words of its own for the first time, before the upload.
            #/(?=[A-Z][a-z ]* to https:\S+/aabInfo)/#,
            #/failed to update release notes with /#,
            #/failed to distribute to testers/groups: /#,
        ]
        return steps.lazy.compactMap { words.prefixMatch(of: $0) }.first.map { words[$0.range.upperBound...] }
    }

    /// Some words leave out the reason, and the log has it. One of them is about JSON, for a web page that came instead
    /// of an answer. The CLI also says that a login has ended when it couldn't reach Google to renew it: the log tells
    /// the two apart.
    private init(reasonIn words: String, log: String) {
        let hasNoReason = words.isEmpty || words.hasPrefix("Failed to list")
            || ["See firebase-debug.log", "credentials are no longer valid", "Unable to parse JSON"].contains(where: words.contains)
        if hasNoReason, let reason = Self(log: log) {
            self = reason
        } else {
            self.init(words: words)
        }
    }

    /// The reason of a failure in the log of a command; nil when it has none. The last one counts.
    init?(log: String) {
        // Each entry starts with its level. A line without one goes on with the entry before it.
        var entries: [String] = []
        for line in log.split(separator: "\n", omittingEmptySubsequences: false) {
            if entries.isEmpty || ["[debug] ", "[info] ", "[warn] ", "[error] "].contains(where: line.hasPrefix) {
                entries.append(String(line))
            } else {
                entries[entries.count - 1] += "\n\(line)"
            }
        }
        // Those that can tell a reason also have their time.
        entries = entries.filter { $0.hasPrefix("[debug] [") }.map { $0.trimmingCharacters(in: .newlines) }
        for (index, entry) in entries.enumerated().reversed() {
            if let reason = Self(logEntry: entry, next: entries.dropFirst(index + 1).first ?? "") {
                self = reason
                return
            }
        }
        return nil
    }

    /// The reason in one entry of a log; nil when it has none. `next`: the entry after it.
    private init?(logEntry entry: String, next: String) {
        // The CLI asks for its own news beside the command, and that can fail alone. A body can say anything.
        if entry.contains("https://firebase-public.firebaseio.com/") || entry.contains(" [apiv2][body] ") { return nil }

        if let words = entry.range(of: " had HTTP Error: ") {
            self.init(words: "HTTP Error: \(entry[words.upperBound...])")
        } else if entry.contains("*** [apiv2] error from fetch(") {
            self = entry.contains("AbortError") ? .timedOut : .unreachable
        } else if let answer = entry.firstMatch(of: /<<< \[apiv2\]\[status\] [A-Z]+ (\S+) ([45][0-9][0-9])$/) {
            if answer.1.hasPrefix("https://www.googleapis.com/oauth2/"), ["400", "401"].contains(answer.2) {
                self = .loggedOut  // Google refused to renew the login.
            } else {
                self.init(words: "HTTP Error: \(answer.2), \(Self.googlesWords(inBody: next))")
            }
        } else {
            return nil
        }
    }

    /// Google's words in the entry with the body of an answer; empty when it has none.
    private static func googlesWords(inBody entry: String) -> String {
        struct Body: Decodable {
            struct Refusal: Decodable { var message: String }
            var error: Refusal
        }
        guard entry.contains(" [apiv2][body] "), let json = entry.firstIndex(of: "{") else { return "" }
        return (try? JSONDecoder().decode(Body.self, from: Data(entry[json...].utf8)))?.error.message ?? ""
    }

    /// A request that Google refused. Its words can be missing, which the CLI calls "Unknown Error", or a whole web page.
    private init(status: String, googlesWords: Substring) {
        let words = googlesWords.trimmingCharacters(in: .whitespacesAndNewlines)
        if status == "404" {
            self = .notFound
        } else if words.isEmpty || words == "Unknown Error" || words.hasPrefix("<") {
            self = .refused(status: status)
        } else {
            self = .failed("\(words) (HTTP \(status))")
        }
    }
}
