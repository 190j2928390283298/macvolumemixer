// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "MixerKit",
    platforms: [.macOS("14.3")],
    products: [
        .library(name: "MixerCore", targets: ["MixerCore"]),
        .library(name: "MixerEngine", targets: ["MixerEngine"]),
        .library(name: "MotionCore", targets: ["MotionCore"]),
        .library(name: "SkinKit", targets: ["SkinKit"]),
    ],
    targets: [
        // C / Objective-C: process taps, aggregate devices and the real-time callback.
        .target(
            name: "RealtimeAudio",
            linkerSettings: [.linkedFramework("CoreAudio"), .linkedFramework("Foundation")]
        ),
        // Plain C window physics and particles, tested on any OS by scripts/test-dsp.sh.
        .target(name: "MotionCore"),
        // Plain C renderer for the whole interface, tested on any OS by scripts/test-dsp.sh.
        .target(name: "SkinKit"),
        // Pure Swift policy and persistence. No audio APIs, fully unit tested.
        .target(name: "MixerCore"),
        // Talks to Core Audio and drives RealtimeAudio according to MixerCore.
        .target(
            name: "MixerEngine",
            dependencies: ["MixerCore", "RealtimeAudio"],
            linkerSettings: [.linkedFramework("CoreAudio"), .linkedFramework("AudioToolbox"), .linkedFramework("AppKit")]
        ),
        .testTarget(name: "MixerCoreTests", dependencies: ["MixerCore"]),
    ],
    cLanguageStandard: .gnu11
)
