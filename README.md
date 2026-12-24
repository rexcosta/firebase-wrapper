# firebase-wrapper

A Swift package that runs Google's [Firebase CLI](https://firebase.google.com/docs/cli) (`firebase`) for Mac apps. It has typed calls for the account, projects, apps and Crashlytics, through `Firebase()`, and a generic layer that runs any `firebase` command, decodes its JSON and says what went wrong. The login stays with `firebase`, which keeps the token: the package never sees it.

**Status:** so far it has the account, projects, apps and Crashlytics. Nothing here has run against a real `firebase`: the commands, and the shapes of the answers, come from the source code of firebase-tools 16.0.1. Hosting, Functions and App Distribution come next, with version 1.0.0, and Google Analytics after that.

## Requirements

- macOS 14 or later
- Swift 6.2 or later
- An app that isn't sandboxed: what a sandboxed app starts is sandboxed too, so `firebase` can't reach its login
- firebase-tools 16 or later, which needs Node.js 22 or later: `npm install -g firebase-tools`. The package looks for `firebase` in the app's PATH, and then where Homebrew, npm and the usual version managers put it, because an app opened in the Finder doesn't get the shell's PATH

## Example

```swift
import FirebaseWrapper

let firebase = Firebase()
do {
    for project in try await firebase.projects.list() {
        print(project.name ?? project.id)
        for app in try await firebase.apps.list(in: project.id) {
            print("- \(app.name ?? "No name"), \(app.id)")
        }
    }
} catch {
    // `error` is a Firebase.Error.
    print(error.message)
}
```

- **Errors:** every call throws a `Firebase.Error`, as a typed throw. Its `message` has words an app can show. `isSetupProblem` says whether the person has to install or update something, or log in, before anything works.
- **App IDs:** a `Firebase.AppID` can be a literal, `"1:1234567890:ios:321abc456def7890"`. A literal in another form stops the app. For text that people type, use `Firebase.AppID(text)`, which gives nil for text in another form.
- **SDK files:** `apps.sdkConfig(for:)` gives an app's GoogleService-Info.plist or google-services.json. For a web app, it gives the settings as JSON.
- **Tests of your own:** each area is a small protocol, such as `Firebase.ProjectsClient`. Pass your code the one it needs, and its tests can pass a fake.

## Logging in

A login takes two steps, so nothing has to wait for the browser:

```swift
let session = try await firebase.account.startLogIn()
// Show session.id and open session.url. The page gives the person a code.
try await firebase.account.finishLogIn(code: code)
```

- The page shows the session's ID too. Ask the person to check that it is the one your app shows.
- A wrong code ends the session, and so does a new `startLogIn()`. Then start again.
- `isAuthenticated()` and `currentAccount()` say what the CLI remembers. They can't tell when Google has ended the login since. When a call throws `loggedOut`, let the person log in again.
- The login is the whole Mac's: Terminal's `firebase` uses the same one, and `logOut()` logs it out too.

## Crashlytics

```swift
let app: Firebase.AppID = "1:1234567890:ios:321abc456def7890"
for row in try await firebase.crashlytics.report(.topIssues, for: app).rows {
    if case .issue(let issue)? = row.subject {
        print(row.counts?.events ?? 0, issue.title)
    }
}
```

- **Reports and events** are those of the last 7 days, unless a `Firebase.CrashFilter` says otherwise. It can go back almost 90 days. `reports(for:)` gives the reports that an app has.
- **100 at most:** the CLI can't read further, so a higher `limit` becomes 100.
- **Hidden commands:** `setState` and the calls for notes use commands that Google still hides. The package turns them on for its own calls only. A later `firebase` can change or drop them: then these calls fail, and the rest goes on working.
- **The Crashlytics API:** every call but `uploadSymbols` turns it on in the project when it is off, as the CLI does.
- **dSYMs:** `uploadSymbols` runs the `upload-symbols` of the Crashlytics SDK. With Swift packages it is in Xcode's derived data, in the project's `SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/`. With CocoaPods it is in `Pods/FirebaseCrashlytics/`. When a dSYM has no symbols, or a path has no dSYM, the others are uploaded all the same, and the call throws. The tool itself says then that it was successful.

## Any other command

`firebase.cli` runs the commands that have no typed call yet:

```swift
struct Function: Decodable {
    var id: String
    var region: String
}

let functions: [Function] = try await firebase.cli.json(["functions:list"], project: "my-app-1a2b3")
```

- `json` adds `--json` and decodes the answer's `result`. `run` is for commands that answer in words, and returns what they printed.
- The command comes first, then its options. An option and its value are one argument, `--name=value`: as two, a value that starts with "-" would be an option.
- Every command runs in a temporary folder of its own, so files and folders need their full paths.
- `json` refuses the commands of the login, such as `login:list` and `logout`: a token can be in their JSON or their log. Use `firebase.account`, or `run`.

## Settings

```swift
var settings = Firebase.Settings.defaults
settings.timeout = 2 * 60
let patient = Firebase(settings: settings)
```

| Setting | Default | What it is for |
|---|---|---|
| `timeout` | 60 seconds | Each command. `json` and `run` also take a `timeout:` for one call |
| `longTimeout` | 30 minutes | `uploadSymbols`, and later deploys and uploads of builds |

Times are in seconds. A time under 1 second, or NaN, becomes 1 second, and `.infinity` means no limit. A command that is cancelled or runs out of time is stopped, with the programs it started. They get 2 seconds to clean up.

## Use it in a project

Add the package to your `Package.swift`:

```swift
dependencies: [.package(url: "https://github.com/rexcosta/firebase-wrapper", branch: "main")],
targets: [
    .target(name: "YourTarget", dependencies: [.product(name: "FirebaseWrapper", package: "firebase-wrapper")]),
]
```

Follow `main` until version 1.0.0.

The command runner, `CommandRunner` and `ProcessRunner`, is part of `FirebaseWrapper`. An app that also uses gh-wrapper or jira-wrapper, which have the same runner, writes `FirebaseWrapper.CommandRunner` where it names the type.

## Tests

```sh
swift test
```

If `swift test` says it requires Xcode, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of it. The tests don't need `firebase`, Node.js or the network: a stub stands in for `firebase`.
