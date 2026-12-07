# The hands-on pass over the editing rows of docs/PARITY.md (W3-W5), the document lifecycle
# (revert, crash recovery) and keyboard-only use, in the running Windows app through UI Automation.
# It works on a copy of examples/first-light.fieldwork (18 performers, 4 sets) under -Work.
#
# It moves the real pointer and types into Fieldwork, so run it only on a desktop nobody is using.
# Files are chosen in Qt's dialog inside the window (--qt-dialogs); no Windows file dialog opens.
#   powershell -File apps/windows/tests/desktop/editing.ps1 [-Exe path\to\Fieldwork.exe]
param(
    [string]$Exe = '',
    [string]$Work = (Join-Path ([IO.Path]::GetTempPath()) 'fieldwork-editing')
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

$script:failures = 0
function Check([bool]$ok, [string]$what) {
    if ($ok) { Write-Host "PASS  $what" } else { Write-Host "FAIL  $what"; $script:failures++ }
}
function Wait-Until([scriptblock]$condition, [int]$timeout = 6000) {
    $deadline = [DateTime]::Now.AddMilliseconds($timeout)
    do { try { if (& $condition) { return $true } } catch { }; Start-Sleep -Milliseconds 150 } while ([DateTime]::Now -lt $deadline)
    $false
}
function Enter-FwValue($element, [string]$value) {
    $element.SetFocus()
    Set-FwValue $element $value
    Send-FwKeys 'Enter'
    Start-Sleep -Milliseconds 250
}
function Start-Editing([string[]]$Arguments = @()) {
    Start-Fieldwork -Exe $Exe -Arguments (@('--qt-dialogs') + $Arguments) -Profile $profileDir -WorkingDirectory $Work | Out-Null
}
function Open-Editor {
    $script:editor = Wait-FwWindow 'first-light*'
    Start-Sleep -Milliseconds 800
    $tour = Find-FwElement $script:editor 'Getting started*' -Type 'Window' -Timeout 500 -Optional
    if ($tour) { Invoke-FwElement (Find-FwElement $tour 'Close' Button) }
    $script:field = (Find-FwElement $script:editor 'Field' -Type 'Custom').Current.BoundingRectangle
}
function E([string]$name, [string]$type = '', [int]$timeout = 4000) { Find-FwElement $script:editor $name -Type $type -Timeout $timeout }
function Has([string]$name, [string]$type = '') { [bool](Find-FwElement $script:editor $name -Type $type -Timeout 300 -Optional) }
function Summary { Get-FwValue (E 'Field' 'Custom') }
function Selected { if ((Summary) -match '(\d+) selected') { [int]$Matches[1] } else { -1 } }
function Placed { if ((Summary) -match '(\d+) performers placed') { [int]$Matches[1] } else { -1 } }
function Dot([string]$label) { @((E 'Field' 'Custom').FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) | Where-Object { $_.Current.Name -like "$label,*" } | Select-Object -First 1 }
function DotCenter([string]$label) { Get-FwCenter (Dot $label) }
function ClickDot([string]$label, [switch]$Shift) {
    $c = DotCenter $label
    if ($Shift) { Send-FwKeyDown 'Shift' }
    Click-FwPoint $c.X $c.Y
    if ($Shift) { Send-FwKeyUp 'Shift' }
    Start-Sleep -Milliseconds 250
}
# An empty spot on the canvas beside the field.
function ClickEmpty { Click-FwPoint ([int]($script:field.X + $script:field.Width - 12)) ([int]($script:field.Y + $script:field.Height / 2)); Start-Sleep -Milliseconds 200 }
# The undo button's name: "Undo Move Performer (Ctrl+Z)", or "Nothing to undo".
function UndoName { $b = Find-FwElement $script:editor 'Undo *' -Type 'Button' -Timeout 300 -Optional; if ($b) { $b.Current.Name } else { 'Nothing to undo' } }
function XSteps { [double](Get-FwValue (E 'x (steps)' 'Edit')) }
function Menu([string]$menu, [string]$item) {
    Invoke-FwElement (E $menu 'MenuItem')
    Invoke-FwElement (E $item 'MenuItem')
    Start-Sleep -Milliseconds 300
}
function SetNames { @(@((E 'Sets' 'List').FindAll([System.Windows.Automation.TreeScope]::Children, (New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem)))) | ForEach-Object { ($_.Current.Name -split ',')[0] }) }

