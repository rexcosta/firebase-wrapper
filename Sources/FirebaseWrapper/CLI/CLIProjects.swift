struct CLIProjects: Firebase.ProjectsClient {
    let cli: FirebaseCLI

    func list() async throws(Firebase.Error) -> [Firebase.Project] {
        let projects: [ProjectAnswer] = try await cli.json(["projects:list"])
        return projects.map(\.project)
    }
}

private struct ProjectAnswer: Decodable {
    struct Resources: Decodable { var hostingSite: String? }

    var projectId: String
    var projectNumber: String?
    var displayName: String?
    var resources: Resources?

    var project: Firebase.Project {
        Firebase.Project(
            id: projectId, number: projectNumber ?? "", name: displayName?.nilWhenEmpty, defaultSite: resources?.hostingSite?.nilWhenEmpty
        )
    }
}
