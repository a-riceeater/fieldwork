# UI Automation helpers for driving Fieldwork.exe on a real desktop (tests/desktop/*.ps1).
# Elements are found by their accessible names and used through UIA patterns (Invoke, Value,
# SelectionItem, Toggle); pointer and key input goes through SendInput only after checking that a
# Fieldwork window is in the foreground, so a stray keystroke never reaches another app.
# Windows PowerShell 5.1 (UIAutomationClient ships with .NET Framework).

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class FwInput {
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint data, flags, time; public IntPtr extra; }
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort vk, scan; public uint flags, time; public IntPtr extra; }
    [StructLayout(LayoutKind.Explicit)] struct UNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public UNION u; }
    [DllImport("user32.dll")] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
    public static uint ForegroundProcess() { uint pid; GetWindowThreadProcessId(GetForegroundWindow(), out pid); return pid; }
    static void Send(INPUT i) { SendInput(1, new[] { i }, Marshal.SizeOf(typeof(INPUT))); }
    public static void Mouse(uint flags) { var i = new INPUT { type = 0 }; i.u.mi.flags = flags; Send(i); }
    public static void Wheel(int delta) { var i = new INPUT { type = 0 }; i.u.mi.flags = 0x0800; i.u.mi.data = (uint)delta; Send(i); }
    public static void Key(ushort vk, bool up) { var i = new INPUT { type = 1 }; i.u.ki.vk = vk; i.u.ki.flags = up ? 2u : 0u; Send(i); }
}
'@

$script:Auto = [System.Windows.Automation.AutomationElement]
$script:Tree = [System.Windows.Automation.TreeScope]
$script:Process = $null

