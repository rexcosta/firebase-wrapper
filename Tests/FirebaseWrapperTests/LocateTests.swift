import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct LocateTests {
    private let folders = FirebaseCLI.usualFolders(home: "/Users/x", nodeVersions: ["v9.11.2", "v22.1.0", "v20.10.0"])

    @Test func theUsualFoldersHaveTheNewestNodeFirst() {
        #expect(folders == [
            "/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/Users/x/.local/bin", "/Users/x/bin",
            "/Users/x/.nvm/versions/node/v22.1.0/bin", "/Users/x/.nvm/versions/node/v20.10.0/bin", "/Users/x/.nvm/versions/node/v9.11.2/bin",
            "/Users/x/.volta/bin", "/Users/x/.local/share/fnm/aliases/default/bin",
            "/Users/x/Library/Application Support/fnm/aliases/default/bin", "/Users/x/.local/share/mise/shims", "/Users/x/.asdf/shims",
            "/Users/x/Library/pnpm/bin", "/Users/x/Library/pnpm", "/Users/x/.npm-global/bin",
        ])
    }

    /// Commands run in another folder than the app, where a relative path leads nowhere.
    @Test func thePathWinsOverTheUsualFoldersExceptForItsRelativeOnes() {
        let installed: Set = ["bin/firebase", "/custom/bin/firebase", "/opt/homebrew/bin/firebase"]
        #expect(FirebaseCLI.locate(path: "bin:/usr/bin:/custom/bin", usualFolders: folders, isExecutable: installed.contains) == "/custom/bin/firebase")
    }

    @Test func anAppWithoutTheShellsPathStillFindsFirebase() {
        for folder in folders {
            #expect(FirebaseCLI.locate(path: "/usr/bin:/bin", usualFolders: folders) { $0 == "\(folder)/firebase" } == "\(folder)/firebase")
        }
        #expect(FirebaseCLI.locate(path: "", usualFolders: folders) { _ in false } == nil)
    }

    /// macOS calls a folder executable too.
    @Test func onlyAFileThatCanRunIsAProgram() throws {
        let folder = try TemporaryFolder()
        let files = FileManager.default
        let script = try folder.addScript("script", "#!/bin/sh\n")
        let text = folder.url.appending(path: "text").path
        try Data().write(to: URL(filePath: text))
        for (name, target) in [("link", script), ("folderLink", folder.url.path), ("deadLink", "/no/such/file")] {
            try files.createSymbolicLink(atPath: folder.url.appending(path: name).path, withDestinationPath: target)
        }
        let programs = ["script", "link", "text", "folderLink", "deadLink", "missing", "."].filter {
            files.isProgram(atPath: folder.url.appending(path: $0).path)
        }
        #expect(programs == ["script", "link"])
    }
}
