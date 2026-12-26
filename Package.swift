// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "ShopCore", platforms: [.macOS(.v15), .iOS("26.0")], targets: [
    .target(name: "ShopCore", path: "ShopList/Core"),
    .testTarget(name: "ShopCoreTests", dependencies: ["ShopCore"], path: "Tests")
])
