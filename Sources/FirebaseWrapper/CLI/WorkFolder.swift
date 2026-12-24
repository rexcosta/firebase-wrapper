import Foundation

/// The folder that one command runs in, so that commands can run at the same time. Only the person can read it.
///
/// `firebase` stops when it can't write its log in the folder it starts in, and an app opened in the Finder starts in
/// "/". It also looks for a firebase.json there and in the folders above, and some commands don't run without one.
struct WorkFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory
            .appending(path: "FirebaseWrapper-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        do {
            try Data("{}".utf8).write(to: url.appending(path: "firebase.json"))
        } catch {
            remove()
            throw error
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    /// The log of the command that runs in `folder`. A `firebase` that doesn't know FIREBASE_DEBUG_PATH uses this name too.
    static func log(in folder: URL) -> URL { folder.appending(path: "firebase-debug.log") }
}

extension FirebaseCLI {
    /// What a command gets on top of the app's own environment, `app`. `runsScripts`: whether it runs the scripts of a
    /// project, as a deploy does.
    static func environment(
        app: [String: String], executable: String, usualFolders: [String], folder: URL, runsScripts: Bool
    ) -> [String: String] {
        // `firebase` can be a Node.js script, and an app opened in the Finder has no PATH to Node.js.
        let path = [URL(filePath: executable).deletingLastPathComponent().path, app["PATH"] ?? ""] + usualFolders
        // Google hides the commands for the notes and the state of a Crashlytics issue behind this experiment.
        let experiments = [app["FIREBASE_CLI_EXPERIMENTS"] ?? "", "crashlyticswritecli"]
        var environment = [
            "PATH": path.filter { !$0.isEmpty }.joined(separator: ":"),
            "NO_COLOR": "1",
            "NO_UPDATE_NOTIFIER": "1",
            "FIREBASE_DEBUG_PATH": WorkFolder.log(in: folder).path(percentEncoded: false),
            "FIREBASE_CLI_EXPERIMENTS": experiments.filter { !$0.isEmpty }.joined(separator: ","),
            // The CLI would use a token in this variable instead of the login.
            "FIREBASE_TOKEN": "",
        ]
        // The scripts of a deploy may need the app's own values of these two.
        if !runsScripts {
            // No such file: logged out, the CLI would fall back to Google's application default credentials.
            environment["GOOGLE_APPLICATION_CREDENTIALS"] = folder.appending(path: "no-credentials.json").path(percentEncoded: false)
            // With any value here, the CLI prints its debug lines too, and `logout` has the token in one of them.
            environment["DEBUG"] = ""
        }
        return environment
    }
}
