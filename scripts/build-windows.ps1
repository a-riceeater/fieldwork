# Configures, builds and tests the Qt Windows frontend from any PowerShell: it loads the MSVC x64
# environment (vcvars64) found by vswhere, then runs the CMake preset.
#   scripts/build-windows.ps1                    # x64-release, build and test
#   scripts/build-windows.ps1 -Preset x64-debug -NoTest
param(
    [string]$Preset = 'x64-release',
    [switch]$NoTest,
    [string[]]$ConfigureArgs = @()
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$app = Join-Path $root 'apps/windows'

if (-not $env:VSCMD_VER) {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
    $vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $vs) { throw 'Visual Studio with the C++ x64 tools was not found.' }
    $vcvars = Join-Path $vs 'VC/Auxiliary/Build/vcvars64.bat'
    cmd /c "`"$vcvars`" >nul 2>&1 && set" | ForEach-Object {
        if ($_ -match '^([^=]+)=(.*)$') { [Environment]::SetEnvironmentVariable($matches[1], $matches[2]) }
    }
}

Push-Location $app
try {
    cmake --preset $Preset @ConfigureArgs
    if ($LASTEXITCODE -ne 0) { throw 'CMake configure failed.' }
    cmake --build --preset $Preset
    if ($LASTEXITCODE -ne 0) { throw 'Build failed.' }
    if (-not $NoTest) {
        ctest --preset $Preset
        if ($LASTEXITCODE -ne 0) { throw 'Tests failed.' }
    }
} finally {
    Pop-Location
}
