import Foundation

/// A folder for one test, deleted with it.
final class TemporaryFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appending(path: "FirebaseWrapperTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    /// What a file in it says; nil when there is none.
    func text(of name: String) -> String? { try? String(contentsOf: url.appending(path: name), encoding: .utf8) }

    /// Adds a program, and gives its path.
    func addScript(_ name: String, _ script: String) throws -> String {
        let path = url.appending(path: name).path(percentEncoded: false)
        try Data(script.utf8).write(to: URL(filePath: path))
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return path
    }

    /// The process ID that a command writes to the file "pid", once it is there; nil after 5 seconds.
    func processID() async throws -> pid_t? {
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline {
            if let text = text(of: "pid"), text.hasSuffix("\n") { return pid_t(text.dropLast()) }
            try await Task.sleep(for: .milliseconds(10))
        }
        return nil
    }
}
