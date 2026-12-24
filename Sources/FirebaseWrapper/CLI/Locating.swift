import Foundation

extension FirebaseCLI {
    /// The `firebase` on this Mac; nil when it isn't there.
    static func locateOnThisMac() -> String? {
        locate(
            path: ProcessInfo.processInfo.environment["PATH"] ?? "", usualFolders: usualFoldersOnThisMac(),
            isExecutable: FileManager.default.isProgram(atPath:)
        )
    }

    /// The first `firebase` in the app's PATH, or else in the usual folders. A relative folder in the PATH is skipped:
    /// commands run in another folder than the app.
    static func locate(path: String, usualFolders: [String], isExecutable: (String) -> Bool) -> String? {
        let inPath = path.split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
        return (inPath + usualFolders).map { "\($0)/firebase" }.first(where: isExecutable)
    }

    static func usualFoldersOnThisMac() -> [String] {
        let home = NSHomeDirectory()
        let nodeVersions = try? FileManager.default.contentsOfDirectory(atPath: "\(home)/.nvm/versions/node")
        return usualFolders(home: home, nodeVersions: nodeVersions ?? [])
    }

    /// Where Homebrew, MacPorts, npm and the version managers put `firebase` and Node.js: an app opened in the Finder
    /// doesn't get the shell's PATH. `nodeVersions`: the names of nvm's folders, such as "v22.1.0". The newest comes
    /// first.
    static func usualFolders(home: String, nodeVersions: [String]) -> [String] {
        let newestFirst = nodeVersions.sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        return ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "\(home)/.local/bin", "\(home)/bin"]
            + newestFirst.map { "\(home)/.nvm/versions/node/\($0)/bin" }
            + [
                "\(home)/.volta/bin",
                // fnm: with its XDG folder, and without.
                "\(home)/.local/share/fnm/aliases/default/bin", "\(home)/Library/Application Support/fnm/aliases/default/bin",
                "\(home)/.local/share/mise/shims", "\(home)/.asdf/shims",
                // pnpm: from version 11, and before.
                "\(home)/Library/pnpm/bin", "\(home)/Library/pnpm",
                // The folder that npm's own guide suggests.
                "\(home)/.npm-global/bin",
            ]
    }
}

extension FileManager {
    /// Whether there is a program at this path. A folder is executable too.
    func isProgram(atPath path: String) -> Bool {
        var isFolder: ObjCBool = false
        return fileExists(atPath: path, isDirectory: &isFolder) && !isFolder.boolValue && isExecutableFile(atPath: path)
    }
}
