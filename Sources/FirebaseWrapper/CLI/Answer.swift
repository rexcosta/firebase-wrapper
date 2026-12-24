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
        guard let start = output.startOfAnswer else { return nil }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { try Date(inGooglesForm: $0) }
        do {
            self = try decoder.decode(Self.self, from: Data(output[start...]))
        } catch {
            throw .unreadable(error)
        }
    }
}

/// The result of a command that only has to be a success.
struct Done: Decodable {
    init(from decoder: any Decoder) {}
}

/// Every key of an object, also those that this package doesn't know.
struct AnyKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }

    init(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension Data {
    /// Where the answer starts in what a command printed; nil when it has none. The last one counts: the scripts of a
    /// deploy print there first. The values inside a result are indented further, so only an answer starts like this.
    fileprivate var startOfAnswer: Index? { range(of: Data("{\n  \"status\": \"".utf8), options: .backwards)?.lowerBound }

    /// What a command printed before its answer, such as what the scripts of a deploy print.
    var beforeTheAnswer: String { String(decoding: self[..<(startOfAnswer ?? endIndex)], as: UTF8.self) }
}

/// A number, which Google can send as text: 12 or "12".
struct Number<Value: Decodable & LosslessStringConvertible>: Decodable {
    var value: Value

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        guard let text = try? container.decode(String.self) else {
            value = try container.decode(Value.self)
            return
        }
        guard let number = Value(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "\"\(text)\" is not a number")
        }
        value = number
    }
}

/// Reads what Google can leave out.
extension KeyedDecodingContainer {
    /// nil when it is missing or empty.
    func text(_ key: Key) throws -> String? { try decodeIfPresent(String.self, forKey: key)?.nilWhenEmpty }

    /// One of the names that Google chose, such as "OPEN". "STATE_UNSPECIFIED" stands for none, so it is nil too.
    func name(_ key: Key) throws -> String? {
        let name = try text(key)
        return name?.hasSuffix("_UNSPECIFIED") == true ? nil : name
    }

    /// nil when it is missing.
    func number<Value: Decodable & LosslessStringConvertible>(_ key: Key) throws -> Value? {
        try decodeIfPresent(Number<Value>.self, forKey: key)?.value
    }

    /// Empty when it is missing.
    func list<Item: Decodable>(_ key: Key) throws -> [Item] { try decodeIfPresent([Item].self, forKey: key) ?? [] }

    /// The ID, or else the one in the name. An item without an ID can't be read.
    func id(_ id: Key, orIn name: Key? = nil) throws -> String {
        if let found = try text(id) ?? name.flatMap({ try text($0) })?.idInAName { return found }
        throw DecodingError.keyNotFound(id, DecodingError.Context(codingPath: codingPath, debugDescription: "There is no ID"))
    }
}

extension String {
    /// Without the codes for a terminal, such as those of a colour.
    var withoutTerminalCodes: String { replacing(/\u{1B}\[[0-?]*[ -\/]*[@-~]/, with: "") }

    /// Google leaves out most empty values, but not all.
    var nilWhenEmpty: String? { isEmpty ? nil : self }

    /// "projects/1/apps/2/events/ID?sessionEventKey=x" has "ID"; nil when the name ends without one.
    var idInAName: String? {
        prefix { $0 != "?" }.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init)?.nilWhenEmpty
    }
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
