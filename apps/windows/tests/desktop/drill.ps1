# The hands-on pass over the drill-writing rows of docs/PARITY.md: the roster (select section,
# search, label letter, symbol, Add Section), quick shapes and forms (Reverse Order, Detach), Draw
# Next Set (draft undo, Auto Route, the exit prompt), paths (holds, all paths), set fields, split
# and move counts, Project Settings, a tempo conflict and the warnings list, in the running app.
# Works on a copy of examples/first-light.fieldwork (18 performers, 4 sets, 1 audio pin) under -Work.
#
# It moves the real pointer and types into Fieldwork, so run it only on a desktop nobody is using.
#   powershell -File apps/windows/tests/desktop/drill.ps1 [-Exe path\to\Fieldwork.exe]
param(
    [string]$Exe = '',
    [string]$Work = (Join-Path ([IO.Path]::GetTempPath()) 'fieldwork-drill')
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
if (-not $Exe) { $Exe = Join-Path $root 'apps/windows/build/x64-release/Fieldwork.exe' }
Import-Module (Join-Path $PSScriptRoot 'FieldworkUia.psm1') -Force -WarningAction SilentlyContinue

Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $Work | Out-Null
$profileDir = Join-Path $Work 'profile'
$show = Join-Path $Work 'first-light.fieldwork'
Copy-Item (Join-Path $root 'examples/first-light.fieldwork') $show

$TreeScope = [System.Windows.Automation.TreeScope]
$True_ = [System.Windows.Automation.Condition]::TrueCondition
$script:failures = 0
function Check([bool]$ok, [string]$what) {
    if ($ok) { Write-Host "PASS  $what" } else { Write-Host "FAIL  $what"; $script:failures++ }
}
function Wait-Until([scriptblock]$condition, [int]$timeout = 6000) {
    $deadline = [DateTime]::Now.AddMilliseconds($timeout)
    do { try { if (& $condition) { return $true } } catch { }; Start-Sleep -Milliseconds 150 } while ([DateTime]::Now -lt $deadline)
    $false
}
function E([string]$name, [string]$type = '', [int]$timeout = 4000) { Find-FwElement $script:editor $name -Type $type -Timeout $timeout }
function Has([string]$name, [string]$type = '') { [bool](Find-FwElement $script:editor $name -Type $type -Timeout 400 -Optional) }
function Press([string]$name, [string]$type = 'Button') { Invoke-FwElement (E $name $type); Start-Sleep -Milliseconds 350 }
function Enter-FwValue($element, [string]$value) {
    $element.SetFocus()
    Set-FwValue $element $value
    Send-FwKeys 'Enter'
    Start-Sleep -Milliseconds 300
}
function Summary { Get-FwValue (E 'Field' 'Custom') }
function Selected { if ((Summary) -match '(\d+) selected') { [int]$Matches[1] } else { -1 } }
function Placed { if ((Summary) -match '(\d+) performers placed') { [int]$Matches[1] } else { -1 } }
function Shapes { if ((Summary) -match '(\d+) shapes? drawn') { [int]$Matches[1] } else { -1 } }
function UndoName { $b = Find-FwElement $script:editor 'Undo *' -Type 'Button' -Timeout 300 -Optional; if ($b) { $b.Current.Name } else { 'Nothing to undo' } }
function Undo { Invoke-FwElement (E 'Undo *' 'Button'); Start-Sleep -Milliseconds 400 }
function Children($element, $type) {
    @($element.FindAll($TreeScope::Children, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, $type))))
}
function RosterLabels { @(Children (E 'Roster' 'List') ([System.Windows.Automation.ControlType]::ListItem) | ForEach-Object { $_.Current.Name }) }
function RosterSections { @(Children (E 'Roster' 'List') ([System.Windows.Automation.ControlType]::Text) | ForEach-Object { $_.Current.Name }) }
function SetRows { @(Children (E 'Sets' 'List') ([System.Windows.Automation.ControlType]::ListItem) | ForEach-Object { $_.Current.Name }) }
function Timeline { (E 'Timeline, *' 'Slider').Current.Name }
function Dialog([string]$name) { Find-FwElement $script:editor $name -Type 'Window' -Timeout 3000 -Optional }
# Steppers take focus and step with Up and Down, as a keyboard user would.
function Step-Spinner($element, [int]$steps) {
    $element.SetFocus()
    Start-Sleep -Milliseconds 150
    for ($i = 0; $i -lt [Math]::Abs($steps); ++$i) { Send-FwKeys $(if ($steps -gt 0) { 'Up' } else { 'Down' }) }
    Start-Sleep -Milliseconds 300
}
function SetRow([string]$label) { @(SetRows | Where-Object { $_ -like "Set $label,*" })[0] }
function Choose-Set([int]$number) { Invoke-FwElement (E "Set $number,*" 'ListItem'); Start-Sleep -Milliseconds 400 }

