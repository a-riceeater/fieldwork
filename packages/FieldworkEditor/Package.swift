// swift-tools-version: 6.0
import PackageDescription

// The editor behind every Fieldwork frontend: selection, tools, sets, timing edits, playback state,
// Draw Next Set and the canvas snapshot. Portable Swift only: no AppKit, SwiftUI or Combine, so the
// Mac app and the Windows app (through FieldworkCore's C ABI) run the same editor.
let package = Package(
    name: "FieldworkEditor",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "FieldworkEditor", targets: ["FieldworkEditor"]),
    ],
    dependencies: [
        .package(path: "../DrillTiming"),
        .package(path: "../DrillCore"),
        .package(path: "../DrillDocument"),
    ],
    targets: [
        .target(name: "FieldworkEditor", dependencies: [
            .product(name: "DrillTiming", package: "DrillTiming"),
            .product(name: "DrillCore", package: "DrillCore"),
            .product(name: "FieldworkTour", package: "DrillCore"),
            .product(name: "DrillDocument", package: "DrillDocument"),
            .product(name: "DrillMedia", package: "DrillDocument"),
            .product(name: "DrillExport", package: "DrillDocument"),
        ]),
        .testTarget(name: "FieldworkEditorTests", dependencies: ["FieldworkEditor"]),
    ]
)
