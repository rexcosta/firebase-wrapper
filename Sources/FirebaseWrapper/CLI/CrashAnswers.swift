import Foundation

// The answers of Crashlytics. Each holds a public model: the models can't be `Decodable` themselves, because that would be
// public too.

/// One of the names that Google chose for a value, such as the state of an issue. It can add names at any time.
protocol GoogleNamed: Sendable {
    /// Those that have a case of their own.
    static var known: [Self] { get }
    static func other(_ name: String) -> Self
    /// The name in the CLI's options and in its answers.
    var googleName: String { get }
}

extension GoogleNamed {
    init(googleName: String) { self = Self.known.first { $0.googleName == googleName } ?? .other(googleName) }
}

extension Firebase.CrashIssue.Kind: GoogleNamed {
    static let known: [Self] = [.crash, .nonFatal, .anr]

    var googleName: String {
        switch self {
        case .crash: "FATAL"
        case .nonFatal: "NON_FATAL"
        case .anr: "ANR"
        case .other(let name): name
        }
    }
}

extension Firebase.CrashIssue.State: GoogleNamed {
    static let known: [Self] = [.open, .closed, .muted]

    var googleName: String {
        switch self {
        case .open: "OPEN"
        case .closed: "CLOSED"
        case .muted: "MUTED"
        case .other(let name): name
        }
    }
}

extension Firebase.CrashIssue.Signal: GoogleNamed {
    static let known: [Self] = [.early, .fresh, .regressed, .repetitive]

    var googleName: String {
        switch self {
        case .early: "SIGNAL_EARLY"
        case .fresh: "SIGNAL_FRESH"
        case .regressed: "SIGNAL_REGRESSED"
        case .repetitive: "SIGNAL_REPETITIVE"
        case .other(let name): name
        }
    }
}

struct IssueAnswer: Decodable {
    var issue: Firebase.CrashIssue

    private enum CodingKeys: CodingKey {
        case id, name, title, subtitle, errorType, state, signals, firstSeenVersion, lastSeenVersion, firstSeenTime, lastSeenTime
        case sampleEvent, variants, uri
    }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        let signals: [SignalAnswer] = try answer.list(.signals)
        let variants: [VariantAnswer] = try answer.list(.variants)
        issue = try Firebase.CrashIssue(
            id: answer.id(.id, orIn: .name), title: answer.text(.title) ?? "", subtitle: answer.text(.subtitle),
            kind: answer.name(.errorType).map(Firebase.CrashIssue.Kind.init(googleName:)),
            state: answer.name(.state).map(Firebase.CrashIssue.State.init(googleName:)), signals: signals.compactMap(\.signal),
            firstVersion: answer.text(.firstSeenVersion), lastVersion: answer.text(.lastSeenVersion),
            firstSeenAt: answer.decodeIfPresent(Date.self, forKey: .firstSeenTime),
            lastSeenAt: answer.decodeIfPresent(Date.self, forKey: .lastSeenTime), sampleEvent: answer.text(.sampleEvent)?.idInAName,
            variants: variants.map(\.variant), url: answer.text(.uri).flatMap(URL.init(string:))
        )
    }
}

/// `{"signal": "SIGNAL_FRESH", "description": "…"}`.
private struct SignalAnswer: Decodable {
    var signal: Firebase.CrashIssue.Signal?

    private enum CodingKeys: CodingKey { case signal }

    init(from decoder: any Decoder) throws {
        signal = try decoder.container(keyedBy: CodingKeys.self).name(.signal).map(Firebase.CrashIssue.Signal.init(googleName:))
    }
}

struct VariantAnswer: Decodable {
    var variant: Firebase.CrashIssue.Variant

    private enum CodingKeys: CodingKey { case id, sampleEvent }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        variant = try Firebase.CrashIssue.Variant(id: answer.id(.id), sampleEvent: answer.text(.sampleEvent)?.idInAName)
    }
}

struct VersionAnswer: Decodable {
    var version: Firebase.AppVersion

