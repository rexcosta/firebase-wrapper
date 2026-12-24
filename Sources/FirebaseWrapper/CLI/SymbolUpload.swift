import Foundation

extension CLICrashlytics {
    func uploadSymbols(
        _ dSYMs: [URL], for app: Firebase.AppID, platform: Firebase.ApplePlatform, tool: URL
    ) async throws(Firebase.Error) {
        guard app.platform == .apple else { throw .failed("Only an Apple app has dSYMs to upload") }
        guard !dSYMs.isEmpty else { throw .failed("There are no dSYMs to upload") }
        guard (dSYMs + [tool]).allSatisfy(\.isFileURL) else { throw .failed("dSYMs and upload-symbols have to be files on this Mac") }
        guard FileManager.default.isProgram(atPath: tool.path) else { throw .notInstalled }

        let config = try await CLIApps(cli: cli).sdkConfig(for: app)
        // As the tool prints a path, without "/private" and "..": `problem` looks for them there.
        let paths = dSYMs.map { ($0.path as NSString).standardizingPath }
        let result = try await cli.inFolder { folder in
            let plist = folder.appending(path: "GoogleService-Info.plist")
            try Data(config.contents.utf8).write(to: plist)
            let arguments = ["-gsp", plist.path, "-p", platform.toolName, "--"] + paths
            return try await cli.runner.run(
                Command(executable: tool.path, arguments: arguments, environment: [:], folder: folder, timeout: cli.settings.longTimeout)
            )
        }
        if let problem = Self.problem(in: result, paths: paths) { throw problem }
    }

    /// What went wrong; nil when there were symbols to upload in every path, and in every dSYM there. The tool passes over
    /// what has none: it says that it was successful, and ends with 0.
    private static func problem(in result: CommandResult, paths: [String]) -> Firebase.Error? {
        let printed = String(decoding: result.stdout, as: UTF8.self).withoutTerminalCodes
        let lines = printed.split(whereSeparator: \.isNewline)
        if let error = lines.firstIndex(where: { $0.hasPrefix("error: ") }) { return failure(lines[error...]) }
        guard result.exitCode == 0 else { return .failed("upload-symbols stopped with code \(result.exitCode)") }

        var uploaded: Set<String> = []
        for line in lines where line.hasPrefix("Successfully submitted symbols") {
            // The line ends with the path of the file with the symbols or, from an older tool, of its dSYM.
            guard let start = line.firstIndex(of: "/") else { continue }
            let file = "\(line[start...])/"
            uploaded.formUnion(paths.filter { file.hasPrefix("\($0)/") })
            // An archive's files are in a folder whose path ends with the archive's. The longest one that fits is the archive.
            if let archive = paths.filter({ file.contains("\($0).unzipped/") }).max(by: { $0.count < $1.count }) { uploaded.insert(archive) }
        }
        let missing = paths.first { !uploaded.contains($0) }
        return (missing ?? emptyDSYM(in: lines)).map { .failed("upload-symbols found no symbols in \($0)") }
    }

    /// The first dSYM without symbols in a folder or an archive; nil when there is none. The tool only warns about it.
    private static func emptyDSYM(in lines: [Substring]) -> String? {
        let warnings = [
            /warning: Crashlytics found an invalid dSYM without any symbols at path: (.+?)\. This will result in .+/,
            /warning: Found a DWARF dir with no content: (.+)/,
            /warning: (.+) does not contain DWARF content\./,
            /warning: (.+) is not a dSYM bundle\./,
        ]
        for line in lines {
            for warning in warnings {
                if let found = line.wholeMatch(of: warning) { return String(found.1) }
            }
        }
        return nil
    }

    /// What the tool's error means. `lines`: the first line of it, and all that follow. After its own words, the tool can
    /// print an error of macOS as code does: over several lines, with more errors inside. The last one with words has the
    /// reason.
    private static func failure(_ lines: ArraySlice<Substring>) -> Firebase.Error {
        let words = lines.first?.dropFirst("error: ".count) ?? ""
        guard let start = words.range(of: "Error Domain=")?.lowerBound else { return .failed(String(words)) }

        let errors = lines.joined(separator: "\n")
        if errors.contains("retryLimit=") { return .unreachable }  // The tool says this when it has tried often enough.
        if let status = errors.firstMatch(of: /status_code=([0-9]+)/) { return .refused(status: status.1) }
        // An error inside another one has "\U201c" for “, and a backslash before its quotation marks.
        let plain = errors.replacing(#"\U"#, with: #"\u"#).applyingTransform(StringTransform("Hex-Any/Java"), reverse: false) ?? errors
        let reason = plain.matches(of: /Code=-?[0-9]+ \\*"([^"\\]+)/).map(\.1).last { $0 != "(null)" }
        return .failed(String(words[..<start] + (reason ?? words[start...])))
    }
}

extension Firebase.ApplePlatform {
    fileprivate var toolName: String {
        switch self {
        case .iOS: "ios"
        case .macOS: "mac"
        case .tvOS: "tvos"
        case .watchOS: "watchos"
        case .visionOS: "xros"
        }
    }
}
