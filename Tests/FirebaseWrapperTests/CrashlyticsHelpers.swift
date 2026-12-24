import Foundation
@testable import FirebaseWrapper

/// What the Crashlytics tests share.
enum Crash {
    static let app: Firebase.AppID = "1:1234567890:ios:321abc456def7890"
    static let webApp: Firebase.AppID = "1:1234567890:web:99ff"
    static let option = "--app=1:1234567890:ios:321abc456def7890"
    /// 2026-12-01T09:30:00Z.
    static let date = Date(timeIntervalSince1970: 1_796_117_400)
    static let unreadable = Firebase.Error.failed("Firebase sent an answer this app cannot read")
}
