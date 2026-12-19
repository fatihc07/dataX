// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "dataX",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "dataX", targets: ["dataX"])
    ],
    targets: [
        .executableTarget(
            name: "dataX",
            path: "Sources/dataX",
            linkerSettings: [
                .linkedLibrary("sqlite3")
            ]
        )
    ]
)
