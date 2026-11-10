// swift-tools-version:6.0
// TerpyKit — the pure-Swift core of Terpy. Foundation only, so it builds and tests on
// Windows and Linux (no UIKit/SwiftUI/CoreBluetooth/SwiftData). Keep it that way: hardware
// is reached only through a PuffcoTransport protocol, implemented by the app (CoreBluetooth)
// and by tests (a mock). See TERPY_MASTER_PROMPT.md §5.2.
import PackageDescription

let package = Package(
    name: "TerpyKit",
    products: [
        .library(name: "TerpyKit", targets: ["TerpyKit"]),
    ],
    targets: [
        .target(name: "TerpyKit"),
        .testTarget(name: "TerpyKitTests", dependencies: ["TerpyKit"]),
    ]
)