    private enum CodingKeys: CodingKey { case displayName, displayVersion, buildVersion }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        let number = try answer.text(.displayVersion)
        // A web app's version has no display name. Filters then take its number.
        version = try Firebase.AppVersion(displayName: answer.text(.displayName) ?? number, version: number, build: answer.text(.buildVersion))
    }
}

struct DeviceAnswer: Decodable {
    var device: Firebase.Device

    private enum CodingKeys: CodingKey { case displayName, marketingName, browser }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        device = try Firebase.Device(
            displayName: answer.text(.displayName), marketingName: answer.text(.marketingName),
            browser: answer.decodeIfPresent(BrowserAnswer.self, forKey: .browser)?.name
        )
    }
}

/// `{"browser": "Chrome", "displayName": "Chrome (123)"}`.
private struct BrowserAnswer: Decodable {
    var name: String?

    private enum CodingKeys: CodingKey { case browser, displayName }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        name = try answer.text(.displayName) ?? answer.text(.browser)
    }
}

struct OperatingSystemAnswer: Decodable {
    var system: Firebase.OperatingSystem

    private enum CodingKeys: CodingKey { case displayName, os, type, displayVersion, deviceType }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        system = try Firebase.OperatingSystem(
            displayName: answer.text(.displayName), name: answer.text(.os) ?? answer.text(.type), version: answer.text(.displayVersion),
            deviceType: answer.name(.deviceType)?.trimmingPrefix("CATEGORY_").lowercased()
        )
    }
}

struct ReportsAnswer: Decodable {
    var reports: [Firebase.CrashReport.Info]

    private enum CodingKeys: CodingKey { case reports }

    private struct InfoAnswer: Decodable {
        var info: Firebase.CrashReport.Info

        private enum CodingKeys: CodingKey { case id, name, displayName, usage }

        init(from decoder: any Decoder) throws {
            let answer = try decoder.container(keyedBy: CodingKeys.self)
            info = try Firebase.CrashReport.Info(
                id: Firebase.CrashReport.Name(answer.id(.id, orIn: .name)), title: answer.text(.displayName), usage: answer.text(.usage)
            )
        }
    }

    init(from decoder: any Decoder) throws {
        let answers: [InfoAnswer] = try decoder.container(keyedBy: CodingKeys.self).list(.reports)
        reports = answers.map(\.info)
    }
}

struct ReportAnswer: Decodable {
    var rows: [Firebase.CrashReport.Row]
    var totalRows: Int?

    private enum CodingKeys: CodingKey { case groups, totalSize }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        let rows: [RowAnswer] = try answer.list(.groups)
        self.rows = rows.map(\.row)
        totalRows = try answer.number(.totalSize)
    }
}

private struct RowAnswer: Decodable {
    var row: Firebase.CrashReport.Row

    /// The keys that this package knows. Those of the subjects are in the CLI's order.
    private enum CodingKeys: CodingKey {
        case metrics, subgroups
        case issue, variant, version, operatingSystem, device, browser, customAttribute, webMetricsGroup
    }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        // One for the whole time. Only an answer in hours or days, which the CLI doesn't ask for, has more.
        let counts: [CountsAnswer] = try answer.list(.metrics)
        let rows: [RowAnswer] = try answer.list(.subgroups)
        row = try Firebase.CrashReport.Row(
            subject: Self.subject(in: answer) ?? Self.unknownSubject(in: decoder), counts: counts.first?.counts, rows: rows.map(\.row)
        )
    }

    private static func subject(in answer: KeyedDecodingContainer<CodingKeys>) throws -> Firebase.CrashReport.Subject? {
        if let issue = try answer.decodeIfPresent(IssueAnswer.self, forKey: .issue) {
            .issue(issue.issue)
        } else if let variant = try answer.decodeIfPresent(VariantAnswer.self, forKey: .variant) {
            .variant(variant.variant)
        } else if let version = try answer.decodeIfPresent(VersionAnswer.self, forKey: .version) {
            .version(version.version)
        } else if let system = try answer.decodeIfPresent(OperatingSystemAnswer.self, forKey: .operatingSystem) {
            .operatingSystem(system.system)
        } else if let device = try answer.decodeIfPresent(DeviceAnswer.self, forKey: .device) {
            .device(device.device)
        } else if let browser = try answer.decodeIfPresent(BrowserAnswer.self, forKey: .browser) {
            .browser(browser.name ?? "")
        } else if let attribute = try answer.decodeIfPresent(CustomAttribute.self, forKey: .customAttribute) {
            .customKey(attribute.key ?? "", value: attribute.value ?? "")
        } else if let group = try answer.decodeIfPresent(WebMetricsGroup.self, forKey: .webMetricsGroup) {
            .other(group.id?.nilWhenEmpty ?? CodingKeys.webMetricsGroup.stringValue)
        } else {
            nil
        }
    }

    /// Google's name for a subject that this package doesn't know. Without a subject, the row would seem to count everything.
    private static func unknownSubject(in decoder: any Decoder) throws -> Firebase.CrashReport.Subject? {
        let names = try decoder.container(keyedBy: AnyKey.self).allKeys.map(\.stringValue)
        return names.filter { CodingKeys(stringValue: $0) == nil }.min().map { .other($0) }
    }

    private struct CustomAttribute: Decodable { var key: String?, value: String? }
    private struct WebMetricsGroup: Decodable { var id: String? }
}

