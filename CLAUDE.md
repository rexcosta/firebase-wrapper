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

No test runs the real `firebase`, and none is planned. The source code of [firebase-tools 16.0.1](https://github.com/firebase/firebase-tools/tree/v16.0.1) is the only check of what the package expects of the CLI, so look there before you change a command, or how an answer is read.

## Rules

- The package never reads, stores or passes on a token: `firebase` keeps the login. Never read the log of a command that answers in text, because `logout` writes the token there. Never run `login:list --json`, which prints the tokens of every account: `execute` refuses the commands of the login with `--json` or `--debug`.
- Never build a command from a string or run it through a shell: arguments go to `firebase` one by one. An option and its value are one argument, `--name=value`. As two, a value that starts with "-" would be an option.
- No singletons: no `static let shared`, `live` or `default` instance of a client or runner. Callers build `Firebase()` or `FirebaseCLI()` and pass them in. Plain constants, such as `Firebase.Settings.defaults`, are fine.
- Keep `README.md` and the design in step with changes to public behavior.
- Doc comments, the README and the design use short, plain sentences that say what a thing does and why. Write new ones the same way.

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
