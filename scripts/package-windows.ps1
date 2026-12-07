# Builds the Windows packages from a configured and built preset (scripts/build-windows.ps1):
# the portable ZIP and the MSI installer in apps/windows/build/<preset>/package. WiX 5 is installed
# as a .NET tool into apps/windows/build/tools on first use; its UI extension goes into WiX's
# per-user extension cache.
#   scripts/package-windows.ps1                  # ZIP and MSI
#   scripts/package-windows.ps1 -Generators ZIP
param(
    [string]$Preset = 'x64-release',
    [string[]]$Generators = @('ZIP', 'WIX')
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'apps/windows'
$build = Join-Path $app "build/$Preset"
if (-not (Test-Path (Join-Path $build 'CPackConfig.cmake'))) { throw "Build the $Preset preset first (scripts/build-windows.ps1)." }

if ($Generators -contains 'WIX') {
    $wixVersion = '5.0.2'
    $tools = Join-Path $app 'build/tools'
    $wix = Join-Path $tools 'wix.exe'
    if (-not (Test-Path $wix)) {
        dotnet tool install wix --version $wixVersion --tool-path $tools
        if ($LASTEXITCODE -ne 0) { throw 'Could not install the WiX .NET tool.' }
    }
    & $wix extension add -g "WixToolset.UI.wixext/$wixVersion" "WixToolset.Util.wixext/$wixVersion"
    if ($LASTEXITCODE -ne 0) { throw 'Could not add the WiX extensions.' }
    $env:PATH = "$tools;$env:PATH"
}

Push-Location $build
try {
    cpack -G ($Generators -join ';')
    if ($LASTEXITCODE -ne 0) { throw 'CPack failed.' }
} finally {
    Pop-Location
}
Get-ChildItem (Join-Path $build 'package') -File | ForEach-Object { '{0}  {1:N1} MB' -f $_.FullName, ($_.Length / 1MB) }
