# The hands-on pass over .3du import (docs/PARITY.md): opening a .3du shows Import Drill, the
# destination is chosen in Qt's dialog, Convert runs the bundled converter, and the new show opens
# with its import report. Uses the converter's synthetic fixture (build/converter/fixtures,
# made by scripts/build-converter) copied under -Work.
#
# It moves the real pointer and types into Fieldwork, so run it only on a desktop nobody is using.
#   powershell -File apps/windows/tests/desktop/import.ps1 [-Exe path\to\Fieldwork.exe]
param(
    [string]$Exe = '',
    [string]$Work = (Join-Path ([IO.Path]::GetTempPath()) 'fieldwork-import')
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
if (-not $Exe) { $Exe = Join-Path $root 'apps/windows/build/x64-release/Fieldwork.exe' }
Import-Module (Join-Path $PSScriptRoot 'FieldworkUia.psm1') -Force -WarningAction SilentlyContinue

$fixture = Join-Path $root 'build/converter/fixtures/synthetic.3du'
if (-not (Test-Path $fixture)) { throw "No ${fixture}: build the converter and its fixture first." }
Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $Work | Out-Null
$drill = Join-Path $Work 'synthetic.3du'
Copy-Item $fixture $drill
$show = Join-Path $Work 'synthetic.fieldwork'

$script:failures = 0
function Check([bool]$ok, [string]$what) {
    if ($ok) { Write-Host "PASS  $what" } else { Write-Host "FAIL  $what"; $script:failures++ }
}
function Wait-Until([scriptblock]$condition, [int]$timeout = 6000) {
    $deadline = [DateTime]::Now.AddMilliseconds($timeout)
    do { try { if (& $condition) { return $true } } catch { }; Start-Sleep -Milliseconds 150 } while ([DateTime]::Now -lt $deadline)
    $false
}

Start-Fieldwork -Exe $Exe -Arguments @('--qt-dialogs', $drill) -Profile (Join-Path $Work 'profile') -WorkingDirectory $Work | Out-Null
try {
    $import = Wait-FwWindow 'Import Drill'
    Check ($import -ne $null) 'opening a .3du shows Import Drill'
    $convert = Find-FwElement $import 'Convert' 'Button'
    Check (-not $convert.Current.IsEnabled) 'Convert waits for a destination'

    Invoke-FwElement (Find-FwElement $import 'Choose Save as' 'Button')
    Complete-FwQtFileDialog $import 'Save the Converted Show' $Work -FileName 'synthetic.fieldwork' -Button 'Save'
    Check (Wait-Until { (Find-FwElement $import 'Save as: synthetic.fieldwork' -Timeout 300 -Optional) -ne $null }) 'the chosen destination shows in the window'
    Check (Wait-Until { (Find-FwElement $import 'Convert' 'Button').Current.IsEnabled }) 'Convert is available'

    Invoke-FwElement (Find-FwElement $import 'Convert' 'Button')
    $editor = Wait-FwWindow 'synthetic*' -Timeout 60000
    Check ($editor -ne $null) 'Convert opens the converted show'
    Check (Test-Path $show) 'the show is saved where chosen'
    $report = Find-FwElement $editor 'Imported*' -Type 'Window' -Timeout 5000 -Optional
    Check ($report -ne $null) "the import report opens over it ($(if ($report) { $report.Current.Name }))"
    $tour = Find-FwElement $editor 'Getting started*' -Type 'Window' -Timeout 500 -Optional
    if ($report) {
        Send-FwKeys 'Enter'
        Check (Wait-Until { -not (Find-FwElement $editor 'Imported*' -Type 'Window' -Timeout 200 -Optional) } 3000) 'Enter closes the report'
    }
    $tour = Find-FwElement $editor 'Getting started*' -Type 'Window' -Timeout 800 -Optional
    if ($tour) { Invoke-FwElement (Find-FwElement $tour 'Close' 'Button') }
    $summary = Get-FwValue (Find-FwElement $editor 'Field' 'Custom')
    Check ($summary -match '(\d+) performers placed' -and [int]$Matches[1] -gt 0) "the imported show has performers on the field ($summary)"
    $sets = @((Find-FwElement $editor 'Sets' 'List').FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)).Count
    Check ($sets -gt 1) "the imported show has its sets ($sets)"
    Check (-not (Get-FwWindows | Where-Object { $_.Current.Name -eq 'Import Drill' })) 'Import Drill closes'
} catch {
    Write-Host "ERROR $($_.Exception.Message)`n$($_.ScriptStackTrace)"
    $w = @(Get-FwWindows)[0]
    if ($w) { Save-FwScreenshot $w (Join-Path $Work 'failure.png') }
    $script:failures++
} finally {
    Stop-Fieldwork
    Write-Host "$script:failures check(s) failed"
}
exit [int]($script:failures -gt 0)
