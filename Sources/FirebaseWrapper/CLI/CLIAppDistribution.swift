import Foundation

struct CLIAppDistribution: Firebase.AppDistributionClient {
    let cli: FirebaseCLI

    func distribute(
        _ file: URL, to app: Firebase.AppID, releaseNotes: String?, testers: [String], groups: [Firebase.TesterGroup.ID]
    ) async throws(Firebase.Error) -> Firebase.Release {
        guard file.isFileURL else { throw .failed("The build has to be a file on this Mac") }
        // `firebase` splits the list, and drops what is blank.
        for tester in testers where (try? tester.checkedID(inAddress: false)) == nil { throw .failed("\"\(tester)\" can't be the email of a tester") }
        let groups = try groups.map { group throws(Firebase.Error) in try group.checkedID() }

        // The ID of the app names the project, so this command takes none.
        var arguments = ["appdistribution:distribute", file.path, "--app=\(app)"]
        var files: [String: String] = [:]
        if let notes = releaseNotes?.nilWhenEmpty {
            // As an option, `firebase` would turn a typed "\n" into a line break.
            files["release-notes.txt"] = notes
            arguments.append("--release-notes-file=release-notes.txt")
        }
        if !testers.isEmpty { arguments.append("--testers=\(testers.joined(separator: ","))") }
        if !groups.isEmpty { arguments.append("--groups=\(groups.joined(separator: ","))") }
        let answer: ReleaseAnswer = try await cli.json(arguments, files: files, timeout: cli.settings.longTimeout)
        return answer.release
    }

    func testers(in project: Firebase.Project.ID, group: Firebase.TesterGroup.ID?) async throws(Firebase.Error) -> [Firebase.Tester] {
        var arguments = ["appdistribution:testers:list"]
        if let group { arguments.append(try group.checkedID()) }
        let answer: TestersAnswer = try await cli.json(arguments, project: project)
        return (answer.testers ?? []).map(\.tester)
    }

    func groups(in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.TesterGroup] {
        let answer: GroupsAnswer = try await cli.json(["appdistribution:groups:list"], project: project)
        return (answer.groups ?? []).map(\.group)
    }
}

private struct ReleaseAnswer: Decodable {
    var release: Firebase.Release

    private enum CodingKeys: CodingKey {
        case displayVersion, buildVersion, releaseNotes, createTime, firebaseConsoleUri, testingUri, binaryDownloadUri
    }
    private struct Notes: Decodable { var text: String? }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        release = try Firebase.Release(
            version: answer.text(.displayVersion) ?? "", build: answer.text(.buildVersion) ?? "",
            notes: answer.decodeIfPresent(Notes.self, forKey: .releaseNotes)?.text?.nilWhenEmpty,
            createdAt: answer.decode(Date.self, forKey: .createTime), consoleURL: answer.decode(URL.self, forKey: .firebaseConsoleUri),
            testingURL: answer.decode(URL.self, forKey: .testingUri), downloadURL: answer.decode(URL.self, forKey: .binaryDownloadUri)
        )
    }
}

private struct TestersAnswer: Decodable { var testers: [TesterAnswer]? }

private struct TesterAnswer: Decodable {
    var tester: Firebase.Tester

    private enum CodingKeys: CodingKey { case id, name, displayName, groups, lastActivityTime }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        let groups: [String] = try answer.list(.groups)
        tester = try Firebase.Tester(
            email: answer.id(.id, orIn: .name), name: answer.text(.displayName), groups: groups.map { $0.idInAName ?? $0 },
            lastActivityAt: answer.decodeIfPresent(Date.self, forKey: .lastActivityTime)
        )
    }
}

private struct GroupsAnswer: Decodable { var groups: [GroupAnswer]? }

private struct GroupAnswer: Decodable {
    var group: Firebase.TesterGroup

    private enum CodingKeys: CodingKey { case id, name, displayName, testerCount, releaseCount, inviteLinkCount }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        group = try Firebase.TesterGroup(
            id: answer.id(.id, orIn: .name), name: answer.text(.displayName) ?? "", testerCount: answer.number(.testerCount) ?? 0,
            releaseCount: answer.number(.releaseCount) ?? 0, inviteLinkCount: answer.number(.inviteLinkCount) ?? 0
        )
    }
}
