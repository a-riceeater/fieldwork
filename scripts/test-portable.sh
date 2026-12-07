#!/bin/sh
# Runs every portable Swift package test suite. Works on macOS, Linux and
# Windows (Git Bash) with a Swift 6 toolchain on PATH.
set -eu
root="$(cd "$(dirname "$0")/.." && pwd)"
# Shared packages never import UI or platform media frameworks (docs/WINDOWS_PLAN.md section 20).
forbidden='SwiftUI|AppKit|UIKit|Cocoa|Combine|AVFoundation|AVFAudio|AVKit|CoreAudio|QuartzCore|CoreText|PDFKit|Metal|MetalKit|RealityKit|WinUI'
if grep -rnE "^[[:space:]]*(@testable[[:space:]]+)?import[[:space:]]+([a-z]+[[:space:]]+)?($forbidden)([^A-Za-z0-9_]|\$)" \
    "$root/packages" --include='*.swift' --exclude-dir=.build; then
    echo "A shared package imports a UI framework." >&2
    exit 1
fi
for package in DrillTiming DrillCore DrillDocument FieldworkEditor DrillBridge; do
    echo "== swift test: $package"
    swift test --package-path "$root/packages/$package"
done
echo "All portable test suites passed."
