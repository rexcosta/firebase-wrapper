import Foundation

struct CLIFunctions: Firebase.FunctionsClient {
    let cli: FirebaseCLI
    /// The most lines that Google gives at once.
    private static let most = 1000

    func list(in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.Function] {
        let functions: [FunctionAnswer] = try await cli.json(["functions:list"], project: project)
        return functions.map(\.function)
    }

    func logs(in project: Firebase.Project.ID, functions: [String], limit: Int) async throws(Firebase.Error) -> [Firebase.LogLine] {
        guard limit > 0 else { return [] }
        var names: [String] = []
        for function in functions {
            // Google has the lines of a second-generation function under the name of its Cloud Run service.
            for name in [try function.checkedID(), function.cloudRunService] where !names.contains(name) { names.append(name) }
        }
        let only = names.isEmpty ? [] : ["--only=\(names.joined(separator: ","))"]
        let lines: [LogLineAnswer] = try await cli.json(
            ["functions:log"] + only + ["--lines=\(min(limit, Self.most))"], project: project
        )
        return lines.map { line in
            let name = line.function ?? functions.first { $0.cloudRunService == line.service } ?? line.service
            return Firebase.LogLine(date: line.date, severity: line.severity, function: name, message: line.message)
        }
    }
}

extension String {
    fileprivate var cloudRunService: String { lowercased().replacing("_", with: "-") }
}

/// Its environment variables are in the answer too. They are never read: people keep secrets there.
private struct FunctionAnswer: Decodable {
    var function: Firebase.Function

    private enum CodingKeys: CodingKey { case id, region, platform, runtime, availableMemoryMb, uri }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        let memory: Double? = try answer.number(.availableMemoryMb)
        let generation: Firebase.Function.Generation = switch try answer.text(.platform) ?? "" {
        case "gcfv1": .first
        case "gcfv2": .second
        case let platform: .other(platform)
        }
        function = try Firebase.Function(
            name: answer.id(.id), region: answer.text(.region) ?? "", generation: generation, trigger: Self.trigger(in: decoder),
            runtime: answer.text(.runtime),
            // Google can count in megabytes of 1000 kilobytes: 256 of them are 244.140625 here.
            memory: memory.flatMap { Int(exactly: $0.rounded()) }, url: answer.text(.uri).flatMap(URL.init(string:))
        )
    }

    private struct Event: Decodable { var eventType: String? }

    /// The trigger is the one key that ends with "Trigger".
    private static func trigger(in decoder: any Decoder) throws -> Firebase.Function.Trigger {
        let answer = try decoder.container(keyedBy: AnyKey.self)
        guard let key = answer.allKeys.filter({ $0.stringValue.hasSuffix("Trigger") }).min(by: { $0.stringValue < $1.stringValue }) else {
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "There is no trigger"))
        }
        switch key.stringValue {
        case "httpsTrigger": return .https
        case "callableTrigger": return .callable
        case "scheduleTrigger": return .schedule
        case "taskQueueTrigger": return .taskQueue
        case "eventTrigger": return .event(try answer.decode(Event.self, forKey: key).eventType ?? "")
        case "blockingTrigger": return .blocking(try answer.decode(Event.self, forKey: key).eventType ?? "")
        case let name: return .other(String(name.dropLast("Trigger".count)))
        }
    }
}

private struct LogLineAnswer: Decodable {
    var date: Date
    var severity: Firebase.LogLine.Severity?
    /// The name of a first-generation function.
    var function: String?
    /// The name of the Cloud Run service of a second-generation one.
    var service: String?
    var message: String

    private enum CodingKeys: CodingKey {
        case timestamp, receiveTimestamp, severity, resource, textPayload, jsonPayload, protoPayload, httpRequest
    }

    private struct Resource: Decodable { var labels: [String: String]? }
    private struct Request: Decodable {
        var requestMethod: String?
        var requestUrl: String?
        var status: Number<Int>?

        var words: String { [requestMethod, status.map { "\($0.value)" }, requestUrl].compactMap { $0 }.joined(separator: " ") }
    }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        date = try answer.decodeIfPresent(Date.self, forKey: .timestamp) ?? answer.decode(Date.self, forKey: .receiveTimestamp)
        severity = try answer.text(.severity).flatMap { name in
            // "DEFAULT" means that the line has none.
            name == "DEFAULT" ? nil : Firebase.LogLine.Severity(googleName: name)
        }
        let labels = try answer.decodeIfPresent(Resource.self, forKey: .resource)?.labels ?? [:]
        function = labels["function_name"]
        service = labels["service_name"]

        let payload = try answer.decodeIfPresent(JSONValue.self, forKey: .jsonPayload) ?? answer.decodeIfPresent(JSONValue.self, forKey: .protoPayload)
        if let text = try answer.text(.textPayload) {
            message = text
        } else if case .object(let values)? = payload, case .string(let text)? = values["message"] {
            message = text
        } else if let payload {
            message = try payload.text
        } else {
            message = try answer.decodeIfPresent(Request.self, forKey: .httpRequest)?.words ?? ""
        }
    }
}

extension Firebase.LogLine.Severity: GoogleNamed {
    static let known: [Self] = [.debug, .info, .notice, .warning, .error, .critical, .alert, .emergency]

    var googleName: String {
        switch self {
        case .debug: "DEBUG"
        case .info: "INFO"
        case .notice: "NOTICE"
        case .warning: "WARNING"
        case .error: "ERROR"
        case .critical: "CRITICAL"
        case .alert: "ALERT"
        case .emergency: "EMERGENCY"
        case .other(let name): name
        }
    }
}

/// Any JSON, to show it as text.
private enum JSONValue: Codable {
    case object([String: JSONValue]), array([JSONValue]), string(String), number(Double), bool(Bool), null

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let object = try? value.decode([String: JSONValue].self) {
            self = .object(object)
        } else if let array = try? value.decode([JSONValue].self) {
            self = .array(array)
        } else if let bool = try? value.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else {
            self = .string(try value.decode(String.self))
        }
    }

    func encode(to encoder: any Encoder) throws {
        var value = encoder.singleValueContainer()
        switch self {
        case .object(let object): try value.encode(object)
        case .array(let array): try value.encode(array)
        case .string(let text): try value.encode(text)
        case .number(let number): try value.encode(number)
        case .bool(let bool): try value.encode(bool)
        case .null: try value.encodeNil()
        }
    }

    var text: String {
        get throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return String(decoding: try encoder.encode(self), as: UTF8.self)
        }
    }
}