function Start-Fieldwork {
    param([string]$Exe, [string[]]$Arguments = @(), [string]$Profile, [string]$WorkingDirectory)
    $start = New-Object System.Diagnostics.ProcessStartInfo $Exe
    $start.UseShellExecute = $false
    if ($WorkingDirectory) { $start.WorkingDirectory = $WorkingDirectory }
    $start.Arguments = ($Arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
    if ($Profile) { $start.EnvironmentVariables['FIELDWORK_PROFILE'] = $Profile }
    if ($env:FW_DEBUG_LOG) { $start.EnvironmentVariables['QT_FORCE_STDERR_LOGGING'] = '1'; $start.RedirectStandardError = $true }
    $script:Process = [System.Diagnostics.Process]::Start($start)
    if ($env:FW_DEBUG_LOG) { $log = $env:FW_DEBUG_LOG; Register-ObjectEvent $script:Process ErrorDataReceived -Action { Add-Content $Event.MessageData $EventArgs.Data } -MessageData $log | Out-Null; $script:Process.BeginErrorReadLine() }
    $script:Process
}

function Stop-Fieldwork {
    if ($script:Process -and -not $script:Process.HasExited) {
        $script:Process.Kill()
        $script:Process.WaitForExit(10000) | Out-Null
    }
}

function Get-FwProcessId { $script:Process.Id }

# Top-level windows of the Fieldwork process (main windows and their dialogs).
function Get-FwWindows {
    $condition = New-Object System.Windows.Automation.PropertyCondition($Auto::ProcessIdProperty, $script:Process.Id)
    @($Auto::RootElement.FindAll($Tree::Children, $condition))
}

function Wait-FwWindow {
    param([string]$Name, [int]$Timeout = 20000)
    $deadline = [DateTime]::Now.AddMilliseconds($Timeout)
    while ([DateTime]::Now -lt $deadline) {
        # A window counts once its QML content is in the tree.
        foreach ($w in Get-FwWindows) {
            if ($w.Current.Name -like $Name -and $w.FindFirst($Tree::Children, [System.Windows.Automation.Condition]::TrueCondition)) { return $w }
        }
        Start-Sleep -Milliseconds 200
    }
    throw "No Fieldwork window named '$Name' (have: $((Get-FwWindows | ForEach-Object { $_.Current.Name }) -join ', '))"
}

function Find-FwElement {
    param([Parameter(Mandatory)] $Root, [Parameter(Mandatory)][string]$Name, [string]$Type = '', [int]$Timeout = 10000, [switch]$Optional)
    $deadline = [DateTime]::Now.AddMilliseconds($Timeout)
    do {
        # QML rebuilds delegates as models change; elements that vanish mid-walk (or a walk that
        # fails outright while they do) are skipped and the walk is retried.
        try {
            foreach ($e in $Root.FindAll($Tree::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
                try {
                    $c = $e.Current
                    if ($c.Name -like $Name -and (-not $Type -or $c.ControlType.ProgrammaticName -eq "ControlType.$Type") -and -not $c.IsOffscreen) { return $e }
                } catch [System.Windows.Automation.ElementNotAvailableException] { } catch [System.Runtime.InteropServices.COMException] { }
            }
        } catch [System.Windows.Automation.ElementNotAvailableException] { } catch [System.Runtime.InteropServices.COMException] { }
        Start-Sleep -Milliseconds 200
    } while ([DateTime]::Now -lt $deadline)
    if ($Optional) { return $null }
    throw "No element '$Name' $Type under '$($Root.Current.Name)'"
}

function Get-FwPattern($Element, $Pattern) {
    $p = $null
    if ($Element.TryGetCurrentPattern($Pattern, [ref]$p)) { return $p }
    $null
}

function Show-FwPatterns($Element) {
    ($Element.GetSupportedPatterns() | ForEach-Object { $_.ProgrammaticName -replace 'Identifiers.Pattern', '' }) -join ', '
}

# Invokes, toggles or selects; falls back to a click in the element's middle.
function Invoke-FwElement($Element) {
    $p = Get-FwPattern $Element ([System.Windows.Automation.InvokePattern]::Pattern)
    if ($p) { $p.Invoke(); return }
    $p = Get-FwPattern $Element ([System.Windows.Automation.SelectionItemPattern]::Pattern)
    if ($p) { $p.Select(); return }
    $p = Get-FwPattern $Element ([System.Windows.Automation.TogglePattern]::Pattern)
    if ($p) { $p.Toggle(); return }
    $p = Get-FwPattern $Element ([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
    if ($p) { $p.Expand(); return }
    Click-FwElement $Element
}

function Set-FwValue($Element, [string]$Value) {
    $p = Get-FwPattern $Element ([System.Windows.Automation.ValuePattern]::Pattern)
    if (-not $p) { throw "'$($Element.Current.Name)' has no Value pattern ($(Show-FwPatterns $Element))" }
    $p.SetValue($Value)
}

function Get-FwValue($Element) {
    $p = Get-FwPattern $Element ([System.Windows.Automation.ValuePattern]::Pattern)
    if ($p) { $p.Current.Value } else { $null }
}

function Get-FwCenter($Element) {
    $r = $Element.Current.BoundingRectangle
    [pscustomobject]@{ X = [int]($r.X + $r.Width / 2); Y = [int]($r.Y + $r.Height / 2) }
}

function Assert-FwForeground {
    for ($i = 0; $i -lt 20; ++$i) {
        if ([FwInput]::ForegroundProcess() -eq $script:Process.Id) { return }
        $w = Get-FwWindows | Select-Object -First 1
        if ($w) { [FwInput]::SetForegroundWindow([IntPtr]$w.Current.NativeWindowHandle) | Out-Null }
        Start-Sleep -Milliseconds 150
    }
    throw 'Fieldwork is not the foreground window; no input sent.'
}

function Click-FwPoint([int]$X, [int]$Y, [switch]$Right, [int]$Count = 1) {
    Assert-FwForeground
    [FwInput]::SetCursorPos($X, $Y) | Out-Null
    Start-Sleep -Milliseconds 60
    for ($i = 0; $i -lt $Count; ++$i) {
        if ($Right) { [FwInput]::Mouse(0x0008); [FwInput]::Mouse(0x0010) } else { [FwInput]::Mouse(0x0002); [FwInput]::Mouse(0x0004) }
        Start-Sleep -Milliseconds 40
    }
}

function Click-FwElement($Element, [switch]$Right) {
    $c = Get-FwCenter $Element
    Click-FwPoint $c.X $c.Y -Right:$Right
}

# -Escape presses Escape before releasing, which cancels a drag in progress.
function Drag-FwPoint([int]$X1, [int]$Y1, [int]$X2, [int]$Y2, [int]$Steps = 12, [string[]]$Hold = @(), [switch]$Escape) {
    Assert-FwForeground
    foreach ($k in $Hold) { [FwInput]::Key((Get-FwKey $k), $false) }
    [FwInput]::SetCursorPos($X1, $Y1) | Out-Null
    Start-Sleep -Milliseconds 60
    [FwInput]::Mouse(0x0002)
    for ($i = 1; $i -le $Steps; ++$i) {
        [FwInput]::SetCursorPos([int]($X1 + ($X2 - $X1) * $i / $Steps), [int]($Y1 + ($Y2 - $Y1) * $i / $Steps)) | Out-Null
        Start-Sleep -Milliseconds 25
    }
    if ($Escape) { [FwInput]::Key((Get-FwKey 'Escape'), $false); [FwInput]::Key((Get-FwKey 'Escape'), $true); Start-Sleep -Milliseconds 100 }
    [FwInput]::Mouse(0x0004)
    foreach ($k in $Hold) { [FwInput]::Key((Get-FwKey $k), $true) }
    Start-Sleep -Milliseconds 150
}

function Get-FwKey([string]$Name) {
    $named = @{ Ctrl = 0x11; Shift = 0x10; Alt = 0x12; Enter = 0x0D; Escape = 0x1B; Space = 0x20; Tab = 0x09; Delete = 0x2E
                Left = 0x25; Up = 0x26; Right = 0x27; Down = 0x28; Home = 0x24; End = 0x23; F11 = 0x7A; OemPlus = 0xBB; OemMinus = 0xBD; ',' = 0xBC; '.' = 0xBE; '[' = 0xDB; ']' = 0xDD; Backspace = 0x08 }
    if ($named.ContainsKey($Name)) { return [uint16]$named[$Name] }
    # Letters and digits are their own virtual keys; other characters are not (',' as 0x2C is Print Screen).
    if ($Name -match '^[A-Za-z0-9]$') { return [uint16][char]$Name.ToUpperInvariant() }
    throw "Unknown key $Name"
}

function Send-FwKeyDown([string]$Name) { Assert-FwForeground; [FwInput]::Key((Get-FwKey $Name), $false) }
function Send-FwKeyUp([string]$Name) { [FwInput]::Key((Get-FwKey $Name), $true) }

# Send-FwKeys 'Ctrl+S', 'Shift+Up', 'Delete' — each chord pressed and released in order.
function Send-FwKeys([string[]]$Chords) {
    Assert-FwForeground
    foreach ($chord in $Chords) {
        $keys = $chord -split '\+' | ForEach-Object { Get-FwKey $_ }
        foreach ($k in $keys) { [FwInput]::Key($k, $false) }
        [array]::Reverse($keys)
        foreach ($k in $keys) { [FwInput]::Key($k, $true) }
        Start-Sleep -Milliseconds 120
    }
}

# A native file dialog owned by Fieldwork: types the path into its file name box through the Value
# pattern and presses its default button. Refuses dialogs of any other process.
function Complete-FwFileDialog([string]$Path, [string]$Button = 'Save', [int]$Timeout = 15000) {
    $deadline = [DateTime]::Now.AddMilliseconds($Timeout)
    $dialog = $null
    while (-not $dialog -and [DateTime]::Now -lt $deadline) {
        foreach ($w in Get-FwWindows) {
            $d = $w.FindFirst($Tree::Subtree, (New-Object System.Windows.Automation.PropertyCondition($Auto::ClassNameProperty, '#32770')))
            if ($d) { $dialog = $d; break }
        }
        if (-not $dialog) { Start-Sleep -Milliseconds 200 }
    }
    if (-not $dialog) { throw 'No file dialog appeared.' }
    if ($dialog.Current.ProcessId -ne $script:Process.Id) { throw 'The file dialog does not belong to Fieldwork.' }
    $nameBox = $dialog.FindFirst($Tree::Descendants, (New-Object System.Windows.Automation.AndCondition(
        (New-Object System.Windows.Automation.PropertyCondition($Auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::Edit)),
        (New-Object System.Windows.Automation.PropertyCondition($Auto::AutomationIdProperty, '1001')))))
    if (-not $nameBox) {
        $combo = $dialog.FindFirst($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($Auto::AutomationIdProperty, '1148')))
        if ($combo) { $nameBox = $combo.FindFirst($Tree::Descendants, (New-Object System.Windows.Automation.PropertyCondition($Auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::Edit))) }
    }
    if (-not $nameBox) { throw 'The file dialog has no file name box.' }
    Set-FwValue $nameBox $Path
    Start-Sleep -Milliseconds 200
    $ok = $dialog.FindFirst($Tree::Children, (New-Object System.Windows.Automation.PropertyCondition($Auto::AutomationIdProperty, '1')))
    if (-not $ok) { throw "The file dialog has no $Button button." }
    Invoke-FwElement $ok
    Start-Sleep -Milliseconds 500
}

# Qt's own file dialog inside a Fieldwork window (the app runs with --qt-dialogs, so no Windows
# file dialog opens): Ctrl+L edits the folder path, which is set to -Folder; then -Pick selects an
# existing file, or -FileName types the name to save; then -Button accepts. The dialog must show
# -Folder before anything is accepted, so nothing is ever read or written elsewhere.
function Complete-FwQtFileDialog($Window, [string]$Title, [string]$Folder, [string]$Pick, [string]$FileName, [string]$Button) {
    $dialog = Find-FwElement $Window $Title -Type 'Window' -Timeout 8000
    $editType = New-Object System.Windows.Automation.PropertyCondition($Auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::Edit)
    Send-FwKeys 'Ctrl+L'
    Start-Sleep -Milliseconds 400
    # Ctrl+L focuses the folder path (empty when the dialog starts outside any folder).
    $edits = @($dialog.FindAll($Tree::Descendants, $editType))
    $pathEdit = @($edits | Where-Object { $_.Current.HasKeyboardFocus })[0]
    if (-not $pathEdit) { $pathEdit = @($edits | Where-Object { (Get-FwValue $_) -match '^[A-Za-z]:[/\\]' })[0] }
    if (-not $pathEdit) { throw "The $Title dialog has no editable folder path." }
    Set-FwValue $pathEdit $Folder
    Start-Sleep -Milliseconds 200
    Send-FwKeys 'Enter'
    Start-Sleep -Milliseconds 600
    $leaf = Split-Path $Folder -Leaf
    $crumb = $dialog.FindFirst($Tree::Descendants, (New-Object System.Windows.Automation.AndCondition(
        (New-Object System.Windows.Automation.PropertyCondition($Auto::ControlTypeProperty, [System.Windows.Automation.ControlType]::Button)),
        (New-Object System.Windows.Automation.PropertyCondition($Auto::NameProperty, $leaf)))))
    if (-not $crumb) { throw "The $Title dialog did not move to $Folder." }
    if ($Pick) {
        $item = Find-FwElement $dialog $Pick -Type 'ListItem' -Timeout 3000
        (Get-FwPattern $item ([System.Windows.Automation.SelectionItemPattern]::Pattern)).Select()
        Start-Sleep -Milliseconds 200
    }
    if ($FileName) {
        # The name field is the visible edit that holds neither the folder path nor a filter.
        $nameEdit = @($dialog.FindAll($Tree::Descendants, $editType) | Where-Object {
            -not $_.Current.IsOffscreen -and (Get-FwValue $_) -notmatch '^[A-Za-z]:[/\\]' -and (Get-FwValue $_) -notmatch '\*\.' })[0]
        if (-not $nameEdit) { throw "The $Title dialog has no file name field." }
        Set-FwValue $nameEdit $FileName
        Start-Sleep -Milliseconds 200
    }
    Invoke-FwElement (Find-FwElement $dialog $Button 'Button')
    $deadline = [DateTime]::Now.AddSeconds(5)
    while ((Find-FwElement $Window $Title -Type 'Window' -Timeout 100 -Optional) -and [DateTime]::Now -lt $deadline) { Start-Sleep -Milliseconds 200 }
    if (Find-FwElement $Window $Title -Type 'Window' -Timeout 100 -Optional) { throw "The $Title dialog stayed open." }
}

# The element with keyboard focus, as Narrator would announce it.
function Get-FwFocused { $Auto::FocusedElement }

# Saves what is on screen inside a Fieldwork window (for the run's record and for failures).
function Save-FwScreenshot($Window, [string]$Path) {
    Add-Type -AssemblyName System.Drawing
    $r = $Window.Current.BoundingRectangle
    $bitmap = New-Object System.Drawing.Bitmap ([int]$r.Width), ([int]$r.Height)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    $graphics.CopyFromScreen([int]$r.X, [int]$r.Y, 0, 0, $bitmap.Size)
    $bitmap.Save($Path, [System.Drawing.Imaging.ImageFormat]::Png)
    $graphics.Dispose(); $bitmap.Dispose()
}

Export-ModuleMember -Function * -Variable Process
