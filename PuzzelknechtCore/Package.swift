// swift-tools-version:5.9
import PackageDescription

// Das Erkennungsverfahren ist auch im Debug-Build rechenintensiv. Für dieses lokale Package
// wird deshalb immer optimiert übersetzt (unsafeFlags sind bei lokalen Packages erlaubt).
let optimize: [SwiftSetting] = [.unsafeFlags(["-O"], .when(configuration: .debug))]

let package = Package(
    name: "PuzzelknechtCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "PuzzelknechtCore", targets: ["PuzzelknechtCore"]),
        .executable(name: "pk-eval", targets: ["pk-eval"]),
    ],
    targets: [
        .target(name: "PuzzelknechtCore", swiftSettings: optimize),
        .executableTarget(name: "pk-eval", dependencies: ["PuzzelknechtCore"], swiftSettings: optimize),
        .testTarget(name: "PuzzelknechtCoreTests", dependencies: ["PuzzelknechtCore"]),
    ]
)
