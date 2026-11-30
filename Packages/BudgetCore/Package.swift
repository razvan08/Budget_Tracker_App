// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "BudgetCore",
    platforms: [.iOS("26.0"), .macOS("15.0")],
    products: [
        .library(name: "BudgetCore", type: .static, targets: ["BudgetCore"])
    ],
    targets: [
        .target(name: "BudgetCore"),
        .testTarget(name: "BudgetCoreTests", dependencies: ["BudgetCore"]),
    ]
)
