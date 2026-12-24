import Foundation
import Testing
@testable import FirebaseWrapper

@Suite struct SettingsTests {
    @Test func theDefaultsAreTheDesignsLimits() {
        #expect(Firebase.Settings.defaults == Firebase.Settings())
        #expect([Firebase.Settings.defaults.timeout, Firebase.Settings.defaults.longTimeout] == [60, 1800])
    }

    @Test func aTimeUnderOneSecondIsOneSecond() {
        var settings = Firebase.Settings(timeout: 0, longTimeout: .nan)
        #expect([settings.timeout, settings.longTimeout] == [1, 1])
        settings.timeout = -.infinity
        settings.longTimeout = 0.5
        #expect([settings.timeout, settings.longTimeout] == [1, 1])
        settings.timeout = 1.5
        settings.longTimeout = .infinity
        #expect([settings.timeout, settings.longTimeout] == [1.5, .infinity])
    }

    @Test func theCLIKeepsItsSettings() {
        let settings = Firebase.Settings(timeout: 5)
        #expect(Firebase(settings: settings).cli.settings == settings)
        #expect(FirebaseCLI(settings: settings).settings == settings)
        #expect(FirebaseCLI().runner is ProcessRunner)
    }
}
