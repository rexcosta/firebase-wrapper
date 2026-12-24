import Foundation

/// The account, from what `firebase` prints in words: the JSON of `login:list` has the tokens of every account. Words
/// this doesn't know are never taken for success.
struct CLIAccount: Firebase.AccountClient {
    let cli: FirebaseCLI

    var isInstalled: Bool { cli.isInstalled }

    func isAuthenticated() async throws(Firebase.Error) -> Bool { try await currentAccount() != nil }

    func currentAccount() async throws(Firebase.Error) -> String? {
        let printed = try await cli.run(["login:list"])
        let mark = "Logged in as "
        if let line = printed.split(separator: "\n").first(where: { $0.hasPrefix(mark) }) {
            // JavaScript's word for a value that isn't there.
            let email = line.dropFirst(mark.count).trimmingCharacters(in: .whitespaces)
            guard !email.isEmpty, email != "undefined" else { throw .unreadable() }
            return email
        }
        guard printed.contains("No authorized accounts") else { throw .unreadable() }
        return nil
    }

    func startLogIn() async throws(Firebase.Error) -> Firebase.LoginSession {
        let lines = try await cli.run(["login"]).split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // The ID is alone in the line after these words, and the address has a line of its own too.
        guard let words = lines.firstIndex(where: { $0.contains("Take note of your session ID") }),
            let id = lines.dropFirst(words + 1).first,
            let url = lines.first(where: { $0.contains("/login?code_challenge=") }).flatMap(URL.init(string:))
        else { throw .unreadable() }
        return Firebase.LoginSession(id: id, url: url)
    }

    func finishLogIn(code: String) async throws(Firebase.Error) {
        let code = code.trimmingCharacters(in: .whitespacesAndNewlines)
        // Without a code, `firebase` starts a new login and reports success. One that starts with "-" would be an option.
        guard !code.isEmpty, !code.hasPrefix("-") else { throw .failed("This is not a login code") }
        guard try await cli.run(["login", code]).contains("Success!") else { throw .unreadable() }
    }

    func logOut() async throws(Firebase.Error) {
        let printed = try await cli.run(["logout"])
        guard ["Logged out from", "not logged in"].contains(where: printed.contains) else { throw .unreadable() }
    }
}
