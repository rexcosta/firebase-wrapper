import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct SymbolUploadTests {
    private let stub = StubFirebase()
    /// Any program that is there: the stub answers for it.
    private let tool = URL(filePath: "/usr/bin/true")
    private let dSYMs = [URL(filePath: "/Builds/My App.app.dSYM", directoryHint: .isDirectory), URL(filePath: "/Builds/symbols.zip")]

    /// What `upload-symbols` prints for a dSYM that it uploads, once for each architecture.
    private static func submitted(_ path: String) -> String {
        "Successfully submitted symbols for architecture arm64 with UUID 0a1b in dSYM: \(path)\n"
    }
    private static let app = submitted("/Builds/My App.app.dSYM/Contents/Resources/DWARF/My App")
    /// It unpacks an archive to a folder of its own.
    private static let kit = submitted("/var/folders/ab/T/Builds/symbols.zip.unzipped/Kit.framework.dSYM/Contents/Resources/DWARF/Kit")
    private static let both = app + kit
    /// What it says about a wrong path. It goes on with the others.
    private static let missing = "\u{1B}[33mwarning: Path does not exist: /Builds/My App.app.dSYM\u{1B}[0m\n"
    /// Its last lines, also when it uploaded nothing. The colours are always there.
    private static let finished = "\u{1B}[33mwarning: Skipping Apple dSYM: libswiftCore.dylib\u{1B}[0m\n\u{1B}[32mSuccessfully uploaded Crashlytics symbols\u{1B}[0m\n"

    private func upload(_ answer: StubFirebase.Answer = .text(both + finished), for platform: Firebase.ApplePlatform = .iOS) async throws {
        stub.answers = [.fixture("sdkconfig"), answer]
        try await stub.firebase.crashlytics.uploadSymbols(dSYMs, for: Crash.app, platform: platform, tool: tool)
    }

    @Test(arguments: [(Firebase.ApplePlatform.iOS, "ios"), (.macOS, "mac"), (.tvOS, "tvos"), (.watchOS, "watchos"), (.visionOS, "xros")])
    func theToolGetsTheAppsPlistAndTheSymbols(platform: Firebase.ApplePlatform, name: String) async throws {
        try await upload(for: platform)
        #expect(stub.arguments.first == ["apps:sdkconfig", "IOS", "1:1234567890:ios:321abc456def7890", "--json", "--debug"])
        let call = try #require(stub.calls.last)
        let plist = call.command.folder.appending(path: "GoogleService-Info.plist").path
        #expect(stub.calls.count == 2 && call.command.executable == "/usr/bin/true")
        #expect(call.command.arguments == ["-gsp", plist, "-p", name, "--", "/Builds/My App.app.dSYM", "/Builds/symbols.zip"])
        #expect(call.command.timeout == 30 * 60)
        #expect(call.files["GoogleService-Info.plist"]?.contains("<string>com.example.app</string>") == true)
        #expect(!FileManager.default.fileExists(atPath: call.command.folder.path))
    }

    /// The tool passes over a path without symbols. It says that it was successful, and ends with 0.
    @Test(arguments: [
        (StubFirebase.Answer.text(missing + kit + finished), "upload-symbols found no symbols in /Builds/My App.app.dSYM"),
        (.text(app + finished), "upload-symbols found no symbols in /Builds/symbols.zip"),
        (.text(submitted("/Builds/My App.app.dSYM.old/Contents/Resources/DWARF/My App") + kit + finished),
         "upload-symbols found no symbols in /Builds/My App.app.dSYM"),
        (.text("\u{1B}[31merror: Invalid platform name (xros). Valid platform names are: 'ios', 'mac'\u{1B}[0m\n" + both + finished),
         "Invalid platform name (xros). Valid platform names are: 'ios', 'mac'"),
        (.text(both, exitCode: 6), "upload-symbols stopped with code 6"),
    ])
    func anUploadThatDidNotHappenIsAnError(answer: StubFirebase.Answer, words: String) async {
        await #expect(throws: Firebase.Error.failed(words)) { try await upload(answer) }
    }

    /// The tool prints the whole error of macOS, over several lines. The reason is deep inside it.
    @Test(arguments: [
        // It has tried for about 17 minutes.
        (NSError(domain: "FIRCLSNetworkError", code: -6, userInfo: ["retryLimit": 10]), "Firebase can't be reached"),
        (NSError(domain: "FIRCLSNetworkError", code: -5, userInfo: ["type": 2, "status_code": 403, "content_type": "application/json"]),
         "Google refused the request (HTTP 403)"),
        (NSError(domain: NSURLErrorDomain, code: -1202, userInfo: [
            NSLocalizedDescriptionKey: "The certificate for “firebase.example” is invalid.",
            NSUnderlyingErrorKey: NSError(domain: "FIRCLSNetworkError", code: -1),
        ]), "Failed uploading cSYMs due to error: The certificate for “firebase.example” is invalid."),
        (NSError(domain: "FIRCLSNetworkError", code: -1),
         "Failed uploading cSYMs due to error: Failed to submit cSYM for architecture arm64 with uuid 0a1b in dSYM: /Builds/My App.app.dSYM"),
    ])
    func aFailedUploadSaysItsReason(reason: NSError, words: String) async {
        let submit = NSError(domain: "com.crashlytics.mac.error-domain.submit-csym", code: 0, userInfo: [
            NSLocalizedFailureReasonErrorKey: "Failed to submit cSYM for architecture arm64 with uuid 0a1b in dSYM: /Builds/My App.app.dSYM",
            NSUnderlyingErrorKey: reason,
        ])
        let error = NSError(domain: "com.google.firebase.crashlytics.FIRCLSCompoundOperation.error", code: 4_294_967_293, userInfo: [
            "com.google.firebase.crashlytics.FIRCLSCompoundOperation.error.user-info-key.underlying-errors": NSArray(object: submit),
        ])
        let printed = ["Failed uploading cSYMs due to error", "Could not complete submission of dSYM at /Builds/My App.app.dSYM"].map {
            "\u{1B}[31merror: \($0): \(error)\u{1B}[0m\n"
        }
        await #expect(throws: Firebase.Error.failed(words)) { try await upload(.text(Self.kit + printed.joined(), exitCode: 8)) }
    }

    @Test(arguments: [
        ([NSLocalizedFailureReasonErrorKey: "Failed to generate cSYMs for architectures: arm64"], "Failed to generate cSYMs for architectures: arm64"),
        // An error without words stays as it is.
        ([:], #"Error Domain=com.crashlytics.mac.error-domain.generate-csym-operation Code=1 "(null)""#),
    ])
    func aDSYMThatCannotBeReadIsNamedInTheError(info: [String: String], words: String) async {
        let error = NSError(domain: "com.crashlytics.mac.error-domain.generate-csym-operation", code: 1, userInfo: info)
        let start = "Could not complete submission of dSYM at /Builds/My App.app.dSYM: "
        await #expect(throws: Firebase.Error.failed(start + words)) {
            try await upload(.text("\u{1B}[31merror: \(start)\(error)\u{1B}[0m\n", exitCode: 8))
        }
    }

    @Test(arguments: [
        ("/Builds/App.app.dSYM", "/Builds/App.app.dSYM/Contents/Resources/DWARF/App"),
        // A folder needs one dSYM with symbols.
        ("/Builds/App.xcarchive", "/Builds/App.xcarchive/dSYMs/App.app.dSYM/Contents/Resources/DWARF/App"),
        ("/Builds/symbols.zip", "/var/folders/ab/T/Builds/symbols.zip.unzipped/Kit.framework.dSYM/Contents/Resources/DWARF/Kit"),
        // The tool leaves "/private" and ".." out. `FileManager` gives paths with "/private".
        ("/private/tmp", "/tmp/App.app.dSYM/Contents/Resources/DWARF/App"),
        ("/Builds/old/../App.app.dSYM", "/Builds/App.app.dSYM/Contents/Resources/DWARF/App"),
        // An older tool stops at the dSYM.
        ("/Builds/App.app.dSYM", "/Builds/App.app.dSYM"),
        ("/Builds/symbols.zip", "/var/folders/ab/T///Builds/symbols.zip.unzipped/Kit.framework.dSYM"),
    ])
    func anUploadIsFoundByThePathThatTheToolPrints(path: String, printed: String) async throws {
        stub.answers = [.fixture("sdkconfig"), .text(Self.submitted(printed) + Self.finished)]
        try await stub.firebase.crashlytics.uploadSymbols([URL(filePath: path)], for: Crash.app, platform: .iOS, tool: tool)
    }

    /// In a folder or an archive, the tool only warns about a dSYM without symbols. It uploads the others, and ends with 0.
    @Test(arguments: [
        "/Builds/dSYMs/Kit.framework.dSYM does not contain DWARF content.",
        "Found a DWARF dir with no content: /Builds/dSYMs/Kit.framework.dSYM",
        "/Builds/dSYMs/Kit.framework.dSYM is not a dSYM bundle.",
        """
        Crashlytics found an invalid dSYM without any symbols at path: /Builds/dSYMs/Kit.framework.dSYM. This will result in missing \
        stack frames for that library in Crashlytics.
        """,
    ])
    func aDSYMWithoutSymbolsInAFolderIsAnError(warning: String) async {
        let words = "upload-symbols found no symbols in /Builds/dSYMs/Kit.framework.dSYM"
        await #expect(throws: Firebase.Error.failed(words)) {
            try await upload(.text("\u{1B}[33mwarning: \(warning)\u{1B}[0m\n" + Self.both + Self.finished))
        }
    }

    /// One path can end with another. Only the longer one was uploaded here.
    @Test(arguments: [
        ("/Builds/App.dSYM", "/old/Builds/App.dSYM", "/old/Builds/App.dSYM/Contents/Resources/DWARF/App"),
        ("/Builds/symbols.zip", "/old/Builds/symbols.zip", "/var/folders/ab/T/old/Builds/symbols.zip.unzipped/Kit.dSYM/Contents/Resources/DWARF/Kit"),
    ])
    func aPathIsNotTakenForALongerOne(path: String, longer: String, printed: String) async {
        stub.answers = [.fixture("sdkconfig"), .text(Self.submitted(printed) + Self.finished)]
        await #expect(throws: Firebase.Error.failed("upload-symbols found no symbols in \(path)")) {
            try await stub.firebase.crashlytics.uploadSymbols(
                [longer, path].map { URL(filePath: $0) }, for: Crash.app, platform: .iOS, tool: tool
            )
        }
    }

    @Test(arguments: ["/no/such/upload-symbols", "/usr/bin", "/tmp"])
    func aToolThatIsGoneIsNotInstalled(path: String) async {
        await #expect(throws: Firebase.Error.notInstalled) {
            try await stub.firebase.crashlytics.uploadSymbols(dSYMs, for: Crash.app, platform: .iOS, tool: URL(filePath: path))
        }
        #expect(stub.calls.isEmpty)
    }

    @Test func whatCannotBeUploadedRunsNothing() async throws {
        let page = try #require(URL(string: "https://example.com/App.dSYM"))
        let notAnAppleApp = "Only an Apple app has dSYMs to upload"
        let notAFile = "dSYMs and upload-symbols have to be files on this Mac"
        for (dSYMs, app, tool, words) in [
            ([], Crash.app, tool, "There are no dSYMs to upload"), (dSYMs, Crash.webApp, tool, notAnAppleApp),
            (dSYMs, "1:1234567890:android:0a1b2c", tool, notAnAppleApp), ([page], Crash.app, tool, notAFile), (dSYMs, Crash.app, page, notAFile),
        ] as [([URL], Firebase.AppID, URL, String)] {
            await #expect(throws: Firebase.Error.failed(words)) {
                try await stub.firebase.crashlytics.uploadSymbols(dSYMs, for: app, platform: .iOS, tool: tool)
            }
        }
        #expect(stub.calls.isEmpty)
    }

    @Test func aCancelDuringTheUploadLeavesNoFolder() async {
        stub.answers = [.fixture("sdkconfig")]
        stub.answer = { throw CancellationError() }
        await #expect(throws: Firebase.Error.cancelled) {
            try await stub.firebase.crashlytics.uploadSymbols(dSYMs, for: Crash.app, platform: .iOS, tool: tool)
        }
        #expect(stub.calls.count == 2)
        #expect(stub.calls.allSatisfy { !FileManager.default.fileExists(atPath: $0.command.folder.path) })
    }
}