private struct CountsAnswer: Decodable {
    var counts: Firebase.CrashReport.Counts

    private enum CodingKeys: CodingKey {
        case eventsCount, impactedUsersCount, impactedSessionsCount, sessionsCount, totalUsersCount, totalSessionsCount
        case crashFreeUsersPercentage, crashFreeSessionsPercentage
    }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        /// nil for "NaN" too, which is a number in Google's JSON.
        func percentage(_ key: CodingKeys) throws -> Double? {
            let number: Double? = try answer.number(key)
            return number?.isFinite == true ? number : nil
        }
        counts = try Firebase.CrashReport.Counts(
            events: answer.number(.eventsCount) ?? 0, affectedUsers: answer.number(.impactedUsersCount) ?? 0,
            // `sessionsCount` is the older name.
            affectedSessions: answer.number(.impactedSessionsCount) ?? answer.number(.sessionsCount),
            totalUsers: answer.number(.totalUsersCount), totalSessions: answer.number(.totalSessionsCount),
            crashFreeUsers: percentage(.crashFreeUsersPercentage), crashFreeSessions: percentage(.crashFreeSessionsPercentage)
        )
    }
}

struct EventsAnswer: Decodable {
    var events: [Firebase.CrashEvent]

    private enum CodingKeys: CodingKey { case events }

    init(from decoder: any Decoder) throws {
        let answers: [EventAnswer] = try decoder.container(keyedBy: CodingKeys.self).list(.events)
        events = answers.map(\.event)
    }
}

private struct EventAnswer: Decodable {
    var event: Firebase.CrashEvent

