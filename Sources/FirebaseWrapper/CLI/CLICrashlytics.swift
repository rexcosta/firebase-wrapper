import Foundation

/// The commands of Crashlytics take no project: the app's ID names it.
struct CLICrashlytics: Firebase.CrashlyticsClient {
    let cli: FirebaseCLI
    /// The most that one command gives or takes. The CLI refuses more.
    private static let most = 100

    func reports(for app: Firebase.AppID) async throws(Firebase.Error) -> [Firebase.CrashReport.Info] {
        let answer: ReportsAnswer = try await cli.json(["crashlytics:reports:list", "--app=\(app)"])
        return answer.reports
    }

    func report(
        _ name: Firebase.CrashReport.Name, for app: Firebase.AppID, issue: Firebase.CrashIssue.ID?, filter: Firebase.CrashFilter, limit: Int
    ) async throws(Firebase.Error) -> Firebase.CrashReport {
        guard limit > 0 else { return Firebase.CrashReport(name: name, rows: [], totalRows: nil) }
        let options = try Self.option("issue-id", issue) + filter.options() + [Self.option(limit: limit)]
        let answer: ReportAnswer = try await cli.json(["crashlytics:reports:get", name.description.checkedID(), "--app=\(app)"] + options)
        return Firebase.CrashReport(name: name, rows: answer.rows, totalRows: answer.totalRows)
    }

    func issue(_ issue: Firebase.CrashIssue.ID, for app: Firebase.AppID) async throws(Firebase.Error) -> Firebase.CrashIssue {
        let answer: IssueAnswer = try await cli.json(["crashlytics:issues:get", issue.checkedID(), "--app=\(app)"])
        return answer.issue
    }

    func setState(
        _ state: Firebase.CrashIssue.State, ofIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID
    ) async throws(Firebase.Error) {
        let _: Done = try await cli.json([
            "crashlytics:issues:update", issue.checkedID(), "--app=\(app)", "--state=\(state.googleName)",
        ])
    }

    func events(
        ofIssue issue: Firebase.CrashIssue.ID, variant: Firebase.CrashIssue.Variant.ID?, for app: Firebase.AppID,
        filter: Firebase.CrashFilter, limit: Int
    ) async throws(Firebase.Error) -> [Firebase.CrashEvent] {
        guard limit > 0 else { return [] }
        let ids = try Self.option("issue-id", issue) + Self.option("variant-id", variant)
        let options = try ids + filter.options() + [Self.option(limit: limit)]
        let answer: EventsAnswer = try await cli.json(["crashlytics:events:list", "--app=\(app)"] + options)
        return answer.events
    }

    func events(_ events: [Firebase.CrashEvent.ID], for app: Firebase.AppID) async throws(Firebase.Error) -> [Firebase.CrashEvent] {
        // `firebase` puts these into no address: each can also be a whole name, "projects/1/apps/2/events/ID?key=x".
        let ids = try events.map { event throws(Firebase.Error) in try event.checkedID(inAddress: false) }
        var found: [Firebase.CrashEvent] = []
        for start in stride(from: 0, to: ids.count, by: Self.most) {
            let some = ids.dropFirst(start).prefix(Self.most)
            let answer: EventsAnswer = try await cli.json(["crashlytics:events:get"] + some + ["--app=\(app)"])
            found += answer.events
        }
        // The CLI passes on what Google sends, in Google's order.
        let places = Dictionary(ids.enumerated().map { ($1.idInAName ?? $1, $0) }, uniquingKeysWith: min)
        return found.sorted { places[$0.id, default: ids.count] < places[$1.id, default: ids.count] }
    }

    func notes(
        onIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID, limit: Int
    ) async throws(Firebase.Error) -> [Firebase.CrashNote] {
        guard limit > 0 else { return [] }
        let options = try Self.option("issue-id", issue) + [Self.option(limit: limit)]
        let answer: NotesAnswer = try await cli.json(["crashlytics:notes:list", "--app=\(app)"] + options)
        return answer.notes
    }

    func addNote(
        _ text: String, toIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID
    ) async throws(Firebase.Error) -> Firebase.CrashNote {
        let options = try Self.option("issue-id", issue) + ["--note=\(text)"]
        let answer: NoteAnswer = try await cli.json(["crashlytics:notes:create", "--app=\(app)"] + options)
        return answer.note
    }

    func deleteNote(
        _ note: Firebase.CrashNote.ID, fromIssue issue: Firebase.CrashIssue.ID, for app: Firebase.AppID
    ) async throws(Firebase.Error) {
        // `firebase` asks before it deletes a note, and it refuses when it can't ask.
        let options = try Self.option("issue-id", issue) + ["--force"]
        let _: Done = try await cli.json(["crashlytics:notes:delete", note.checkedID(), "--app=\(app)"] + options)
    }

    /// An ID as an option; none for nil.
    private static func option(_ name: String, _ id: String?) throws(Firebase.Error) -> [String] {
        guard let id else { return [] }
        return ["--\(name)=\(try id.checkedID())"]
    }

    private static func option(limit: Int) -> String { "--limit=\(min(limit, most))" }
}

extension Firebase.CrashFilter {
    /// The filter as options. Whether they go together, and with the app, is left to the CLI: it says so when they don't.
    fileprivate func options() throws(Firebase.Error) -> [String] {
        var options: [String] = []
        if let start { options.append("--start-time=\(start.formatted(.iso8601))") }
        if let end { options.append("--end-time=\(end.formatted(.iso8601))") }

        let lists = [
            ("versions", versions), ("error-types", kinds.map(\.googleName)), ("signals", signals.map(\.googleName)), ("os-names", osNames),
            ("device-names", deviceNames), ("device-form-factors", formFactors.map(\.googleName)), ("browser-names", browserNames),
        ]
        for (option, names) in lists where !names.isEmpty {
            for name in names where !Self.arrivesWhole(name) { throw .failed("\"\(name)\" can't be a name in a filter") }
            options.append("--\(option)=\(names.joined(separator: ","))")
        }

        if let customKeys { options.append("--filter=\(customKeys)") }
        return options
    }

    /// Whether `firebase` finds this name again in a list. It splits the list at the commas outside parentheses, and drops
    /// the blank names.
    private static func arrivesWhole(_ name: String) -> Bool {
        var depth = 0
        for character in name.unicodeScalars {
            switch character {
            case "," where depth == 0: return false
            case "(": depth += 1
            case ")": depth = max(depth - 1, 0)
            default: break
            }
        }
        return depth == 0 && !name.allSatisfy(\.isWhitespace)
    }
}

extension Firebase.CrashFilter.FormFactor {
    fileprivate var googleName: String {
        switch self {
        case .phone: "PHONE"
        case .tablet: "TABLET"
        case .desktop: "DESKTOP"
        case .tv: "TV"
        case .watch: "WATCH"
        }
    }
}
