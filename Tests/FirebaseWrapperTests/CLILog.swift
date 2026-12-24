/// Lines as firebase-tools 16.0.1 writes them to firebase-debug.log.
enum CLILog {
    static let apps = "https://firebase.googleapis.com/v1beta1/projects/my-app/iosApps"
    static let token = "https://www.googleapis.com/oauth2/v3/token"
    static let news = "https://firebase-public.firebaseio.com/cli.json"

    static func debug(_ words: String) -> String { "[debug] [2026-12-22T10:00:00.120Z] \(words)\n" }
    static func answer(_ url: String, _ status: Int, _ body: String = "[omitted]", method: String = "GET") -> String {
        debug("<<< [apiv2][status] \(method) \(url) \(status)") + debug("<<< [apiv2][body] \(method) \(url) \(body)")
    }
    static func noAnswer(_ url: String, _ error: String = "TypeError: fetch failed") -> String {
        debug(#"*** [apiv2] error from fetch(\#(url), {"headers":{},"method":"GET"}): \#(error)"#)
    }

    /// The whole end of a log, for a request that Google refused.
    static let refused = answer(apps, 403, #"{"error":{"code":403,"message":"No permission","status":"PERMISSION_DENIED"}}"#)
        + debug("Request to \(apps)?pageSize=100 had HTTP Error: 403, No permission")
        + debug("Error\n    at new FirebaseError (/opt/homebrew/lib/node_modules/firebase-tools/lib/error.js:20:9)")
        + "[error] \n[error] Error: Failed to list Firebase IOS apps. See firebase-debug.log for more info.\n"
}
