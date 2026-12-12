// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "NovaCore", platforms: [.iOS(.v16), .macOS(.v13)],
 products: [.library(name: "NovaCore", targets: ["NovaCore"])],
 dependencies: [.package(url: "https://github.com/jpsim/Yams.git", exact: "6.1.0")],
 targets: [.target(name: "NovaCore", dependencies: ["Yams"]),
           .testTarget(name: "NovaCoreTests", dependencies: ["NovaCore"])])
