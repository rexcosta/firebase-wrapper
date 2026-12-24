import Testing
@testable import FirebaseWrapper

@Suite struct LogTests {
    @Test(arguments: [
        ("a refused request", CLILog.refused, .failed("No permission (HTTP 403)")),
        ("a refusal that only the answer tells", CLILog.answer(CLILog.apps, 429, #"{"error":{"message":"Quota exceeded"}}"#), .failed("Quota exceeded (HTTP 429)")),
        ("a refusal without words", CLILog.answer(CLILog.apps, 502, #""<html>\n<style>a {}</style>""#), .failed("Google refused the request (HTTP 502)")),
        ("a web page about other errors", CLILog.answer(CLILog.apps, 502, #""<html>\nIt had HTTP Error: 404, x\n""#), .failed("Google refused the request (HTTP 502)")),
        ("a project that isn't there", CLILog.answer(CLILog.apps, 404), .notFound),
        ("no answer in time", CLILog.noAnswer(CLILog.apps, "AbortError: This operation was aborted"), .timedOut),
        ("no network", CLILog.noAnswer(CLILog.apps), .failed("Firebase can't be reached")),
        ("no network to renew the login", CLILog.noAnswer(CLILog.token), .failed("Firebase can't be reached")),
        ("a login that Google ended", CLILog.answer(CLILog.token, 400, method: "POST"), .loggedOut),
        ("Google in trouble while renewing the login", CLILog.answer(CLILog.token, 500, method: "POST"), .failed("Google refused the request (HTTP 500)")),
        ("the last of two", CLILog.noAnswer(CLILog.apps) + CLILog.refused, .failed("No permission (HTTP 403)")),
        ("the news failing after it", CLILog.refused + CLILog.noAnswer(CLILog.news) + CLILog.answer(CLILog.news, 503), .failed("No permission (HTTP 403)")),
        ("a reason in several lines", CLILog.debug("Request to \(CLILog.apps) had HTTP Error: 400, Invalid filter.\nIt needs a key.") + "[warn] Old\n", .failed("Invalid filter.\nIt needs a key. (HTTP 400)")),
        ("a web page in several lines", CLILog.debug("[functions] Request to \(CLILog.apps) had HTTP Error: 502, <!DOCTYPE html>\n<p>It had HTTP Error: 404, x</p>"), .failed("Google refused the request (HTTP 502)")),
        ("a request that worked", CLILog.answer(CLILog.apps, 200, #"{"apps":[{"displayName":"it had HTTP Error: 404, x"}]}"#), nil),
        ("nothing", "", nil),
    ] as [(String, String, Firebase.Error?)])
    func theLastReasonCounts(what: String, log: String, expected: Firebase.Error?) {
        #expect(Firebase.Error(log: log) == expected, "\(what)")
    }
}
