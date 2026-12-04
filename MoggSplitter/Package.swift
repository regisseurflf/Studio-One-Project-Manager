// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MoggSplitter",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "MoggKit", targets: ["MoggKit"]),
        .executable(name: "mogg-cli", targets: ["MoggCLI"]),
        .executable(name: "MoggSplitter", targets: ["MoggSplitterApp"]),
    ],
    targets: [
        // stb_vorbis (domaine public) + fine couche C : décodage Ogg Vorbis multicanal, sans dépendance externe.
        .target(name: "CStbVorbis", path: "Sources/CStbVorbis"),
        // Logique métier : parsing .mogg, décodage, écriture WAV, découpage par canal.
        .target(name: "MoggKit", dependencies: ["CStbVorbis"], path: "Sources/MoggKit"),
        // Outil en ligne de commande (même moteur que l'app) : sert à valider le décodage.
        .executableTarget(name: "MoggCLI", dependencies: ["MoggKit"], path: "Sources/MoggCLI"),
        // Application SwiftUI.
        .executableTarget(name: "MoggSplitterApp", dependencies: ["MoggKit"], path: "Sources/MoggSplitterApp"),
        .testTarget(name: "MoggKitTests", dependencies: ["MoggKit"], path: "Tests/MoggKitTests", exclude: ["Fixtures"]),
    ]
)
