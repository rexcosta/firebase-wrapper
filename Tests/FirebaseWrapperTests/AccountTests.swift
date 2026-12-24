import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct AccountTests {
    private let stub = StubFirebase()
    private var account: any Firebase.AccountClient { stub.firebase.account }

    @Test func isInstalledLooksForFirebase() {
        #expect(account.isInstalled)
        #expect(!Firebase(cli: FirebaseCLI(runner: stub, locate: { nil })).account.isInstalled)
        #expect(stub.calls.isEmpty)
    }

    @Test(arguments: [
        ("Logged in as ann@example.com\n\nOther available accounts (switch with \"firebase login:use\")\n - ben@example.com\n", "ann@example.com"),
        ("⚠  Unable to fetch the CLI MOTD and remote config.\nLogged in as ann@example.com\n", "ann@example.com"),
        ("⚠  No authorized accounts, run \"firebase login\"\n", nil),
    ] as [(String, String?)])
    func theAccountInUseIsRead(printed: String, email: String?) async throws {
        stub.answer = { .text(printed) }
        #expect(try await account.currentAccount() == email)
        #expect(try await account.isAuthenticated() == (email != nil))
        #expect(stub.arguments == [["login:list"], ["login:list"]])
    }

    @Test func startingALoginGivesTheIDAndTheAddress() async throws {
        let address = "https://auth.firebase.tools/login?code_challenge=AbC-1_x&session=5d3ab0c1-2f3e-4a5b-8c6d-7e8f9a0b1c2d&attest=eyJ.J9.a_b"
        stub.answer = {
            .text("""

                To sign in to the Firebase CLI:

                1. Take note of your session ID:

                   5D3AB

                2. Visit the URL below on any device and follow the instructions to get your code:

                   \(address)

                3. Complete the login by running:

                   firebase login <authorizationCode>

                """)
        }
        #expect(try await account.startLogIn() == Firebase.LoginSession(id: "5D3AB", url: try #require(URL(string: address))))
        #expect(stub.arguments == [["login"]])
    }

    @Test func theCodeIsTrimmedAndSent() async throws {
        stub.answer = { .text("✔  Success! Logged in as ann@example.com\n") }
        try await account.finishLogIn(code: " 4/0AbC-d_e\n")
        #expect(stub.arguments == [["login", "4/0AbC-d_e"]])
    }

    @Test(arguments: ["", " \n", "-x", " --reauth"])
    func aCodeThatWouldMeanSomethingElseIsRefused(code: String) async {
        await #expect(throws: Firebase.Error.failed("This is not a login code")) { try await account.finishLogIn(code: code) }
        #expect(stub.calls.isEmpty)
    }

    /// The CLI first prints that the credentials are no longer valid. Only its last error counts.
    @Test func aWrongCodeIsNotAMissingLogin() async {
        stub.answer = {
            .text("Authentication Error: Your credentials are no longer valid. Please run firebase login --reauth\n\n"
                + "Error: Login failed: Unable to authenticate using the provided code. Please try again.\n", exitCode: 1)
        }
        await #expect(throws: Firebase.Error.failed("Login failed: Unable to authenticate using the provided code. Please try again.")) {
            try await account.finishLogIn(code: "4/0AbC")
        }
    }

    @Test(arguments: [
        "✔  Logged out from ann@example.com\n✔  Logged out from ben@example.com\n", "No need to logout, not logged in\n",
        "⚠  Invalid refresh token for ann@example.com, did not need to deauthorize\n✔  Logged out from ann@example.com\n",
    ])
    func loggingOutIsDoneWhenTheCLISaysSo(printed: String) async throws {
        stub.answer = { .text(printed) }
        try await account.logOut()
        #expect(stub.arguments == [["logout"]])
    }

    @Test func otherWordsAreNeverTakenForSuccess() async {
        stub.answer = { .text("Something new\n") }
        let unreadable = Firebase.Error.failed("Firebase sent an answer this app cannot read")
        await #expect(throws: unreadable) { try await account.currentAccount() }
        await #expect(throws: unreadable) { try await account.startLogIn() }
        await #expect(throws: unreadable) { try await account.finishLogIn(code: "4/0AbC") }
        await #expect(throws: unreadable) { try await account.logOut() }
        for nobody in ["Logged in as \n", "Logged in as undefined\n"] {
            stub.answer = { .text(nobody) }
            await #expect(throws: unreadable) { try await account.currentAccount() }
        }
    }

    /// `firebase logout` writes the token that it revokes to its log.
    @Test func theLogOfAnAccountCommandIsNeverRead() async {
        stub.answer = {
            var answer = StubFirebase.Answer.text("\nError: Failed to list accounts. See firebase-debug.log for more info.\n", exitCode: 2)
            answer.log = CLILog.debug("Request to https://accounts.google.com/o/oauth2/revoke had HTTP Error: 400, secret")
            return answer
        }
        await #expect(throws: Firebase.Error.failed("Failed to list accounts.")) { try await account.logOut() }
    }

    /// In JSON, `login:list` has the tokens of every account. The debug lines of `logout` have the one that it revokes.
    @Test(arguments: [["login:list"], ["login", "4/0AbC"], ["login:use", "ann@example.com"], ["logout"], ["--non-interactive", "logout"]])
    func theCommandsOfTheLoginRunInWordsOnly(arguments: [String]) async {
        let refused = Firebase.Error.failed("The commands of the login run without --json and --debug, which can show a token")
        await #expect(throws: refused) { let _: String = try await stub.cli.json(arguments) }
        for option in ["--json", "-j", "--debug"] {
            await #expect(throws: refused) { try await stub.cli.run(arguments + [option]) }
        }
        #expect(stub.calls.isEmpty)
    }
}
