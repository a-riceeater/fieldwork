# Runs the packaged app the way a machine without developer tools would (docs/WINDOWS_PLAN.md §17):
# extracts the portable ZIP, puts only System32 on PATH, opens the sample show, screenshots it and
# exports its coordinate PDF. Fails if Fieldwork.exe exits non-zero or leaves either file missing.
#   scripts/smoke-windows-package.ps1 [-Zip path\to\Fieldwork-...-windows-x64.zip]
param(
    [string]$Zip = '',
    [string]$Work = (Join-Path ([IO.Path]::GetTempPath()) 'fieldwork-smoke')
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
if (-not $Zip) {
    $Zip = (Get-ChildItem (Join-Path $root 'apps/windows/build/x64-release/package') -Filter '*.zip' | Select-Object -First 1).FullName
}
if (-not $Zip -or -not (Test-Path $Zip)) { throw 'No package ZIP; run scripts/package-windows.ps1 first.' }

Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $Work | Out-Null
Expand-Archive $Zip -DestinationPath (Join-Path $Work 'app')
$exe = Get-ChildItem (Join-Path $Work 'app') -Recurse -Filter Fieldwork.exe | Select-Object -First 1
if (-not $exe) { throw 'Fieldwork.exe is not in the ZIP.' }

$show = Join-Path $root 'examples/first-light.fieldwork'
$screenshot = Join-Path $Work 'first-light.png'
$pdf = Join-Path $Work 'first-light.pdf'
$log = Join-Path $Work 'report.txt'

# Fieldwork.exe is a GUI program: start it in a child process with a stripped environment and wait.
$start = New-Object System.Diagnostics.ProcessStartInfo $exe.FullName
$start.UseShellExecute = $false
$start.EnvironmentVariables['PATH'] = "$env:SystemRoot\System32;$env:SystemRoot"
$start.EnvironmentVariables['FIELDWORK_PROFILE'] = Join-Path $Work 'profile'
foreach ($name in @($start.EnvironmentVariables.Keys)) {
    if ($name -match '^(QT_|QML|SWIFT|VC|VS|INCLUDE$|LIB$|LIBPATH$)') { $start.EnvironmentVariables.Remove($name) }
}

function Invoke-Fieldwork([string[]]$arguments) {
    $start.Arguments = ($arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
    $process = [System.Diagnostics.Process]::Start($start)
    if (-not $process.WaitForExit(120000)) { $process.Kill(); throw "Fieldwork.exe did not finish: $($start.Arguments)" }
    if ($process.ExitCode -ne 0) {
        if (Test-Path $log) { Get-Content $log | Write-Host }
        throw "Fieldwork.exe exited with $($process.ExitCode): $($start.Arguments)"
    }
}

Invoke-Fieldwork @('--report', $log, '--open', $show, '--screenshot', $screenshot)
Invoke-Fieldwork @('--report', $log, '--open', $show, '--export-pdf', $pdf)
Get-Content $log | Write-Host
foreach ($file in $screenshot, $pdf) {
    if (-not (Test-Path $file) -or (Get-Item $file).Length -eq 0) { throw "Missing $file" }
}
$header = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($pdf), 0, 5)
if ($header -ne '%PDF-') { throw "$pdf is not a PDF" }
Write-Host ("Packaged app opened the sample show, drew it and exported a {0:N0} KB PDF with only System32 on PATH." -f ((Get-Item $pdf).Length / 1KB))
