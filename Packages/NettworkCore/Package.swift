// swift-tools-version: 6.0
import Foundation
import PackageDescription

let package = Package(
    name: "NettworkCore",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "NetworkModel", targets: ["NetworkModel"]),
        .library(name: "WorkspaceChangeControl", targets: ["WorkspaceChangeControl"]),
        .library(name: "Persistence", targets: ["Persistence"]),
        .library(name: "CloudSync", targets: ["CloudSync"]),
        .library(name: "ContentSafety", targets: ["ContentSafety"]),
        .library(name: "ImportExport", targets: ["ImportExport"]),
        .library(name: "FeatureContracts", targets: ["FeatureContracts"]),
        .library(name: "WorkspaceServices", targets: ["WorkspaceServices"]),
        .executable(name: "NettworkBenchmarks", targets: ["NettworkBenchmarks"]),
    ],
    targets: [
        .target(name: "NetworkModel"),
        .target(name: "WorkspaceChangeControl", dependencies: ["NetworkModel"]),
        .target(name: "Persistence", dependencies: ["NetworkModel", "WorkspaceChangeControl"]),
        .target(name: "CloudSync", dependencies: ["NetworkModel", "WorkspaceChangeControl", "Persistence"]),
        .target(name: "ContentSafety", dependencies: ["NetworkModel", "WorkspaceChangeControl"]),
        .target(name: "ImportExport", dependencies: ["NetworkModel", "WorkspaceChangeControl", "ContentSafety"]),
        .target(name: "FeatureContracts", dependencies: ["NetworkModel", "WorkspaceChangeControl", "ContentSafety", "ImportExport"]),
        .target(
            name: "WorkspaceServices",
            dependencies: [
                "NetworkModel", "WorkspaceChangeControl", "Persistence", "CloudSync", "ContentSafety", "ImportExport",
                "FeatureContracts",
            ]
        ),
        .executableTarget(name: "NettworkBenchmarks", dependencies: ["NetworkModel", "ImportExport"], path: "Benchmarks"),
    ],
    swiftLanguageModes: [.v6]
)

// Tests are kept outside the public repository, so a target is declared only when its directory is present.
let coreModules: [Target.Dependency] = [
    "NetworkModel", "WorkspaceChangeControl", "Persistence", "CloudSync", "ContentSafety", "ImportExport", "FeatureContracts",
    "WorkspaceServices",
]
package.targets += [
    "NetworkModelTests", "WorkspaceChangeControlTests", "PersistenceTests", "CloudSyncTests", "ContentSafetyTests", "ImportExportTests",
    "FeatureContractsTests", "WorkspaceServicesTests",
]
.filter { FileManager.default.fileExists(atPath: "\(Context.packageDirectory)/Tests/\($0)") }
.map { .testTarget(name: $0, dependencies: coreModules) }
