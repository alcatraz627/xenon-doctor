// swift-tools-version: 5.9
import PackageDescription

// Xenon Doctor: a menu bar app that keeps two Stratos Xenon gamepads working with
// Steam and Stardew Valley on macOS, and repairs the chain with one click.
//
// SPM builds a bare binary; build.sh wraps it into XenonDoctor.app with an
// Info.plist (LSUIElement keeps it out of the Dock) and ad-hoc signs it. No XCTest
// target: the machine has Command Line Tools only, so the regression net is the
// binary's own --self-test mode.
let package = Package(
    name: "XenonDoctor",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "XenonDoctor", targets: ["XenonDoctor"]),
    ],
    targets: [
        // The shared app menu, Dock presence and translucent backdrop. A copy of
        // the claude-mac-kit sources, refreshed by that repo's scripts/kit-sync.sh.
        // Do not edit it here (see Vendor/ClaudeMacKit/VENDORED.md).
        .target(name: "ClaudeMacKit", path: "Vendor/ClaudeMacKit", exclude: ["VENDORED.md"]),
        .executableTarget(
            name: "XenonDoctor",
            dependencies: ["ClaudeMacKit"],
            path: "Sources/XenonDoctor",
            linkerSettings: [
                .linkedFramework("IOBluetooth"),
                .linkedFramework("CoreBluetooth"),
                .linkedFramework("IOKit"),
                .linkedFramework("GameController"),
                .linkedFramework("SceneKit"),
                .linkedFramework("AppKit"),
            ]
        ),
    ],
    swiftLanguageVersions: [.v5]
)
