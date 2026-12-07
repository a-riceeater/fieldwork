# Runs the portable Swift test suites, builds the C ABI DLL and runs the C#
# interop smoke test. Requires the Swift for Windows toolchain and the .NET SDK.
# Native tools write progress to stderr; rely on exit codes, not ErrorActionPreference.
$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $PSScriptRoot

# Shared packages never import UI or platform media frameworks (docs/WINDOWS_PLAN.md section 20).
$forbidden = 'SwiftUI|AppKit|UIKit|Cocoa|Combine|AVFoundation|AVFAudio|AVKit|CoreAudio|QuartzCore|CoreText|PDFKit|Metal|MetalKit|RealityKit|WinUI'
$imports = Get-ChildItem "$root/packages" -Recurse -Filter *.swift |
    Where-Object { $_.FullName -notmatch '[\\/]\.build[\\/]' } |
    Select-String -Pattern "^\s*(@testable\s+)?import\s+([a-z]+\s+)?($forbidden)(\W|$)" -CaseSensitive
if ($imports) {
    $imports | ForEach-Object { Write-Host "$($_.Path):$($_.LineNumber): $($_.Line)" }
    throw 'A shared package imports a UI framework.'
}

foreach ($package in 'DrillTiming', 'DrillCore', 'DrillDocument', 'FieldworkEditor', 'DrillBridge') {
    Write-Host "== swift test: $package"
    swift test --package-path "$root/packages/$package"
    if ($LASTEXITCODE -ne 0) { throw "swift test failed for $package" }
}

Write-Host '== swift build FieldworkCore.dll (release)'
swift build -c release --product FieldworkCore --package-path "$root/packages/DrillBridge"
if ($LASTEXITCODE -ne 0) { throw 'FieldworkCore build failed' }

Write-Host '== C# interop smoke test'
dotnet run -c Release --project "$root/apps/windows/BridgeSmoke/BridgeSmoke.csproj"
if ($LASTEXITCODE -ne 0) { throw 'Interop smoke test failed' }

Write-Host 'Portable core and C ABI verified.'
