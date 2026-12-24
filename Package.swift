// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "firebase-wrapper",
    platforms: [.macOS(.v14)],
    products: [.library(name: "FirebaseWrapper", targets: ["FirebaseWrapper"])],
    dependencies: [.package(url: "https://github.com/swiftlang/swift-subprocess.git", from: "1.0.3")],
    targets: [
        .target(name: "FirebaseWrapper", dependencies: [.product(name: "Subprocess", package: "swift-subprocess")]),
        .testTarget(name: "FirebaseWrapperTests", dependencies: ["FirebaseWrapper"], resources: [.copy("Fixtures")]),
    ]
)
