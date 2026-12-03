// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sysbar",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Sysbar", targets: ["Sysbar"]),
        .executable(name: "SysbarFanHelper", targets: ["SysbarFanHelper"]),
    ],
    targets: [
        // Thin C shim: private IOReport declarations + AppleSMC reader.
        .target(
            name: "CSystemBridge",
            linkerSettings: [
                .linkedLibrary("IOReport"),
                .linkedFramework("IOKit"),
                .linkedFramework("CoreFoundation"),
            ]
        ),
        // Samplers, history and formatting. No UI, fully testable.
        .target(name: "SysbarCore", dependencies: ["CSystemBridge"]),
        // Speech to text for Dictation: whisper.cpp, Metal-accelerated, as the framework its releases ship.
        .binaryTarget(
            name: "whisper",
            url: "https://github.com/ggml-org/whisper.cpp/releases/download/b5454/whisper-b5454-xcframework.zip",
            checksum: "e57f8c48933000acabc13bb913fbe82805d483a2deff692cc6738836bd92393b"
        ),
        .executableTarget(
            name: "Sysbar",
            dependencies: ["SysbarCore", "whisper"],
            // The framework sits beside the binary in a build, and in Contents/Frameworks in the app.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path", "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        // Root launch daemon that writes fan speeds to the SMC on the app's behalf.
        .executableTarget(name: "SysbarFanHelper", dependencies: ["SysbarCore", "CSystemBridge"]),
        .testTarget(name: "SysbarCoreTests", dependencies: ["SysbarCore"]),
    ],
    swiftLanguageModes: [.v5]
)
