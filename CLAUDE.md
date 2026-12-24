# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

Use Xcode's toolchain for every build and test. `xcode-select` points at the Command Line Tools, where SwiftPM can't find Swift Testing's `TestingMacros` plugin, so the test targets don't compile there. That failure is not a code bug.

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build --build-tests                                   # everything, tests included
swift test                                                  # all tests
swift test --filter JSONTests                               # one suite
swift test --filter 'JSONTests/noAnswerAsksForTheVersion'   # one test
```

No test runs the real `firebase` or `upload-symbols`, and none is planned. The source code of [firebase-tools 16.0.1](https://github.com/firebase/firebase-tools/tree/v16.0.1) is the only check of what the package expects of the CLI, so look there before you change a command, or how an answer is read.

## Architecture

A Swift package for macOS 14+, in Swift 6 language mode: every public type is `Sendable`, and every call uses typed throws. It has one target and product, `FirebaseWrapper`, and the test target `FirebaseWrapperTests`.

- **The runner** (`CommandRunner.swift`): `Command`, the `CommandRunner` protocol and `ProcessRunner` (swift-subprocess). Every command goes through a `CommandRunner`, which gives timeouts, cancellation and the test stub. It isn't a target of its own: SwiftPM refuses an app that uses two packages with a target of the same name, and gh-wrapper has a `CommandRunning` target.
- **Generic: `FirebaseCLI`** (`FirebaseCLI.swift`, `Settings.swift`, and the files in `CLI/` that aren't a client). `json` and `run`, for any command. It throws `Firebase.Error`, as the typed calls do. `json` also has an internal form with `files`: texts that a command reads from its folder, such as the release notes of `distribute`.
- **Typed:** `Sources/FirebaseWrapper/Firebase/` is the public API, in the `Firebase` namespace: the models, `Firebase.Error`, and one small protocol per area (`Firebase.AccountClient`, …). The types behind the protocols are in `Sources/FirebaseWrapper/CLI/` (`CLIAccount`, …). They are internal: the factory `Firebase` gives each area as `any Firebase.<Area>Client`. Crashlytics has four files in `Firebase/`, and its answers are read in `CLI/CrashAnswers.swift`. A model never becomes `Decodable` itself, because that would be public: an internal type reads the answer and holds the model.

### What a command gets

`FirebaseCLI.execute` runs every command, `firebase --version` too:

- in a new folder (`WorkFolder`) that only the person can read, with `{}` as its firebase.json, and the log. The folder is gone when the command ends, also after an error or a cancel. So calls can run at the same time;
- with changes to the app's own environment (`FirebaseCLI.environment`): a PATH to Node.js, plain words, the path of the log, and the experiment that shows the hidden Crashlytics commands. An empty `FIREBASE_TOKEN`, and a `GOOGLE_APPLICATION_CREDENTIALS` that names no file, keep other logins out. An empty `DEBUG` keeps the CLI's debug lines out of what it prints: `logout` has the token in one of them;
- with `--project=`, `--json` and `--debug` after its own options. A command that answers in words (`run`) gets only the project.

`deploy` and `hosting:channel:deploy` run a project's scripts (`runsScripts`). They get no `--debug`, because the scripts would get it too, and they keep Google's application default credentials and the app's own `DEBUG`, because the scripts may need them. So a deploy can't tell that a login is missing, and `deployPreview` runs `hosting:sites:list` first. Both of its commands get the folder's `--config`, because the CLI can remember another account for that folder. It does so by the folder's real path, so the package takes that one, from `realpath`.

A command that is cancelled or runs out of time gets SIGTERM, and so do the programs it started. Those that go on get SIGKILL 2 seconds later, from `ProcessRunner.endGroup`: swift-subprocess does that only while the command itself runs.

`uploadSymbols` is the only call that runs another program, Google's `upload-symbols`. `FirebaseCLI.inFolder` gives it such a folder too, and translates its errors as for `firebase`.

### How a failure is read

- **An answer** is the last `{"status": …}` that was printed (`Answer`). It counts, whatever the exit code is. When it is an error, `Firebase.Error(words:log:)` says which one. Some words leave out the reason, or say that the login has ended when the Mac was only offline: then the last reason in the log counts. An entry of the log can have several lines: one that doesn't start with a level, such as "[debug] ", goes on with the entry before it.
- **No answer, or a command in words that failed:** `failure(of:to:words:)` first looks for a missing Node.js, and for the words about an old Node.js or CLI. Then it asks for the version, because an old `firebase` often doesn't say that it doesn't know a command. Only then do the words count. Without an answer in JSON, they are only on standard error: standard output can have a script's. There they follow "Error: ", or "error: " at the start of a line when an option or an argument is wrong.
- **A script of a deploy:** the CLI says only its exit code. `Firebase.Error(script:before:standardError:)` adds the last lines of both outputs, for `json` and `run`. Of a stack trace it takes only the first line, because the reason stands above it. A script can print anything, so its words never decide which error it is.
- **`distribute`** uploads the build, waits until Google has read it, then saves the notes and sends it. When a later step fails, the error says that the build is there. The CLI's words tell the step (`reasonAfterTheUpload`): "Failed to upload release" can be about the wait, or about a build that Google refused.
- **`upload-symbols`** says that it was successful also when it uploaded nothing. Only its lines about an upload count, and there has to be one for each path. It prints a path without "/private" and "..", so it gets them in that form. In a folder or an archive, it only warns about a dSYM without symbols: that is an error too. Its own errors can have a whole `NSError` in them, over several lines, and `failure(_:)` takes the reason from there.

A client in `CLI/`:

- takes only the CLI's own words for a success. Anything else is `Firebase.Error.unreadable()`;
- checks its values before anything runs, also before the first of two commands. `json` and `run` check the project, and a `CrashFilter` its own names. Every other ID or name goes through `checkedID` (`CLI/IDs.swift`): `firebase` takes a blank one for none, and one that starts with "-" for an option. It puts most of them into an address or a filter as they are, where "..", "&" or "*" means something else. `inAddress: false` is for a value that goes into neither, such as a target or an email. A value that the error has to name becomes `failed`, not `notFound`;
- leaves the decoding to `json`, and throws a `DecodingError` in `init(from:)` for a value that a model must have. Nothing is left out of a list in silence.

### To grow the API

- A new area is a protocol, a `CLI…` type, a property of `Firebase`, and its cases in `CancellingTests`.
- A method added to an existing protocol gets a default in a protocol extension that throws `.notSupported("<method>")`, so apps' fakes keep compiling.
- Overloads with defaults (`apps.list(in:)`) are extension methods with fewer parameters. One with the requirement's full signature would become its default implementation, and call itself.
- A new error case needs its `message`, its place in `isSetupProblem`, an arm in the hand-written `==` (it ignores `underlying`), and its words in `Firebase.Error(words:)`.
- A new limit, such as a timeout, is a field of `Firebase.Settings` with today's value as its default, not a `static let`. For a time limit, its `didSet` and the `init` apply `asTimeLimit`, so it is at least 1 second.

## Rules

- The package never reads, stores or passes on a token: `firebase` keeps the login. Never read the log of a command that answers in text, because `logout` writes the token there. Never run `login:list --json`, which prints the tokens of every account: `execute` refuses the commands of the login with `--json` or `--debug`.
- Never build a command from a string or run it through a shell: arguments go to `firebase` one by one. An option and its value are one argument, `--name=value`. As two, a value that starts with "-" would be an option.
- No singletons: no `static let shared`, `live` or `default` instance of a client or runner. Callers build `Firebase()` or `FirebaseCLI()` and pass them in. Plain constants, such as `Firebase.Settings.defaults`, are fine.
- Keep `README.md` and the design in step with changes to public behavior.
- Doc comments, the README and the design use short, plain sentences that say what a thing does and why. Write new ones the same way.

## Tests

Swift Testing (`@Suite`, `@Test`, `#expect`), not XCTest. No test needs `firebase`, Node.js or the network.

