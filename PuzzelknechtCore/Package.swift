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
    dependencies: [
        // SIFT (markante Bildpunkte) und schnelle Suche; ohne das große Deep-Learning-Modul
        .package(url: "https://github.com/yeatse/opencv-spm.git", exact: "5.1.0"),
    ],
    targets: [
        .target(name: "PuzzelknechtCore",
                dependencies: [.product(name: "OpenCV-NoDNN", package: "opencv-spm")],
                swiftSettings: optimize),
        .executableTarget(name: "pk-eval", dependencies: ["PuzzelknechtCore"], swiftSettings: optimize),
        .testTarget(name: "PuzzelknechtCoreTests", dependencies: ["PuzzelknechtCore"]),
    ]
)
