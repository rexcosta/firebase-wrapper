import Testing
@testable import FirebaseWrapper

@Suite struct FirebaseErrorTests {
    @Test(arguments: [
        (Firebase.Error.notInstalled, "The Firebase tools this app needs are not installed", true),
        (.outdated("firebase 15.38.0"), "firebase 15.38.0 is too old for this app", true),
        (.loggedOut, "Not logged in to Firebase", true),
        (.timedOut, "Firebase took too long to answer", false),
        (.notFound, "Not found, or this account can't see it", false),
        (.notSupported("list(in:)"), "list(in:) is not supported", false),
        (.cancelled, "Cancelled", false),
        (.failed("Google said no"), "Google said no", false),
    ])
    func eachErrorHasWordsForPeople(error: Firebase.Error, message: String, isSetupProblem: Bool) {
        #expect(error.message == message)
        #expect(error.isSetupProblem == isSetupProblem)
    }

    @Test func errorsCompareWithoutWhatIsUnderneath() {
        #expect(Firebase.Error.failed("x", underlying: CancellationError()) == .failed("x"))
        #expect(Firebase.Error.failed("x") != .failed("y"))
        #expect(Firebase.Error.outdated("firebase 15.0.0") != .outdated("firebase 15.1.0"))
        #expect(Firebase.Error.loggedOut != .notInstalled)
    }

    @Test(arguments: [
        ("Failed to authenticate, have you run firebase login?", Firebase.Error.loggedOut),
        ("Command requires authentication, please run firebase login", .loggedOut),
        ("Authentication Error: Your credentials are no longer valid. Please run firebase login --reauth", .loggedOut),
        ("Request to https://firebase.googleapis.com/v1beta1/projects had HTTP Error: 401, Invalid credentials.", .loggedOut),
        ("Failed to make request to https://firebase.googleapis.com/v1beta1/projects", .failed("Firebase can't be reached")),
        ("Timeout reached making request to https://firebase.googleapis.com/v1beta1/projects", .timedOut),
        ("Task index 0 failed: timed out after 300000ms.", .timedOut),
        ("Request to https://firebase.googleapis.com/v1beta1/projects/x had HTTP Error: 404, Not Found", .notFound),
        ("Request to https://firebase.googleapis.com/v1beta1/projects/x had HTTP Error: 403, The caller does not have permission",
         .failed("The caller does not have permission (HTTP 403)")),
        ("HTTP Error: 502, <!DOCTYPE html>\n<html lang=en>", .failed("Google refused the request (HTTP 502)")),
        ("HTTP Error: 503, ", .failed("Google refused the request (HTTP 503)")),
        ("HTTP Error: 503, Unknown Error", .failed("Google refused the request (HTTP 503)")),
        ("Request to https://firebasecrashlytics.googleapis.com/v1alpha/x had HTTP Error: 400, Invalid filter.\nSee 'firebase crashlytics:events:list --help' for --filter syntax and examples.",
         .failed("Invalid filter. (HTTP 400)")),
        ("Invalid Crashlytics report 'topMoons' for app 1:1:ios:a.\nValid reports for this app: topIssues\nRun 'firebase crashlytics:reports:list --app 1:1:ios:a' for report descriptions.",
         .failed("Invalid Crashlytics report 'topMoons' for app 1:1:ios:a.\nValid reports for this app: topIssues")),
        ("The 'topIssues' report does not support '--issue-id'. Run 'firebase crashlytics:issues:get --app 1:1:ios:a a1' to inspect a single issue.",
         .failed("The 'topIssues' report does not support '--issue-id'.")),
        ("Invalid project id: My App.\nNote: Project id must be all lowercase.",
         .failed("Invalid project id: My App.\nNote: Project id must be all lowercase.")),
        ("Failed to list Firebase projects. See firebase-debug.log for more info.", .failed("Failed to list Firebase projects.")),
        ("Failed to list Firebase apps: Unable to parse JSON: SyntaxError: Unexpected token '<', \"<!DOCTYPE \"... is not valid JSON",
         .failed("Firebase sent an answer this app cannot read")),
        ("", .failed("firebase gave no reason")),
    ])
    func theWordsOfTheCLIBecomeAnError(words: String, expected: Firebase.Error) {
        #expect(Firebase.Error(words: words) == expected)
    }
}