- **The stub:** `StubFirebase` stands in for `firebase`. `--version` gets its `version`, and every other command gets the next of `answers`, then `answer`. Tests check `arguments` exactly. `calls` also has the environment, the time limit and the files in the folder.
- **Logs:** `CLILog` makes lines as the CLI writes them. The `log` of an answer goes to the command's log.
- **Fixtures:** `Tests/FirebaseWrapperTests/Fixtures/` holds whole answers, with made-up values. `.fixture("name")` reads one. Their shapes come from the source of firebase-tools 16.0.1: none was captured from a real `firebase`.
- **Wrong IDs:** `WrongIDs` has the texts that no ID can be. Each call that takes an ID has a test with them: the error, and that nothing ran.
- **Cancelling:** each call has its case in `CancellingTests`: a cancelled task throws `.cancelled`, and the folder is gone.
- **Use from outside:** `MainActorUseTests` uses the public API only, from the main actor.

## Docs

These docs are local: `.gitignore` keeps `docs/superpowers/` and `.superpowers/` out of the repository.

- `docs/superpowers/specs/2026-12-22-firebase-wrapper-design.md`: the design, with what was decided and why. Read it before changing the public API.
- `docs/superpowers/specs/2026-12-22-firebase-wrapper-api.md`: the public declarations of all 28 calls, with their doc comments. Where it and the design differ, the design counts.
- `docs/superpowers/plans/`: the plans each step was built from. History: the code and the design are current.
- `.superpowers/sdd/`: ignored working folders of plan runs (ledgers, briefs, logs).

## PRs

- Do not use `git push` for the `main` branch. Make each change in a branch, and send the branch as a PR.
- Before you make a PR, use the `pr-description` agent. Tell the agent which checks you did.
- Show the title and the body from the agent to the user before you make the PR.
- Do not merge a PR. The user merges the PRs.
