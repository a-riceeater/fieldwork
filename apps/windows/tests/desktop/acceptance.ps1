# DESIGN's acceptance demonstration in the running Windows app, driven through UI Automation
# (docs/WINDOWS_PLAN.md §15): create a 32-performer show, a line and an arc, a 16-count set, undo
# and redo, audio, two pins, playback across the set, save, reopen and the coordinate PDF.
#
# It moves the real pointer and types into Fieldwork, so run it only on a desktop nobody is using.
# Everything it writes goes under -Work; it uses a fresh settings profile there. Files are chosen in
# Qt's dialog inside the window (--qt-dialogs), steered to -Work, so no Windows file dialog opens.
#   powershell -File apps/windows/tests/desktop/acceptance.ps1 [-Exe path\to\Fieldwork.exe] [-Stage N]
param(
    [string]$Exe = '',
    [string]$Work = (Join-Path ([IO.Path]::GetTempPath()) 'fieldwork-acceptance'),
    [int]$Stage = 99,
    [switch]$KeepOpen
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
if (-not $Exe) { $Exe = Join-Path $root 'apps/windows/build/x64-release/Fieldwork.exe' }
Import-Module (Join-Path $PSScriptRoot 'FieldworkUia.psm1') -Force -WarningAction SilentlyContinue

Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $Work | Out-Null
$profileDir = Join-Path $Work 'profile'
$show = Join-Path $Work 'Acceptance.fieldwork'
$pdf = Join-Path $Work 'Acceptance.pdf'

$script:failures = 0
function Check([bool]$ok, [string]$what) {
    if ($ok) { Write-Host "PASS  $what" } else { Write-Host "FAIL  $what"; $script:failures++ }
}
# The canvas summary ("Set 2 · m5 b1. 32 performers placed, 16 selected. ...") is its UIA value.
function Describe-Canvas($window) { $f = Find-FwElement $window 'Field' -Type 'Custom' -Timeout 3000 -Optional; if ($f) { Get-FwValue $f } else { '(no field)' } }
function Dump($element) {
    foreach ($e in $element.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
        $c = $e.Current
        '{0} "{1}" - {2} [{3}] {4}' -f ($c.ControlType.ProgrammaticName -replace 'ControlType\.', ''), $c.Name, $c.HelpText, (Show-FwPatterns $e), (Get-FwValue $e)
    }
}
function Wait-Until([scriptblock]$condition, [int]$timeout = 8000) {
    $deadline = [DateTime]::Now.AddMilliseconds($timeout)
    do { try { if (& $condition) { return $true } } catch { }; Start-Sleep -Milliseconds 200 } while ([DateTime]::Now -lt $deadline)
    $false
}
# Types a value into a field and commits it with Enter, as a person would.
function Enter-FwValue($element, [string]$value) {
    $element.SetFocus()
    Set-FwValue $element $value
    Send-FwKeys 'Enter'
    Start-Sleep -Milliseconds 200
}

# A 120 BPM click with a two-second lead-in: 36 seconds of 22.05 kHz mono, a short tick on each beat.
function New-ClickTrack([string]$Path) {
    $rate = 22050; $frames = 36 * $rate
    $stream = [IO.File]::Create($Path); $w = New-Object IO.BinaryWriter $stream
    $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([int](36 + 2 * $frames)); $w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt '))
    $w.Write([int]16); $w.Write([int16]1); $w.Write([int16]1); $w.Write([int]$rate); $w.Write([int](2 * $rate)); $w.Write([int16]2); $w.Write([int16]16)
    $w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write([int](2 * $frames))
    $samples = New-Object 'int16[]' $frames
    for ($beat = 0; $beat -lt 68; $beat++) {
        $start = [int]((2.0 + 0.5 * $beat) * $rate)
        for ($i = 0; $i -lt 600 -and $start + $i -lt $frames; $i++) { $samples[$start + $i] = [int16](12000 * [Math]::Sin(2 * [Math]::PI * 1000 * $i / $rate) * (1 - $i / 600)) }
    }
    $bytes = New-Object 'byte[]' (2 * $frames); [Buffer]::BlockCopy($samples, 0, $bytes, 0, $bytes.Length); $w.Write($bytes)
    $w.Close()
}
$click = Join-Path $Work 'click.wav'
New-ClickTrack $click

# Qt's in-window file dialogs (--qt-dialogs), started in the work folder: no Windows file dialog opens.
function Start-Acceptance([string[]]$Arguments = @()) {
    Start-Fieldwork -Exe $Exe -Arguments (@('--qt-dialogs') + $Arguments) -Profile $profileDir -WorkingDirectory $Work | Out-Null
}
Start-Acceptance
try {
    # 1. New Show: college football, 12 trumpets, 8 mellophones, 12 baritones; 16 measures at 120.
    $welcome = Wait-FwWindow 'Welcome to Fieldwork'
    Invoke-FwElement (Find-FwElement $welcome 'Create Show' Button)
    Set-FwValue (Find-FwElement $welcome 'Show title' Edit) 'Acceptance'
    Invoke-FwElement (Find-FwElement $welcome 'College football' RadioButton)
    Invoke-FwElement (Find-FwElement $welcome 'Continue' Button)
    foreach ($section in 'Tuba', 'Snare Drum', 'Color Guard') { Invoke-FwElement (Find-FwElement $welcome "Remove $section" Button) }
    foreach ($pair in @(@('Trumpet', 12), @('Mellophone', 8), @('Baritone', 12))) {
        Enter-FwValue (Find-FwElement $welcome "$($pair[0]) count" Edit) "$($pair[1])"
    }
    Invoke-FwElement (Find-FwElement $welcome 'Continue' Button)
    Enter-FwValue (Find-FwElement $welcome 'Tempo (BPM)' Edit) '120'
    Enter-FwValue (Find-FwElement $welcome 'Measures' Edit) '16'
    Invoke-FwElement (Find-FwElement $welcome 'Continue' Button)
    Enter-FwValue (Find-FwElement $welcome 'Sets' Edit) '1'
    Invoke-FwElement (Find-FwElement $welcome 'Create Show' Button)
    $editor = Wait-FwWindow 'Acceptance*'
    Start-Sleep -Milliseconds 800
    Check ($editor -ne $null) 'New Show opens the editor'
    $windows = @(Get-FwWindows | ForEach-Object { $_.Current.Name })
    Check ($windows.Count -eq 1) "one window after Create Show ($($windows -join ' | '))"
    if ($Stage -le 1) { Dump $editor; return }

    # 2. Close the tour, place everyone, then a line of 16 and an arc of 16 drawn on the field.
    $tour = Find-FwElement $editor 'Getting started*' -Type 'Window'
    Invoke-FwElement (Find-FwElement $tour 'Close' Button)
    Check (Wait-Until { -not (Find-FwElement $editor 'Getting started*' -Type 'Window' -Timeout 300 -Optional) }) 'Close dismisses the tour'
    Invoke-FwElement (Find-FwElement $editor 'Place All' Button)
    Check (Wait-Until { (Describe-Canvas $editor) -match '32 performers placed' }) 'Place All puts 32 performers on the field'
    $field = (Find-FwElement $editor 'Field' -Type 'Custom').Current.BoundingRectangle
    function FieldPoint([double]$fx, [double]$fy) { [pscustomobject]@{ X = [int]($field.X + $field.Width * $fx); Y = [int]($field.Y + $field.Height * $fy) } }
    # A spot on the canvas beside the field: clicking it clears the selection and focuses the field.
    # The canvas exposes each placed performer as a child with its on-screen box: click the first
    # and Shift-click the rest, as a person selecting dots would.
    function Get-Dots { @((Find-FwElement $editor 'Field' -Type 'Custom').FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) }
    function Select-Dots([string[]]$labels) {
        # The first launch after a build is slow and the field may still be fitting: wait until
        # the dots stop moving before clicking them.
        $last = ''
        for ($i = 0; $i -lt 20; ++$i) {
            $now = (Get-Dots | Select-Object -First 3 | ForEach-Object { $_.Current.BoundingRectangle.ToString() }) -join ';'
            if ($now -eq $last) { break }
            $last = $now
            Start-Sleep -Milliseconds 250
        }
        $dots = Get-Dots
        $first = $true
        foreach ($label in $labels) {
            $dot = $dots | Where-Object { $_.Current.Name -like "$label,*" } | Select-Object -First 1
            if (-not $dot) { throw "No dot $label" }
            $c = Get-FwCenter $dot
            if ($first) { Click-FwPoint $c.X $c.Y } else { Send-FwKeyDown 'Shift'; Click-FwPoint $c.X $c.Y; Send-FwKeyUp 'Shift' }
            $first = $false
        }
        Start-Sleep -Milliseconds 300
    }
    function Draw-Shape([string]$tool, $from, $to) {
        Invoke-FwElement (Find-FwElement $editor "$tool (*" TabItem)
        Drag-FwPoint $from.X $from.Y $to.X $to.Y
        Start-Sleep -Milliseconds 400
    }
    $labels = @(Get-Dots | ForEach-Object { ($_.Current.Name -split ',')[0] })
    Check ($labels.Count -eq 32) "the canvas lists 32 performers ($($labels.Count))"
    Select-Dots $labels[0..15]
    Check (Wait-Until { (Describe-Canvas $editor) -match '16 selected' }) 'clicking and Shift-clicking 16 dots selects them'
    Draw-Shape 'Line' (FieldPoint 0.25 0.62) (FieldPoint 0.75 0.62)
    Select-Dots $labels[16..31]
    Check (Wait-Until { (Describe-Canvas $editor) -match '16 selected' }) 'the other 16 are selected'
    Draw-Shape 'Arc' (FieldPoint 0.35 0.38) (FieldPoint 0.65 0.38)
    Invoke-FwElement (Find-FwElement $editor 'Select (*' TabItem)
    Save-FwScreenshot $editor (Join-Path $Work '2-line-and-arc.png')
    if ($Stage -le 2) { Dump $editor; return }

    # 3. A 16-count set, then everyone nudged 8 steps upfield: Up is 1 step, Shift+Up is 4.
    function Get-DotCenters { $map = @{}; foreach ($d in Get-Dots) { $map[($d.Current.Name -split ',')[0]] = Get-FwCenter $d }; $map }
    function Get-DotPlaces { $map = @{}; foreach ($d in Get-Dots) { $map[($d.Current.Name -split ',')[0]] = Get-FwValue $d }; $map }
    function Get-Shift($from, $to) { @($from.Keys | ForEach-Object { [pscustomobject]@{ dx = $to[$_].X - $from[$_].X; dy = $to[$_].Y - $from[$_].Y } }) }
    Invoke-FwElement (Find-FwElement $editor 'Add Set' Button)
    Invoke-FwElement (Find-FwElement $editor '16 counts' -Type 'MenuItem')
    Check (Wait-Until { (Describe-Canvas $editor) -match '^Set 2' }) 'Add Set → 16 counts makes set 2 current'
    Check ((Describe-Canvas $editor) -match '^Set 2 . m5 b1\.') 'set 2 arrives 16 counts later, at m5 b1'
    Click-FwPoint ([int]($field.X + $field.Width - 12)) ([int]($field.Y + $field.Height / 2))
    Send-FwKeys 'Ctrl+A'
    Check (Wait-Until { (Describe-Canvas $editor) -match '32 selected' }) 'Ctrl+A on the field selects all 32'
    $p0 = Get-DotCenters
    Send-FwKeys 'Up'; Start-Sleep -Milliseconds 300
    $p1 = Get-DotCenters
    Send-FwKeys 'Shift+Up', 'Shift+Up'; Start-Sleep -Milliseconds 300
    $p2 = Get-DotCenters
    Send-FwKeys 'Down'; Start-Sleep -Milliseconds 300
    $p3 = Get-DotCenters
    $one = Get-Shift $p0 $p1; $eight = Get-Shift $p0 $p3
    $step = ($one | Measure-Object dy -Average).Average
    Check ($step -lt -1 -and @($one | Where-Object { [Math]::Abs($_.dx) -gt 1 -or [Math]::Abs($_.dy - $step) -gt 1 }).Count -eq 0) "Up moves everyone one step upfield ($([Math]::Round($step, 1)) px)"
    Check (@($eight | Where-Object { [Math]::Abs($_.dx) -gt 1 -or [Math]::Abs($_.dy - 8 * $step) -gt 2 }).Count -eq 0) "Up, Shift+Up twice and Down leave everyone 8 steps upfield"
    $placesSet2 = Get-DotPlaces

    # 4. Undo and Redo from the toolbar.
    Invoke-FwElement (Find-FwElement $editor 'Undo*' Button); Start-Sleep -Milliseconds 400
    $undone = Get-DotCenters
    Check (@(Get-Shift $p3 $undone | Where-Object { [Math]::Abs($_.dy) -gt 1 }).Count -eq 32) 'Undo takes the last nudge back'
    Invoke-FwElement (Find-FwElement $editor 'Redo*' Button); Start-Sleep -Milliseconds 400
    Check (@(Get-Shift $p3 (Get-DotCenters) | Where-Object { [Math]::Abs($_.dx) -gt 1 -or [Math]::Abs($_.dy) -gt 1 }).Count -eq 0) 'Redo puts it back'
    Save-FwScreenshot $editor (Join-Path $Work '4-set-2.png')
    if ($Stage -le 4) { return }

    # 5. Audio through the in-window file dialog, then two pins: m1 b1 at 2.000 s and m5 b1 at 10.050 s.
    Invoke-FwElement (Find-FwElement $editor 'Import Audio*' Button)
    Complete-FwQtFileDialog $editor 'Import Audio' $Work -Pick 'click.wav' -Button 'Open'
    Check (Wait-Until { (Find-FwElement $editor 'Align Here' Button).Current.IsEnabled }) 'the click track imports'
    $timeline = { Find-FwElement $editor 'Timeline, *' -Type 'Slider' }
    $pinsBefore = if ((& $timeline).Current.Name -match '(\d+) audio pin') { [int]$Matches[1] } else { -1 }
    function Pin([string]$time, [int]$measure, [int]$beat) {
        Enter-FwValue (Find-FwElement $editor 'Playhead time' Edit) $time
        Set-FwValue (Find-FwElement $editor 'Measure' Edit) "$measure"
        Set-FwValue (Find-FwElement $editor 'Beat' Edit) "$beat"
        Invoke-FwElement (Find-FwElement $editor 'Align Here' Button)
        Start-Sleep -Milliseconds 400
    }
    Pin '0:02.000' 1 1
    Pin '0:10.050' 5 1
    Check (Wait-Until { (& $timeline).Current.Name -match ", $($pinsBefore + 2) audio pins" }) "Align Here twice adds two pins ($((& $timeline).Current.Name -replace '\. Click.*'))"
    Save-FwScreenshot $editor (Join-Path $Work '5-pins.png')
    if ($Stage -le 5) { return }

    # 6. Play from 8 s across the arrival of set 2 (m5 b1, 10.05 s), then pause.
    Enter-FwValue (Find-FwElement $editor 'Playhead time' Edit) '0:08.000'
    Check ((Describe-Canvas $editor) -notmatch '^Set 2 ') "before the arrival the field shows the move ($((Describe-Canvas $editor) -split '\. ' | Select-Object -First 1))"
    Invoke-FwElement (Find-FwElement $editor 'Play' Button)
    Check (Wait-Until { [double](((Get-FwValue (Find-FwElement $editor 'Playhead time' Edit)) -split ':')[-1]) -gt 10.6 } 6000) 'playback runs past the arrival'
    Invoke-FwElement (Find-FwElement $editor 'Pause' Button)
    Start-Sleep -Milliseconds 300
    Check ((Describe-Canvas $editor) -match '^Set 2') "after it the field shows set 2 ($((Describe-Canvas $editor) -split '\. ' | Select-Object -First 1))"
    if ($Stage -le 6) { return }

    # 7. Ctrl+S saves the untitled show through the in-window dialog; reopening keeps set 2 and the pins.
    Click-FwPoint ([int]($field.X + $field.Width - 12)) ([int]($field.Y + $field.Height / 2))
    Send-FwKeys 'Ctrl+S'
    Complete-FwQtFileDialog $editor 'Save Show' $Work -FileName 'Acceptance.fieldwork' -Button 'Save'
    Check (Wait-Until { Test-Path $show }) 'Ctrl+S writes Acceptance.fieldwork'
    Check (Wait-Until { -not ((Get-FwWindows)[0].Current.Name.StartsWith('*')) }) 'the title drops its unsaved mark'
    $pinsSaved = (& $timeline).Current.Name -replace '\. Click.*'
    Stop-Fieldwork
    Start-Acceptance @($show)
    $editor = Wait-FwWindow 'Acceptance*'
    Start-Sleep -Milliseconds 800
    $field = (Find-FwElement $editor 'Field' -Type 'Custom').Current.BoundingRectangle
    $tour = Find-FwElement $editor 'Getting started*' -Type 'Window' -Timeout 500 -Optional
    if ($tour) { Invoke-FwElement (Find-FwElement $tour 'Close' Button) }
    Check ((& $timeline).Current.Name -replace '\. Click.*' -eq $pinsSaved) "the reopened show has the same sets and pins ($pinsSaved)"
    Invoke-FwElement (Find-FwElement $editor 'Set 2*' -Type 'ListItem')
    Check (Wait-Until { (Describe-Canvas $editor) -match '^Set 2' }) 'set 2 opens'
    $placesReopened = Get-DotPlaces
    $moved = @($placesSet2.Keys | Where-Object { $placesSet2[$_] -ne $placesReopened[$_] })
    Check ($placesReopened.Count -eq 32 -and $moved.Count -eq 0) "every performer is where set 2 left them ($($moved -join ', '))"
    if ($Stage -le 7) { return }

    # 8. The coordinate PDF: every performer's sheet and the set charts, written through the dialog.
    Click-FwPoint ([int]($field.X + $field.Width - 12)) ([int]($field.Y + $field.Height / 2))
    Send-FwKeys 'Escape'
    Send-FwKeys 'Ctrl+Shift+E'
    $preview = $null
    Check (Wait-Until { $script:preview = Find-FwElement $editor 'Coordinate sheet preview, *' -Timeout 300 -Optional; $script:preview -and $script:preview.Current.Name -notmatch ', 0 pages' } 20000) 'the export sheet previews the PDF'
    $pages = if ($script:preview.Current.Name -match ', (\d+) page') { [int]$Matches[1] } else { 0 }
    Invoke-FwElement (Find-FwElement $editor 'Export PDF*' Button)
    Complete-FwQtFileDialog $editor 'Export Coordinates' $Work -FileName 'Acceptance.pdf' -Button 'Save'
    Check (Wait-Until { (Test-Path $pdf) -and (Get-Item $pdf).Length -gt 0 }) 'Export PDF writes Acceptance.pdf'
    $text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($pdf))
    $count = ([regex]::Matches($text, '/Type\s*/Page[^s]')).Count
    Check ($text.StartsWith('%PDF-') -and $pages -gt 32 -and $count -eq $pages) "the PDF has the $pages pages the preview showed ($count)"
} catch {
    Write-Host "ERROR $($_.Exception.Message)`n$($_.ScriptStackTrace)"
    $w = @(Get-FwWindows)[0]
    if ($w) { Save-FwScreenshot $w (Join-Path $Work 'failure.png'); Write-Host "canvas: $(Describe-Canvas $w)" }
    throw
} finally {
    if (-not $KeepOpen) { Stop-Fieldwork }
    Write-Host "$script:failures check(s) failed"
}
