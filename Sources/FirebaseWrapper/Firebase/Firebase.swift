/// The clients for Firebase, which run Google's own tools. Each area is given as its protocol: pass the one your code
/// needs, and its tests can pass a fake.
public struct Firebase: Sendable {
    public let account: any AccountClient
    public let projects: any ProjectsClient
    public let apps: any AppsClient
    public let hosting: any HostingClient
    public let functions: any FunctionsClient
    public let appDistribution: any AppDistributionClient
    public let crashlytics: any CrashlyticsClient
    /// The generic layer, for anything the typed calls don't cover.
    public let cli: FirebaseCLI

    /// Builds the clients for the `firebase` on this Mac.
    public init(settings: Settings = .defaults) {
        self.init(cli: FirebaseCLI(settings: settings))
    }

    /// Builds the clients over a CLI of your own, such as a stub in tests.
    public init(cli: FirebaseCLI) {
        self.cli = cli
        account = CLIAccount(cli: cli)
        projects = CLIProjects(cli: cli)
        apps = CLIApps(cli: cli)
        hosting = CLIHosting(cli: cli)
        functions = CLIFunctions(cli: cli)
        appDistribution = CLIAppDistribution(cli: cli)
        crashlytics = CLICrashlytics(cli: cli)
    }
}