Start-Fieldwork -Exe $Exe -Arguments @('--qt-dialogs', $show) -Profile $profileDir -WorkingDirectory $Work | Out-Null
try {
    $script:editor = Wait-FwWindow 'first-light*'
    Start-Sleep -Milliseconds 800
    $tour = Find-FwElement $script:editor 'Getting started*' -Type 'Window' -Timeout 1500 -Optional
    if ($tour) { Invoke-FwElement (Find-FwElement $tour 'Close' 'Button') }
    $field = (E 'Field' 'Custom').Current.BoundingRectangle

    # Roster: select a section, search, label letter, symbol, Add Section.
    Press 'Roster' 'TabItem'
    Press 'Select Trumpet'
    Check ((Selected) -eq 6) "Select Trumpet selects the six trumpets ($(Selected))"
    Set-FwValue (E 'Search performers' 'Edit') 'b'
    Check (Wait-Until { $l = RosterLabels; $l.Count -eq 4 -and ($l -join ',') -eq 'B1,B2,B3,B4' }) "searching b shows B1–B4 ($((RosterLabels) -join ','))"
    Set-FwValue (E 'Search performers' 'Edit') ''
    Check (Wait-Until { (RosterLabels).Count -eq 18 }) 'clearing the search shows everyone'

    Press 'Change the label letter for Mellophone'
    $letter = Dialog 'Mellophone label letter'
    Check ($letter -ne $null) 'the label letter dialog opens'
    Set-FwValue (Find-FwElement $letter 'Label letter' 'Edit') 'X'
    Invoke-FwElement (Find-FwElement $letter 'Change' 'Button')
    Check (Wait-Until { (RosterLabels) -contains 'X1' -and -not ((RosterLabels) -contains 'M1') }) 'changing the letter relabels M1–M4 as X1–X4'
    Undo
    Check (Wait-Until { (RosterLabels) -contains 'M1' }) 'undo restores M1–M4'

    $undoBefore = UndoName
    Press 'Change the symbol for Battery'
    $symbol = Dialog 'Battery symbol'
    Check ($symbol -ne $null) 'the section symbol dialog opens'
    Invoke-FwElement (Find-FwElement $symbol 'Square' -Timeout 2000)
    Start-Sleep -Milliseconds 300
    # Picking a symbol applies it and closes the dialog.
    $done = Find-FwElement $symbol 'Done' 'Button' -Timeout 300 -Optional
    if ($done) { Invoke-FwElement $done }
    Check (Wait-Until { (UndoName) -ne $undoBefore }) "choosing Square changes the Battery symbol ($(UndoName))"
    Undo

    $sections = (RosterSections).Count
    $people = (RosterLabels).Count
    Press 'Add Section'
    $add = Dialog 'Add Section'
    Check ($add -ne $null) 'Add Section opens its dialog'
    Invoke-FwElement (Find-FwElement $add 'Add' 'Button')
    # The default instrument is Trumpet, already in the show: its section grows.
    Check (Wait-Until { (RosterLabels).Count -gt $people }) "Add Section adds performers ($((RosterSections) -join ' | '))"
    Check ((Placed) -eq 18) 'the new performers start without positions'
    Undo
    Check (Wait-Until { (RosterLabels).Count -eq $people -and (RosterSections).Count -eq $sections }) 'undo removes them'
    Press 'Sets' 'TabItem'

    # Quick shapes and forms on set 1.
    Choose-Set 1
    Send-FwKeys 'Ctrl+A'
    Start-Sleep -Milliseconds 300
    $undoBefore = UndoName
    Press 'Arrange in Circle'
    Check (Wait-Until { (UndoName) -ne $undoBefore } 15000) "Arrange in Circle arranges the selection ($(UndoName))"
    Check (Wait-Until { Has 'Reverse Order' 'Button' }) 'the arranged circle is a form with Reverse Order'
    $undoBefore = UndoName
    Press 'Reverse Order'
    Check (Wait-Until { (UndoName) -ne $undoBefore }) "Reverse Order is one undoable change ($(UndoName))"
    Press 'Detach'
    Check (Wait-Until { -not (Has 'Reverse Order' 'Button') }) 'Detach leaves free dots'
    Undo; Undo; Undo
    Check (Wait-Until { (UndoName) -eq 'Nothing to undo' }) 'undo reverses the shape, the reverse and the detach'

    # Draw Next Set: a line, draft undo and redo, Auto Route.
    $sets = (SetRows).Count
    Press 'Draw Next Set'
    Press '16 counts' 'MenuItem'
    Check (Wait-Until { Has 'Draw next set' 'ToolBar' }) 'Draw Next Set › 16 counts shows the draw bar'
    Check ((SetRows).Count -eq $sets + 1) 'it adds a set to draw'
    $y = [int]($field.Y + $field.Height * 0.55)
    Drag-FwPoint ([int]($field.X + $field.Width * 0.3)) $y ([int]($field.X + $field.Width * 0.7)) $y
    Check (Wait-Until { (Shapes) -eq 1 }) "dragging draws a line ($(Summary))"
    Send-FwKeys 'Ctrl+Z'
    Check (Wait-Until { (Shapes) -eq 0 }) 'undo removes the drafted line'
    Send-FwKeys 'Ctrl+Y'
    Check (Wait-Until { (Shapes) -eq 1 }) 'redo brings it back'
    Press 'Auto Route'
    Check (Wait-Until { (Placed) -eq 18 } 15000) "Auto Route places everyone ($(Summary))"
    if (Has 'Done' 'Button') { Press 'Done' }
    Check (Wait-Until { -not (Has 'Draw next set' 'ToolBar') }) 'the draw bar closes'

    # Leaving with an unrouted shape asks first.
    Press 'Draw Next Set'
    Press '16 counts' 'MenuItem'
    Drag-FwPoint ([int]($field.X + $field.Width * 0.3)) $y ([int]($field.X + $field.Width * 0.7)) $y
    Check (Wait-Until { (Shapes) -eq 1 }) 'a second draft has a line'
    Press 'Done'
    Check ((Dialog 'Leave Draw Next Set?') -ne $null) 'Done with an unrouted shape asks first'
    Send-FwKeys 'Escape'
    Start-Sleep -Milliseconds 400
    Check ((Has 'Draw next set' 'ToolBar') -and (Shapes) -eq 1) 'Escape keeps drawing with the shape'
    Press 'Done'
    $leave = Dialog 'Leave Draw Next Set?'
    Invoke-FwElement (Find-FwElement $leave 'Discard*' 'Button')
    Check (Wait-Until { -not (Has 'Draw next set' 'ToolBar') }) 'Discard leaves Draw Next Set'

    # Set fields on set 2: label, rehearsal mark, move counts, split.
    Choose-Set 2
    Send-FwKeys 'Ctrl+Shift+A'
    Enter-FwValue (E 'Set label' 'Edit') '2A'
    Enter-FwValue (E 'Rehearsal mark' 'Edit') 'B'
    Check (Wait-Until { (SetRow '2A') -like 'Set 2A, rehearsal mark B*' }) "label and rehearsal mark commit on Enter ($(SetRow '2A'))"
    Enter-FwValue (E 'Move counts' 'Edit') '8'
    Check (Wait-Until { (SetRow '2A') -match 'move 8 counts' }) "move counts change ($(SetRow '2A'))"
    Undo; Undo; Undo
    Check (Wait-Until { (SetRow '2') -match 'move 16 counts' -and -not (SetRow '2A') }) "undo restores the label, mark and counts ($(SetRow '2'))"

    $rows = (SetRows).Count
    Step-Spinner (E 'Split at count' 'Spinner') 1
    Press 'Add a subset partway through this move*'
    Check (Has 'At Count 9' 'MenuItem') 'Up on the stepper moves the split to count 9'
    Press 'At Count 9' 'MenuItem'
    Check (Wait-Until { (SetRows).Count -eq $rows + 1 }) "splitting the move adds a set ($((SetRows) -join ' | '))"
    Undo
    Check (Wait-Until { (SetRows).Count -eq $rows }) 'undo removes the split'

    # Paths into set 2: holds, all paths.
    Send-FwKeys 'Ctrl+A'
    Check (Wait-Until { Has 'Move into Set 2' 'Group' }) "selecting performers shows their move into the set ($(Summary); $(@((E 'Inspector' 'Pane').FindAll($TreeScope::Descendants, $True_) | Where-Object { $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Group' } | ForEach-Object { $_.Current.Name }) -join ', '))"
    Step-Spinner (E 'Start late' 'Spinner') 2
    $undoBefore = UndoName
    Press 'Apply Holds'
    Check (Wait-Until { (UndoName) -ne $undoBefore }) "Apply Holds with a late start changes the paths ($(UndoName))"
    Undo
    $all = E "Show every performer's path" 'CheckBox'
    $state = (Get-FwPattern $all ([System.Windows.Automation.TogglePattern]::Pattern)).Current.ToggleState
    Invoke-FwElement $all
    Start-Sleep -Milliseconds 300
    Check ((Get-FwPattern $all ([System.Windows.Automation.TogglePattern]::Pattern)).Current.ToggleState -ne $state) 'Show every performer''s path toggles'
    Invoke-FwElement $all

    # Project Settings: Apply is one undoable change; Escape cancels.
    Send-FwKeys 'Ctrl+Shift+A', 'Ctrl+Alt+,'
    $project = Dialog 'Project Settings'
    Check ($project -ne $null) 'Ctrl+Alt+, opens Project Settings'
    Invoke-FwElement (Find-FwElement $project 'College football' 'RadioButton')
    $undoBefore = UndoName
    Invoke-FwElement (Find-FwElement $project 'Apply' 'Button')
    Check (Wait-Until { (UndoName) -ne $undoBefore }) "Apply changes the field ($(UndoName))"
    Undo
    Send-FwKeys 'Ctrl+Alt+,'
    $project = Dialog 'Project Settings'
    $undoBefore = UndoName
    Send-FwKeys 'Escape'
    Check ((Wait-Until { -not (Dialog 'Project Settings') } 3000) -and (UndoName) -eq $undoBefore) 'Escape closes Project Settings without a change'

    # A tempo conflict: pinning m1 b1, already pinned, at another time asks first.
    $pins = Timeline
    Enter-FwValue (E 'Playhead time' 'Edit') '0:03.000'
    Set-FwValue (E 'Measure' 'Edit') '1'
    Set-FwValue (E 'Beat' 'Edit') '1'
    $undoBefore = UndoName
    Press 'Align Here'
    $conflict = Dialog 'Timing conflict'
    Check ($conflict -ne $null) 'pinning an already pinned beat elsewhere asks how to proceed'
    Send-FwKeys 'Escape'
    Check ((Wait-Until { -not (Dialog 'Timing conflict') } 3000) -and (UndoName) -eq $undoBefore -and (Timeline) -eq $pins) 'Escape cancels and nothing changes'
    Press 'Align Here'
    $conflict = Dialog 'Timing conflict'
    $replace = @($conflict.FindAll($TreeScope::Descendants, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button))) | Where-Object { $_.Current.Name -like 'Replace*' })[0]
    Check ($replace -ne $null) "the conflict offers to replace the pin ($((@($conflict.FindAll($TreeScope::Descendants, $True_)) | Where-Object { $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' } | ForEach-Object { $_.Current.Name }) -join ' | '))"
    if ($replace) {
        Invoke-FwElement $replace
        Check (Wait-Until { (UndoName) -ne $undoBefore }) "choosing Replace moves the pin ($(UndoName))"
        Undo
    }

    # Warnings: the list opens and an issue jumps to its set with its performers selected.
    Send-FwKeys 'Ctrl+Shift+A'
    Choose-Set 1
    Press 'Expand Warnings'
    $issue = @((E 'Inspector' 'Pane').FindAll($TreeScope::Descendants, $True_) | Where-Object { $_.Current.ControlType.ProgrammaticName -eq 'ControlType.Button' -and $_.Current.Name -match '\. ' })[0]
    Check ($issue -ne $null) 'the warnings list shows its issues'
    if ($issue) {
        Invoke-FwElement $issue
        Check (Wait-Until { (Selected) -gt 0 }) "an issue selects its performers ($(Summary))"
    }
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
