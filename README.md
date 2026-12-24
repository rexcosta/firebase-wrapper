# firebase-wrapper

A Swift package that runs Google's [Firebase CLI](https://firebase.google.com/docs/cli) (`firebase`) for Mac apps. It has typed calls for the account, projects, apps, Hosting, Functions, App Distribution and Crashlytics, through `Firebase()`, and a generic layer that runs any `firebase` command, decodes its JSON and says what went wrong. The login stays with `firebase`, which keeps the token: the package never sees it.

**Status:** version 1.0.0 has every call planned for Firebase. Nothing here has run against a real `firebase`: the commands, and the shapes of the answers, come from the source code of firebase-tools 16.0.1. Google Analytics comes later, as a product of its own.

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

## Hosting

```swift
let previews = try await firebase.hosting.deployPreview(from: folder, to: "pr-7", in: "my-app-1a2b3")
for preview in previews {
    print(preview.site, preview.url)
}
```

- **A preview** has the sites in the folder's firebase.json, each at an address of its own. It lasts 7 days, or as long as `expiresIn:` says. A deploy to the same channel replaces it.
- **Scripts:** a deploy runs the scripts that firebase.json names, as in Terminal, so deploy only folders you trust. When a script fails, the error ends with the last lines that were printed. That can be 40 lines, so give its `message` room.
- **More than the preview:** a function that a rewrite pins to the site (`pinTag`) is deployed too, for everyone. And Firebase Authentication then allows the preview's address.
- **The folder's own settings** count, as in Terminal: an alias in its `.firebaserc` wins over a project ID with the same name, and an account chosen for that folder wins over the default one.
- **The live channel:** no call deploys to it or deletes it. `firebase.cli` can run `deploy`, with `--config=` and the full path of firebase.json, without symbolic links: otherwise the CLI misses an account chosen for that folder. Give it a longer `timeout:`. Run `hosting:sites:list` with the same `--config=` first: it throws when no one is logged in, while a deploy can go on with Google's application default credentials.
- **The Hosting API:** every call turns it on in the project when it is off, as the CLI does.

## Functions

```swift
for line in try await firebase.functions.logs(in: "my-app-1a2b3", functions: ["newOrder"]) {
    print(line.date, line.message)
}
```

- **Logs** come newest first, 30 lines at most. `limit:` can ask for up to 1000. There can be fewer lines, also when Google has more: the CLI asks only once.
- **`list(in:)`** gives every deployed function. When Google can't reach a region, the CLI leaves its functions out without a word. A project that never had functions can throw, because Google's API for them is off there.
- **Environment variables** are in the CLI's answer, but the package never reads them: people keep secrets there.

## App Distribution

```swift
let release = try await firebase.appDistribution.distribute(
    build, to: "1:1234567890:ios:321abc456def7890", releaseNotes: "Starts faster", groups: ["qa-team"]
)
print(release.version, release.testingURL)
```

- **The build** is an .ipa, .apk or .aab. The app needs App Distribution first: press "Get started" on its page in the Firebase console, once.
- **Who gets it:** testers go by their emails, and groups by their aliases, such as "qa-team". With neither, the build is only uploaded.
- **When it can't be sent,** the build is there all the same, and the error says so. After a cancel or a time limit it can be there too. Calling again does no harm: the same build isn't added twice.
- **Progress:** there is none to show, because the CLI doesn't give any.
- **The Cloud Resource Manager API:** `testers` and `groups` turn it on in the project when it is off, as the CLI does.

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
struct Database: Decodable {
    var name: String
}

let databases: [Database] = try await firebase.cli.json(["firestore:databases:list"], project: "my-app-1a2b3")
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
| `longTimeout` | 30 minutes | `deployPreview`, `distribute` and `uploadSymbols` |

Times are in seconds. A time under 1 second, or NaN, becomes 1 second, and `.infinity` means no limit. A command that is cancelled or runs out of time is stopped, with the programs it started. They get 2 seconds to clean up.

## Testing your own code

Pass your code the area it needs, such as `any Firebase.FunctionsClient`, and in its tests pass a fake that conforms to that one protocol. The models have public initializers, so a fake can make them:

```swift
struct FakeFunctions: Firebase.FunctionsClient {
    var functions: [Firebase.Function]

    func list(in project: Firebase.Project.ID) async throws(Firebase.Error) -> [Firebase.Function] {
        functions
    }

    func logs(in project: Firebase.Project.ID, functions: [String], limit: Int) async throws(Firebase.Error) -> [Firebase.LogLine] {
        []
    }
}
```

A method added to a protocol later will come with a default that throws `Firebase.Error.notSupported`, so your fakes keep compiling.

To test against `firebase`'s exact output instead, make a `FirebaseCLI` with a `CommandRunner` of your own that answers like `firebase`, and pass it to `Firebase(cli:)`.

## Use it in a project

Add the package to your `Package.swift`:

```swift
dependencies: [.package(url: "https://github.com/rexcosta/firebase-wrapper", from: "1.0.0")],
targets: [
    .target(name: "YourTarget", dependencies: [.product(name: "FirebaseWrapper", package: "firebase-wrapper")]),
]
```

`from: "1.0.0"` takes the newest `1.x` version. To follow `main` instead, use `branch: "main"`.

The command runner, `CommandRunner` and `ProcessRunner`, is part of `FirebaseWrapper`. An app that also uses gh-wrapper or jira-wrapper, which have the same runner, writes `FirebaseWrapper.CommandRunner` where it names the type.

## Tests

```sh
swift test
```

If `swift test` says it requires Xcode, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of it. The tests don't need `firebase`, Node.js or the network: a stub stands in for `firebase`.
