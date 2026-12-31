// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LapDoc",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure rules. No system calls, so every answer can be tested with made-up readings.
        .target(name: "Diagnosis"),
        // Reads the Mac. Never changes anything.
        .target(name: "SystemReader", dependencies: ["Diagnosis"]),
        // The bunny's springs and movements. Only maths, no drawing.
        .target(name: "BunnyMotion"),
        .executableTarget(name: "LapDoc", dependencies: ["Diagnosis", "SystemReader", "BunnyMotion"]),
        // A plain program instead of a test target, so it runs without Xcode or a testing framework.
        .executableTarget(
            name: "DiagnosisTests", dependencies: ["Diagnosis", "SystemReader", "BunnyMotion"],
            path: "Tests/DiagnosisTests", exclude: ["golden.json"]),
    ]
)
