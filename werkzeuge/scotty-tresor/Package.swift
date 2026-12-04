// swift-tools-version:6.0
// scotty-tresor: liest und schreibt den verschlüsselten Scotty-Tresor am Mac (nur Foundation, CryptoKit, Security).
import PackageDescription

let package = Package(
    name: "scotty-tresor",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "scotty-tresor", targets: ["scotty-tresor"]),
    ],
    targets: [
        // TresorFormat.swift ist ein Symlink auf app/Kern/Tresor/TresorFormat.swift (dieselbe Datei wie in der App).
        .target(name: "TresorKern"),
        .executableTarget(name: "scotty-tresor", dependencies: ["TresorKern"]),
        .testTarget(name: "TresorKernTests", dependencies: ["TresorKern"]),
    ]
)
