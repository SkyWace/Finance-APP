// swift-tools-version: 5.9
import PackageDescription

// Moteur de l'application iPhone / iPad : calculs, format des donnees, chiffrement. Sans
// interface, il se teste aussi sous Linux (`swift test`), ou CryptoKit est remplace par son
// equivalent libre publie par Apple.
var dependencies: [Package.Dependency] = []
var crypto: [Target.Dependency] = []
#if os(Linux)
dependencies.append(.package(url: "https://github.com/apple/swift-crypto.git", from: "3.0.0"))
crypto.append(.product(name: "Crypto", package: "swift-crypto"))
#endif

let package = Package(
    name: "FinanceCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "FinanceCore", targets: ["FinanceCore"])],
    dependencies: dependencies,
    targets: [
        .target(name: "FinanceCore", dependencies: crypto),
        .testTarget(name: "FinanceCoreTests", dependencies: ["FinanceCore"]),
    ]
)