Start-Editing @($show)
try {
    Open-Editor

    # Selection: click, Shift-click adds and removes, box select, Deselect All.
    ClickDot 'T1'
    Check ((Selected) -eq 1 -and (Has 'Performer T1' 'Group')) 'click selects T1 and the inspector shows it'
    ClickDot 'T2' -Shift
    Check ((Selected) -eq 2) 'Shift-click adds T2'
    ClickDot 'T2' -Shift
    Check ((Selected) -eq 1) 'Shift-click again removes it'
    Menu 'Edit' 'Deselect All'
    Check ((Selected) -eq 0) 'Edit > Deselect All'
    Drag-FwPoint ([int]($field.X + $field.Width - 8)) ([int]($field.Y + 40)) ([int]($field.X + 8)) ([int]($field.Y + $field.Height - 70))
    Check ((Selected) -eq (Placed)) "dragging across empty space box-selects everyone ($(Selected))"
    Menu 'Edit' 'Deselect All'

    # Nudge: Right is one step, Alt+Right a quarter; exact coordinates from the inspector.
    ClickDot 'T1'
    $x0 = XSteps; $c0 = DotCenter 'T1'
    Send-FwKeys 'Right'; Start-Sleep -Milliseconds 250
    $x1 = XSteps; $px = (DotCenter 'T1').X - $c0.X
    Check ([Math]::Abs($x1 - $x0 - 1) -lt 0.01) "Right nudges one step ($x0 to $x1)"
    Send-FwKeys 'Alt+Right'; Start-Sleep -Milliseconds 250
    Check ([Math]::Abs((XSteps) - $x1 - 0.25) -lt 0.01) "Alt+Right nudges a quarter step ($(XSteps))"
    Enter-FwValue (E 'x (steps)' 'Edit') '0'
    Check ((XSteps) -eq 0 -and (Get-FwValue (Dot 'T1')) -match '^On 50') "typing x = 0 puts T1 on the 50 ($(Get-FwValue (Dot 'T1')))"
    Invoke-FwElement (E 'Undo *' 'Button'); Invoke-FwElement (E 'Undo *' 'Button'); Invoke-FwElement (E 'Undo *' 'Button')
    Start-Sleep -Milliseconds 300
    Check ([Math]::Abs((XSteps) - $x0) -lt 0.01) 'three undos restore T1'
    Check (-not (Get-FwWindows)[0].Current.Name.StartsWith('*')) 'undoing back to the saved state clears the unsaved mark'

    # Drag a performer four steps; Escape during a drag cancels it.
    $c = DotCenter 'T1'
    Drag-FwPoint $c.X $c.Y ([int]($c.X + 4 * $px)) $c.Y
    Check ([Math]::Abs((XSteps) - $x0 - 4) -lt 0.3) "dragging T1 moves it four steps ($(XSteps))"
    Invoke-FwElement (E 'Undo *' 'Button'); Start-Sleep -Milliseconds 300
    Check ([Math]::Abs((XSteps) - $x0) -lt 0.01) 'one undo takes the drag back'
    $c = DotCenter 'T1'
    $undo = (UndoName)
    Drag-FwPoint $c.X $c.Y ([int]($c.X + 6 * $px)) ([int]($c.Y + 3 * $px)) -Escape
    Check ([Math]::Abs((XSteps) - $x0) -lt 0.01) 'Escape during a drag leaves T1 where it was'
    Check (((UndoName)) -eq $undo) "and adds no undo step ($undo)"

    # Clear Position, then undo.
    $placed = Placed
    Invoke-FwElement (E 'Clear Position' 'Button')
    Check (Wait-Until { (Placed) -eq $placed - 1 }) "Clear Position unplaces T1 ($(Placed) placed)"
    Invoke-FwElement (E 'Undo *' 'Button')
    Check (Wait-Until { (Placed) -eq $placed }) 'undo places it again'

    # Zoom and fit.
    $a = DotCenter 'T1'; $b = DotCenter 'T2'; $d0 = [Math]::Abs($a.X - $b.X) + [Math]::Abs($a.Y - $b.Y)
    Invoke-FwElement (E 'Zoom In*' 'Button'); Start-Sleep -Milliseconds 500
    $a = DotCenter 'T1'; $b = DotCenter 'T2'; $d1 = [Math]::Abs($a.X - $b.X) + [Math]::Abs($a.Y - $b.Y)
    Check ($d1 -gt 1.15 * $d0) "Zoom In spreads the dots ($d0 to $d1 px)"
    Menu 'View' 'Fit Field'; Start-Sleep -Milliseconds 400
    $a = DotCenter 'T1'; $b = DotCenter 'T2'; $d2 = [Math]::Abs($a.X - $b.X) + [Math]::Abs($a.Y - $b.Y)
    Check ([Math]::Abs($d2 - $d0) -le 2) "Fit Field returns to the fitted view ($d2 px)"

    # Hide Panels and back.
    ClickDot 'T1'
    Send-FwKeys 'Ctrl+Shift+F'
    Check (Wait-Until { -not (Has 'Sets and roster' 'Pane') -and -not (Has 'Inspector' 'Pane') }) 'Ctrl+Shift+F hides the panels'
    Check ((Selected) -eq 1) 'hiding the panels keeps the selection'
    Send-FwKeys 'Ctrl+Shift+F'
    Check (Wait-Until { (Has 'Sets and roster' 'Pane') -and (Has 'Inspector' 'Pane') }) 'and shows them again'

    # Field style and circles.
    Menu 'View' 'Grass'
    Invoke-FwElement (E 'View' 'MenuItem')
    $grass = (Get-FwPattern (E 'Grass' 'MenuItem') ([System.Windows.Automation.TogglePattern]::Pattern)).Current.ToggleState
    Send-FwKeys 'Escape'
    Check ($grass -eq 'On') 'View > Grass checks Grass'
    $circles = E 'Draw everyone as a circle*' 'CheckBox'
    $before = (Get-FwPattern $circles ([System.Windows.Automation.TogglePattern]::Pattern)).Current.ToggleState
    Invoke-FwElement $circles; Start-Sleep -Milliseconds 300
    $after = (Get-FwPattern (E 'Draw everyone as a circle*' 'CheckBox') ([System.Windows.Automation.TogglePattern]::Pattern)).Current.ToggleState
    Check ($before -ne $after) "the circles toggle flips ($before to $after)"
    Invoke-FwElement (E 'Draw everyone as a circle*' 'CheckBox')
    Menu 'View' 'Default'

    # Sets: next and previous, rename, delete and undo, add a note.
    Menu 'Edit' 'Deselect All'
    Invoke-FwElement (E 'Next set' 'Button')
    Check (Wait-Until { (Summary) -match '^Set 2 ' }) 'Next set shows set 2'
    Invoke-FwElement (E 'Previous set' 'Button')
    Check (Wait-Until { (Summary) -match '^Set 1 ' }) 'Previous set shows set 1'
    Invoke-FwElement (E 'Set 3,*' 'ListItem')
    Check (Wait-Until { (Summary) -match '^Set 3 ' }) 'choosing set 3 in the list shows it'
    Enter-FwValue (E 'Set label' 'Edit') 'Ballad'
    Check (Wait-Until { (SetNames) -contains 'Set Ballad' }) "renaming in the inspector renames the row ($((SetNames) -join ', '))"
    $count = (SetNames).Count
    Invoke-FwElement (E 'Delete set' 'Button')
    Check (Wait-Until { (SetNames).Count -eq $count - 1 }) "Delete set removes it ($((SetNames) -join ', '))"
    Invoke-FwElement (E 'Undo *' 'Button')
    Check (Wait-Until { (SetNames).Count -eq $count }) 'undo brings it back'
    Menu 'Drill' 'Add Note'
    Check (Wait-Until { (Summary) -match '1 note' }) "Drill > Add Note adds a note to the field ($((Summary) -split '\. ' | Select-Object -Index 2))"

    # Revert to Saved discards all of it.
    Check ((Get-FwWindows)[0].Current.Name.StartsWith('*')) 'the edited show is marked unsaved'
    Menu 'File' 'Revert to Saved'
    Invoke-FwElement (E 'Revert' 'Button')
    Check (Wait-Until { -not (Get-FwWindows)[0].Current.Name.StartsWith('*') -and (SetNames) -notcontains 'Set Ballad' -and (Summary) -notmatch 'note' }) 'File > Revert to Saved restores the file'
    Check (-not (Has 'Getting started*' 'Window')) 'the closed tour stays closed after reverting'
    Check ((UndoName) -eq 'Nothing to undo') "reverting resets the undo history ($(UndoName))"

    # Keyboard only: Tab reaches the toolbar, sets, field, inspector and timeline and comes round.
    ClickEmpty
    $seen = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt 90; $i++) {
        Send-FwKeys 'Tab'
        $f = Get-FwFocused
        $seen.Add("$($f.Current.ControlType.ProgrammaticName -replace 'ControlType\.', '') $($f.Current.Name)")
    }
    $reached = @{ toolbar = [bool]($seen | Where-Object { $_ -match 'Select \(V' -or $_ -match 'Snap to the step grid' }); sets = [bool]($seen | Where-Object { $_ -match '^ListItem Set ' -or $_ -match 'Add Set' })
                  field = [bool]($seen | Where-Object { $_ -match '^Custom Field' }); timeline = [bool]($seen | Where-Object { $_ -match 'Playhead time|^Slider Timeline' })
                  'sets list' = [bool]($seen | Where-Object { $_ -match '^ListItem Set ' }); switcher = [bool]($seen | Where-Object { $_ -match '^Tab Sidebar' })
                  'measure and beat' = [bool]($seen | Where-Object { $_ -match '^Edit Measure$' }) -and [bool]($seen | Where-Object { $_ -match '^Edit Beat$' }) }
    Check (@($reached.Values | Where-Object { -not $_ }).Count -eq 0) "Tab reaches the toolbar, set list, sidebar switcher, field, timeline, measure and beat (missing: $(($reached.GetEnumerator() | Where-Object { -not $_.Value } | ForEach-Object { $_.Key }) -join ', '))"
    $unnamed = @($seen | Where-Object { $_ -match '^\w+ $' } | Select-Object -Unique)
    Check ($unnamed.Count -eq 0) "every control Tab stops on has a name ($($unnamed -join '; '))"
    $seen | Set-Content -Encoding utf8 (Join-Path $Work 'tab-order.txt')
    # The set list follows Up and Down once Tab reaches it.
    # (Narrator hears the current row when the list takes focus.)
    for ($i = 0; $i -lt 90 -and (Get-FwFocused).Current.Name -notlike 'Set *,*'; $i++) { Send-FwKeys 'Tab' }
    Send-FwKeys 'End', 'Home', 'Down'
    Check (Wait-Until { (Summary) -match '^Set 2 ' }) 'Home then Down in the set list shows set 2'
    Check ((Get-FwFocused).Current.Name -like 'Set 2,*') "and focus follows to its row ($((Get-FwFocused).Current.Name))"
    Send-FwKeys 'Up'
    Check (Wait-Until { (Summary) -match '^Set 1 ' }) 'Up shows set 1'
    # Back to the field by keyboard, select everyone and nudge; Space plays and pauses.
    for ($i = 0; $i -lt 90 -and (Get-FwFocused).Current.Name -ne 'Field'; $i++) { Send-FwKeys 'Tab' }
    Check ((Get-FwFocused).Current.Name -eq 'Field') 'Tab lands on the field'
    Send-FwKeys 'Ctrl+A'
    Check (Wait-Until { (Selected) -eq (Placed) }) 'Ctrl+A selects everyone from the keyboard'
    Send-FwKeys 'Shift+Up'
    Check (Wait-Until { (Get-FwWindows)[0].Current.Name.StartsWith('*') }) 'Shift+Up nudges them (the show is edited)'
    Send-FwKeys 'Escape'
    Send-FwKeys 'Space'
    Check (Wait-Until { Has 'Pause' 'Button' } 3000) 'Space plays'
    Send-FwKeys 'Space'
    Check (Wait-Until { Has 'Play' 'Button' } 3000) 'Space pauses'

    # Crash recovery: kill the app with that unsaved nudge, relaunch, recover.
    Start-Sleep -Milliseconds 500
    Stop-Fieldwork
    Start-Editing
    $welcome = Wait-FwWindow 'Welcome to Fieldwork'
    Check (Wait-Until { Find-FwElement $welcome 'Recover' 'Button' -Timeout 200 -Optional }) 'relaunching offers to recover the unsaved change'
    Check ((Find-FwElement $welcome 'Discard' 'Button' -Timeout 500 -Optional) -and (Find-FwElement $welcome 'Decide Later' 'Button' -Timeout 500 -Optional)) 'with Discard and Decide Later beside Recover'
    Invoke-FwElement (Find-FwElement $welcome 'Recover' 'Button')
    # As on the Mac, the recovered show opens untitled under its show title; Save offers the original file.
    $script:editor = Wait-FwWindow '*First Light*'
    Check ($script:editor.Current.Name.StartsWith('*')) "Recover opens the show with the change unsaved ($($script:editor.Current.Name))"
} catch {
    $w = @(Get-FwWindows)[0]
    if ($w) { Save-FwScreenshot $w (Join-Path $Work 'failure.png') }
    throw
} finally {
    Stop-Fieldwork
    Write-Host "$script:failures check(s) failed"
}
