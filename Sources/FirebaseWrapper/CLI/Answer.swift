import Foundation

/// What `firebase --json` prints when it is done: `{"status": "success", "result": …}`, or
/// `{"status": "error", "error": "…"}`.
enum Answer<Value: Decodable>: Decodable {
    case success(Value)
    /// The CLI's words, which can be empty.
    case error(String)

    private enum CodingKeys: CodingKey { case status, result, error }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        switch try answer.decode(String.self, forKey: .status) {
        case "success" where answer.contains(.result):
            self = .success(try answer.decode(Value.self, forKey: .result))
        case "success":
            // Some commands give no result. That is null: nil for a caller who asks for an optional.
            self = .success(try JSONDecoder().decode(Value.self, from: Data("null".utf8)))
        case "error":
            self = .error(try answer.decodeIfPresent(String.self, forKey: .error) ?? "")
        case let status:
            throw DecodingError.dataCorruptedError(forKey: .status, in: answer, debugDescription: "\"\(status)\" is not a status")
        }
    }

    /// The answer in what a command printed; nil when it has none.
    init?(in output: Data) throws(Firebase.Error) {
        // The last one counts: the scripts of a deploy print there first. The values inside a result are indented
        // further, so only an answer starts like this.
        guard let start = output.range(of: Data("{\n  \"status\": \"".utf8), options: .backwards)?.lowerBound else { return nil }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { try Date(inGooglesForm: $0) }
        do {
            self = try decoder.decode(Self.self, from: Data(output[start...]))
        } catch {
            throw .unreadable(error)
        }
    }
}

/// Reads what Google can leave out.
extension KeyedDecodingContainer {
    /// nil when it is missing or empty.
    func text(_ key: Key) throws -> String? { try decodeIfPresent(String.self, forKey: key)?.nilWhenEmpty }
}

extension String {
    /// Google leaves out most empty values, but not all.
    var nilWhenEmpty: String? { isEmpty ? nil : self }
}

extension Date {
    /// Google's dates, "2026-12-22T10:00:00Z", have 0 to 9 digits after the seconds. Older versions of macOS are said to
    /// refuse some of those, so the fraction is read apart from the rest.
    fileprivate init(inGooglesForm decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let parts = text.wholeMatch(of: /(.+?)(\.[0-9]{1,9})?Z/), let date = try? Date.ISO8601FormatStyle().parse("\(parts.1)Z") else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\"\(text)\" is not a date in Google's form")
        }
        self = date + (parts.2.flatMap { TimeInterval("0\($0)") } ?? 0)
    }
}
