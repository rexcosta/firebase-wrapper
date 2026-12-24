struct CLIApps: Firebase.AppsClient {
    let cli: FirebaseCLI

    func list(in project: Firebase.Project.ID, platform: Firebase.Platform?) async throws(Firebase.Error) -> [Firebase.App] {
        let apps: [AppAnswer] = try await cli.json(["apps:list"] + [platform?.argument].compactMap { $0 }, project: project)
        return apps.map(\.app)
    }

    func sdkConfig(for app: Firebase.AppID) async throws(Firebase.Error) -> Firebase.SDKConfig {
        // The ID names the project, so this command takes none.
        let config: ConfigAnswer = try await cli.json(["apps:sdkconfig", app.platform.argument, app.description])
        return Firebase.SDKConfig(fileName: config.fileName, contents: config.fileContents)
    }
}

extension Firebase.Platform {
    /// The platform's name in the CLI.
    fileprivate var argument: String {
        switch self {
        case .apple: "IOS"
        case .android: "ANDROID"
        case .web: "WEB"
        }
    }
}

extension KeyedDecodingContainer {
    /// The ID of an app; nil when it is missing or empty. One in another form can't be read.
    func appID(_ key: Key) throws -> Firebase.AppID? {
        try text(key).map { text in
            guard let id = Firebase.AppID(text) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: self, debugDescription: "\"\(text)\" is not the ID of an app")
            }
            return id
        }
    }
}

private struct AppAnswer: Decodable {
    var app: Firebase.App

    private enum CodingKeys: CodingKey { case appId, displayName, bundleId, packageName, namespace }

    init(from decoder: any Decoder) throws {
        let answer = try decoder.container(keyedBy: CodingKeys.self)
        guard let id = try answer.appID(.appId) else {
            throw DecodingError.keyNotFound(CodingKeys.appId, DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "There is no ID"))
        }
        // In a list of every platform, Google calls it `namespace`, and a web app gets one too.
        let names: [CodingKeys] = id.platform == .web ? [] : [.bundleId, .packageName, .namespace]
        let bundleIDs = try names.compactMap { try answer.text($0) }
        app = Firebase.App(id: id, name: try answer.text(.displayName), bundleID: bundleIDs.first)
    }
}

private struct ConfigAnswer: Decodable {
    var fileName: String
    var fileContents: String
}