    private enum CodingKeys: CodingKey {
        case eventId, name, eventTime, issue, issueVariant, version, device, operatingSystem, memory, storage, user, customKeys, logs
        case breadcrumbs, exceptions, errors, threads, blameFrame
    }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        let logs: [LogAnswer] = try answer.list(.logs)
        let breadcrumbs: [BreadcrumbAnswer] = try answer.list(.breadcrumbs)
        let exceptions: [StackTraceAnswer] = try answer.list(.exceptions)
        let errors: [StackTraceAnswer] = try answer.list(.errors)
        let threads: [StackTraceAnswer] = try answer.list(.threads)
        event = try Firebase.CrashEvent(
            id: answer.id(.eventId, orIn: .name), date: answer.decode(Date.self, forKey: .eventTime),
            issue: answer.decodeIfPresent(ItemAnswer.self, forKey: .issue)?.id?.nilWhenEmpty,
            variant: answer.decodeIfPresent(ItemAnswer.self, forKey: .issueVariant)?.id?.nilWhenEmpty,
            version: answer.decodeIfPresent(VersionAnswer.self, forKey: .version)?.version,
            device: answer.decodeIfPresent(DeviceAnswer.self, forKey: .device)?.device,
            operatingSystem: answer.decodeIfPresent(OperatingSystemAnswer.self, forKey: .operatingSystem)?.system,
            memory: answer.decodeIfPresent(UsageAnswer.self, forKey: .memory)?.usage,
            storage: answer.decodeIfPresent(UsageAnswer.self, forKey: .storage)?.usage,
            user: answer.decodeIfPresent(ItemAnswer.self, forKey: .user)?.id?.nilWhenEmpty,
            customKeys: answer.decodeIfPresent([String: String].self, forKey: .customKeys) ?? [:], logs: logs.map(\.log),
            breadcrumbs: breadcrumbs.map(\.breadcrumb),
            stackTraces: exceptions.map { $0.stackTrace(.exception) } + errors.map { $0.stackTrace(.error) }
                + threads.map { $0.stackTrace(.thread) },
            blamedFrame: answer.decodeIfPresent(FrameAnswer.self, forKey: .blameFrame)?.frame
        )
    }

    /// An issue, a variant or a user, of which an event needs only the ID.
    private struct ItemAnswer: Decodable { var id: String? }

    private struct UsageAnswer: Decodable {
        var used: Number<Int>?
        var free: Number<Int>?

        var usage: Firebase.CrashEvent.Usage { Firebase.CrashEvent.Usage(used: used?.value, free: free?.value) }
    }

    private struct LogAnswer: Decodable {
        var logTime: Date
        var message: String?

        var log: Firebase.CrashEvent.Log { Firebase.CrashEvent.Log(date: logTime, message: message ?? "") }
    }

    private struct BreadcrumbAnswer: Decodable {
        var eventTime: Date
        var title: String?
        var params: [String: String]?

        var breadcrumb: Firebase.CrashEvent.Breadcrumb {
            Firebase.CrashEvent.Breadcrumb(date: eventTime, title: title ?? "", parameters: params ?? [:])
        }
    }
}

/// A thread, an error or an exception. Only a thread has `name` and `crashed`, and only an exception has `type` and
/// `exceptionMessage`.
private struct StackTraceAnswer: Decodable {
    var name: String?
    var type: String?
    var title: String?
    var subtitle: String?
    var exceptionMessage: String?
    var crashed: Bool?
    var blamed: Bool?
    var frames: [FrameAnswer]?

    func stackTrace(_ source: Firebase.CrashEvent.StackTrace.Source) -> Firebase.CrashEvent.StackTrace {
        Firebase.CrashEvent.StackTrace(
            source: source, name: name?.nilWhenEmpty ?? type?.nilWhenEmpty, title: title?.nilWhenEmpty, subtitle: subtitle?.nilWhenEmpty,
            message: exceptionMessage?.nilWhenEmpty, isCrashed: crashed ?? false, isBlamed: blamed ?? false,
            frames: (frames ?? []).map(\.frame)
        )
    }
}

private struct FrameAnswer: Decodable {
    var symbol: String?
    var file: String?
    var line: Number<Int>?
    var library: String?
    var blamed: Bool?

    var frame: Firebase.CrashEvent.Frame {
        Firebase.CrashEvent.Frame(
            symbol: symbol?.nilWhenEmpty, file: file?.nilWhenEmpty, line: line?.value, library: library?.nilWhenEmpty,
            isBlamed: blamed ?? false
        )
    }
}

struct NotesAnswer: Decodable {
    var notes: [Firebase.CrashNote]

    private enum CodingKeys: CodingKey { case notes }

    init(from decoder: any Decoder) throws {
        let answers: [NoteAnswer] = try decoder.container(keyedBy: CodingKeys.self).list(.notes)
        notes = answers.map(\.note)
    }
}

struct NoteAnswer: Decodable {
    var note: Firebase.CrashNote

    private enum CodingKeys: CodingKey { case id, name, author, body, createTime }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        note = try Firebase.CrashNote(
            id: answer.id(.id, orIn: .name), author: answer.text(.author), body: answer.text(.body) ?? "",
            createdAt: answer.decode(Date.self, forKey: .createTime)
        )
    }
}
