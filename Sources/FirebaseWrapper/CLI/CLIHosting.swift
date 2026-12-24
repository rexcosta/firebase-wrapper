import Foundation

struct CLIHosting: Firebase.HostingClient {
    let cli: FirebaseCLI
    /// 30 days in minutes: the CLI refuses more.
    private static let longestPreview = 30 * 24 * 60.0

    func sites(in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.Site] {
        let answer: SitesAnswer = try await cli.json(["hosting:sites:list"], project: project)
        return (answer.sites ?? []).map(\.site)
    }

    func channels(of site: Firebase.Site.ID, in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.Channel] {
        let answer: ChannelsAnswer = try await cli.json(["hosting:channel:list", "--site=\(site.checkedID())"], project: project)
        return (answer.channels ?? []).map(\.channel)
    }

    func deployPreview(
        from folder: URL, to channel: Firebase.Channel.ID, in project: Firebase.Project.ID, targets: [String], expiresIn: TimeInterval?
    ) async throws(Firebase.Error) -> [Firebase.Preview] {
        guard folder.isFileURL else { throw .failed("The folder to deploy has to be on this Mac") }
        guard let name = try? channel.asChannelName.checkedID() else { throw .failed("\"\(channel)\" can't be the name of a channel") }
        guard name.lowercased() != "live" else { throw .failed("A preview can't go to the live channel") }

        // The CLI remembers the account of a folder by its real path.
        let config = "--config=\(folder.withRealPath.appending(path: "firebase.json").path)"
        var options = [config]
        // With a target twice, the CLI would make its channel and deploy it twice, at the same time.
        var names: [String] = []
        for target in targets where !names.contains(target) {
            guard (try? target.checkedID(inAddress: false)) != nil else { throw .failed("\"\(target)\" can't be the name of a target") }
            names.append(target)
        }
        if !names.isEmpty { options.append("--only=\(names.joined(separator: ","))") }
        if let expiresIn {
            let minutes = (expiresIn / 60).rounded(.up)
            guard minutes > 0, minutes <= Self.longestPreview else { throw .failed("A preview can last from 1 minute to 30 days") }
            options.append("--expires=\(Int(minutes))m")
        }

        // The deploy runs the project's scripts first, and it can't tell that a login is missing. This can. With the
        // folder's firebase.json, it has the account and the project that the CLI takes for this folder.
        let _: Done = try await cli.json(["hosting:sites:list", config], project: project)
        let answer: [String: PreviewAnswer] = try await cli.json(
            ["hosting:channel:deploy", name] + options, project: project, timeout: cli.settings.longTimeout
        )
        // The CLI calls it a success when firebase.json has nothing for Hosting.
        guard !answer.isEmpty else { throw .failed("firebase.json has no site to deploy") }
        return answer.values.map(\.preview).sorted { ($0.site, $0.target ?? "") < ($1.site, $1.target ?? "") }
    }

    func deleteChannel(
        _ channel: Firebase.Channel.ID, of site: Firebase.Site.ID, in project: Firebase.Project.ID
    ) async throws(Firebase.Error) {
        let name = try channel.asChannelName.checkedID()
        guard name.lowercased() != "live" else { throw .failed("The live channel can't be deleted") }
        // Without `--force`, `firebase` asks. When it can't ask, it deletes nothing and says that all went well.
        let _: Done = try await cli.json(["hosting:channel:delete", name, "--site=\(site.checkedID())", "--force"], project: project)
    }
}

extension String {
    /// The name that the CLI gives a channel: "feature/login" becomes "feature-login".
    fileprivate var asChannelName: String { replacing(/[\/:_#]/, with: "-") }
}

extension URL {
    /// By the path that a program in Terminal gets for this folder: without symbolic links, and with "/private", which
    /// `resolvingSymlinksInPath()` leaves out. Unchanged when the folder isn't there.
    fileprivate var withRealPath: URL {
        guard let real = realpath(path, nil) else { return self }
        defer { free(real) }
        return URL(filePath: String(cString: real), directoryHint: .isDirectory)
    }
}

private struct SitesAnswer: Decodable { var sites: [SiteAnswer]? }

private struct SiteAnswer: Decodable {
    var site: Firebase.Site

    private enum CodingKeys: CodingKey { case id, name, defaultUrl, appId }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        site = try Firebase.Site(id: answer.id(.id, orIn: .name), url: answer.decode(URL.self, forKey: .defaultUrl), app: answer.appID(.appId))
    }
}

private struct ChannelsAnswer: Decodable { var channels: [ChannelAnswer]? }

private struct ChannelAnswer: Decodable {
    var channel: Firebase.Channel

    private enum CodingKeys: CodingKey { case id, name, url, release, expireTime }
    private struct Release: Decodable { var releaseTime: Date? }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        channel = try Firebase.Channel(
            id: answer.id(.id, orIn: .name), url: answer.decode(URL.self, forKey: .url),
            releasedAt: answer.decodeIfPresent(Release.self, forKey: .release)?.releaseTime,
            expiresAt: answer.decodeIfPresent(Date.self, forKey: .expireTime)
        )
    }
}

private struct PreviewAnswer: Decodable {
    var site: String
    var target: String?
    var url: URL
    var expireTime: Date?

    var preview: Firebase.Preview { Firebase.Preview(site: site, target: target, url: url, expiresAt: expireTime) }
}
