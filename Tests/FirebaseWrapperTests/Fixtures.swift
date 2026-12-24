import Foundation
@testable import FirebaseWrapper

extension StubFirebase.Answer {
    /// What `firebase --json` prints: the text in Fixtures/<name>.json, with made-up values.
    static func fixture(_ name: String) -> Self {
        let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
        return Self(result: CommandResult(exitCode: 0, stdout: try! Data(contentsOf: url)))
    }
}
