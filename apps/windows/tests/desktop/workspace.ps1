# The hands-on pass over the application and workspace rows of docs/PARITY.md (W8): recent shows
# and Clear Menu across a restart, the sample show, tour progress, full screen, appearance, the
# pane dividers from the keyboard, dialog default and cancel keys, and read-only documents. Works
# on copies of examples/first-light.fieldwork under -Work with a fresh settings profile, and
# restarts Fieldwork in that profile to check what it remembers.
#
# It moves the real pointer and types into Fieldwork, so run it only on a desktop nobody is using.
#   powershell -File apps/windows/tests/desktop/workspace.ps1 [-Exe path\to\Fieldwork.exe]
param(
    [string]$Exe = '',
    [string]$Work = (Join-Path ([IO.Path]::GetTempPath()) 'fieldwork-workspace')
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
if (-not $Exe) { $Exe = Join-Path $root 'apps/windows/build/x64-release/Fieldwork.exe' }
Import-Module (Join-Path $PSScriptRoot 'FieldworkUia.psm1') -Force -WarningAction SilentlyContinue
Add-Type -AssemblyName System.Windows.Forms, PresentationFramework

Remove-Item -Recurse -Force $Work -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force $Work | Out-Null
$profileDir = Join-Path $Work 'profile'
$show = Join-Path $Work 'first-light.fieldwork'
Copy-Item (Join-Path $root 'examples/first-light.fieldwork') $show

# A copy that requires a capability no Fieldwork has: it must open read-only. Shows are ZIPs of
# stored members; the manifest is rewritten and the archive written again with fresh CRCs.
Add-Type -TypeDefinition @'
using System;
using System.IO;
using System.IO.Compression;
using System.Collections.Generic;
public static class FwZip {
    static uint[] table;
    static uint Crc(byte[] data) {
        if (table == null) {
            table = new uint[256];
            for (uint n = 0; n < 256; n++) { uint c = n; for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1; table[n] = c; }
        }
        uint crc = 0xFFFFFFFFu;
        foreach (byte b in data) crc = table[(crc ^ b) & 0xFF] ^ (crc >> 8);
        return crc ^ 0xFFFFFFFFu;
    }
    public static void RequireCapability(string source, string target, string capability) {
        var names = new List<string>(); var datas = new List<byte[]>();
        using (var zip = ZipFile.OpenRead(source))
            foreach (var entry in zip.Entries) {
                using (var s = entry.Open()) using (var m = new MemoryStream()) { s.CopyTo(m); names.Add(entry.FullName); datas.Add(m.ToArray()); }
            }
        int i = names.IndexOf("manifest.json");
        string manifest = System.Text.Encoding.UTF8.GetString(datas[i]);
        string marker = "\"requiredCapabilities\" : [";
        int at = manifest.IndexOf(marker);
        if (at < 0) throw new Exception("manifest has no requiredCapabilities");
        manifest = manifest.Insert(at + marker.Length, "\n    \"" + capability + "\",");
        datas[i] = System.Text.Encoding.UTF8.GetBytes(manifest);
        using (var file = File.Create(target)) using (var w = new BinaryWriter(file)) {
            var offsets = new List<uint>();
            for (int n = 0; n < names.Count; n++) {
                offsets.Add((uint)file.Position);
                byte[] name = System.Text.Encoding.UTF8.GetBytes(names[n]);
                w.Write(0x04034b50u); w.Write((ushort)20); w.Write((ushort)0x0800); w.Write((ushort)0); w.Write((ushort)0); w.Write((ushort)0x21);
                w.Write(Crc(datas[n])); w.Write((uint)datas[n].Length); w.Write((uint)datas[n].Length); w.Write((ushort)name.Length); w.Write((ushort)0);
                w.Write(name); w.Write(datas[n]);
            }
            uint central = (uint)file.Position;
            for (int n = 0; n < names.Count; n++) {
                byte[] name = System.Text.Encoding.UTF8.GetBytes(names[n]);
                w.Write(0x02014b50u); w.Write((ushort)20); w.Write((ushort)20); w.Write((ushort)0x0800); w.Write((ushort)0); w.Write((ushort)0); w.Write((ushort)0x21);
                w.Write(Crc(datas[n])); w.Write((uint)datas[n].Length); w.Write((uint)datas[n].Length); w.Write((ushort)name.Length);
                w.Write((ushort)0); w.Write((ushort)0); w.Write((ushort)0); w.Write((ushort)0); w.Write(0u); w.Write(offsets[n]); w.Write(name);
            }
            uint size = (uint)file.Position - central;
            w.Write(0x06054b50u); w.Write((ushort)0); w.Write((ushort)0); w.Write((ushort)names.Count); w.Write((ushort)names.Count);
            w.Write(size); w.Write(central); w.Write((ushort)0);
        }
    }
}
'@ -ReferencedAssemblies System.IO.Compression, System.IO.Compression.FileSystem
$future = Join-Path $Work 'future.fieldwork'
[FwZip]::RequireCapability($show, $future, 'org.example.future.v9')

$script:failures = 0
function Check([bool]$ok, [string]$what) {
    if ($ok) { Write-Host "PASS  $what" } else { Write-Host "FAIL  $what"; $script:failures++ }
}
function Wait-Until([scriptblock]$condition, [int]$timeout = 6000) {
    $deadline = [DateTime]::Now.AddMilliseconds($timeout)
    do { try { if (& $condition) { return $true } } catch { }; Start-Sleep -Milliseconds 150 } while ([DateTime]::Now -lt $deadline)
    $false
}
function Start-App([string[]]$Arguments = @()) {
    Start-Fieldwork -Exe $Exe -Arguments (@('--qt-dialogs') + $Arguments) -Profile $profileDir -WorkingDirectory $Work | Out-Null
}
# Quits through File › Exit, so settings are written as a person leaving would write them.
function Quit-App {
    Send-FwKeys 'Ctrl+Q'
    if (-not $script:Process.WaitForExit(10000)) { throw 'Fieldwork did not quit.' }
}
function Tour($window) { Find-FwElement $window 'Getting started*' -Type 'Window' -Timeout 1500 -Optional }
function E($window, [string]$name, [string]$type = '', [int]$timeout = 4000) { Find-FwElement $window $name -Type $type -Timeout $timeout }
function Has($window, [string]$name, [string]$type = '') { [bool](Find-FwElement $window $name -Type $type -Timeout 400 -Optional) }
function Open-Menu($window, [string]$menu) { Invoke-FwElement (E $window $menu 'MenuItem'); Start-Sleep -Milliseconds 300 }
function Close-Menu { Send-FwKeys 'Escape'; Start-Sleep -Milliseconds 200 }
function Menu($window, [string]$menu, [string]$item) { Open-Menu $window $menu; Invoke-FwElement (E $window $item 'MenuItem'); Start-Sleep -Milliseconds 400 }
function Checked($element) {
    $p = Get-FwPattern $element ([System.Windows.Automation.TogglePattern]::Pattern)
    $p -and $p.Current.ToggleState -eq [System.Windows.Automation.ToggleState]::On
}
function MenuChecked($window, [string]$menu, [string]$item) { Open-Menu $window $menu; $on = Checked (E $window $item 'MenuItem'); Close-Menu; $on }
function Title($window) { $window.Current.Name }
function Divider($window) { E $window 'Sets panel width' }
function DividerX($window) { [int]((Divider $window).Current.BoundingRectangle.X - $window.Current.BoundingRectangle.X) }

try {
    # 1. Open a show from the command line: the tour shows once in a fresh profile; close it.
    Start-App @($show)
    $editor = Wait-FwWindow 'first-light*'
    Start-Sleep -Milliseconds 800
    $tour = Tour $editor
    Check ($tour -ne $null) 'a fresh profile shows the tour'
    if ($tour) { Invoke-FwElement (E $tour 'Close' 'Button') }
    Start-Sleep -Milliseconds 300

    # 2. Recent shows: opening adds it to File › Open Recent.
    Open-Menu $editor 'File'
    Check (Has $editor 'first-light' 'MenuItem') 'File › Open Recent lists the opened show'
    Check (Has $editor 'Clear Menu' 'MenuItem') 'File › Open Recent offers Clear Menu'
    Close-Menu

    # 3. Dialog keys: Revert to Saved asks first; Escape cancels, Enter reverts.
    $field = E $editor 'Field' 'Custom'
    $dot = @($field.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) | Where-Object { $_.Current.Name -like 'T1,*' } | Select-Object -First 1
    $c = Get-FwCenter $dot
    Click-FwPoint $c.X $c.Y
    Start-Sleep -Milliseconds 200
    Send-FwKeys 'Right'
    Check (Wait-Until { (Title $editor) -like '`*first-light*' }) "a nudge marks the show edited ($(Title $editor))"
    Menu $editor 'File' 'Revert to Saved'
    $revert = Find-FwElement $editor 'Revert*' -Type 'Window' -Timeout 3000 -Optional
    if (-not $revert) { $revert = Find-FwElement $editor 'Revert*' -Type 'Pane' -Timeout 500 -Optional }
    Check ($revert -ne $null -or (Has $editor 'Revert' 'Button')) 'Revert to Saved asks for confirmation'
    Send-FwKeys 'Escape'
    Start-Sleep -Milliseconds 500
    Check (-not (Has $editor 'Revert' 'Button') -and (Title $editor) -like '`*first-light*') 'Escape cancels the Revert dialog and keeps the edit'
    Menu $editor 'File' 'Revert to Saved'
    Check (Wait-Until { Has $editor 'Revert' 'Button' } 3000) 'the Revert dialog opens again'
    Send-FwKeys 'Enter'
    Check (Wait-Until { (Title $editor) -like 'first-light*' } 5000) "Enter chooses Revert ($(Title $editor))"
    $editor = Wait-FwWindow 'first-light*'
    Start-Sleep -Milliseconds 1000 # Revert rebuilds the editor

    # 4. Full screen: F11 fills the monitor, F11 again restores the window.
    $before = $editor.Current.BoundingRectangle
    Send-FwKeys 'F11'
    Start-Sleep -Milliseconds 900
    $screen = [System.Windows.Forms.Screen]::FromHandle([IntPtr]$editor.Current.NativeWindowHandle).Bounds
    $full = $editor.Current.BoundingRectangle
    Check ([int]$full.Width -eq $screen.Width -and [int]$full.Height -eq $screen.Height) "F11 fills the screen ($([int]$full.Width)×$([int]$full.Height) of $($screen.Width)×$($screen.Height))"
    Open-Menu $editor 'View'
    Check (Has $editor 'Exit Full Screen' 'MenuItem') 'View offers Exit Full Screen while full screen'
    Close-Menu
    Send-FwKeys 'F11'
    Start-Sleep -Milliseconds 900
    $after = $editor.Current.BoundingRectangle
    Check ([int]$after.Width -eq [int]$before.Width -and [int]$after.Height -eq [int]$before.Height) 'F11 again restores the window size'

    # 5. Appearance: View › Dark, then the menu shows it chosen.
    Menu $editor 'View' 'Dark'
    Check (MenuChecked $editor 'View' 'Dark') 'View › Appearance › Dark is chosen'
    Check (-not (MenuChecked $editor 'View' 'System')) 'System is no longer chosen'

    # 6. Pane dividers from the keyboard: focus, arrows move 16 points, Home and End the limits.
    $divider = Divider $editor
    $divider.SetFocus()
    Start-Sleep -Milliseconds 200
    Check ((Get-FwFocused).Current.Name -eq 'Sets panel width') 'the Sets panel divider takes keyboard focus'
    $x0 = DividerX $editor
    Send-FwKeys 'Left'
    Start-Sleep -Milliseconds 300
    $x1 = DividerX $editor
    $scale = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds.Width / [System.Windows.SystemParameters]::PrimaryScreenWidth
    Check ([Math]::Abs(($x0 - $x1) - 16 * $scale) -le 2) "Left narrows the Sets panel by 16 points ($x0 → $x1)"
    Send-FwKeys 'Home'
    Start-Sleep -Milliseconds 300
    $xMin = DividerX $editor
    Send-FwKeys 'End'
    Start-Sleep -Milliseconds 300
    $xMax = DividerX $editor
    Check ($xMax - $xMin -gt 100) "Home and End move it to the limits ($xMin, $xMax)"
    Send-FwKeys 'Home', 'Right'
    Start-Sleep -Milliseconds 300
    $remembered = DividerX $editor

    # 7. Closing the last show brings back Welcome with the show in its recent list.
    Send-FwKeys 'Ctrl+W'
    $welcome = Wait-FwWindow 'Welcome to Fieldwork'
    Check (Has $welcome 'first-light' 'ListItem') 'Welcome lists the show under Recent Shows'

    # 8. The sample opens as its own untitled show.
    Invoke-FwElement (E $welcome 'Try the Sample' 'Button')
    $sample = $null
    Check (Wait-Until { $script:sample = @(Get-FwWindows | Where-Object { $_.Current.Name -like '*— Fieldwork' -and $_.Current.Name -notlike 'first-light*' })[0]; $script:sample } 15000) 'Try the Sample opens an editor'
    if ($script:sample) {
        $sampleWindow = $script:sample
        Check ((Title $sampleWindow) -notlike 'first-light*') "the sample is its own document ($(Title $sampleWindow))"
        Open-Menu $sampleWindow 'File'
        Check (-not (Has $sampleWindow "$(Title $sampleWindow -replace ' — Fieldwork$', '')" 'MenuItem')) 'the sample is not added to Open Recent'
        Close-Menu
        Quit-App
    }

    # 9. Restart in the same profile: recent shows, tour progress, appearance and the divider remain.
    Start-App
    $welcome = Wait-FwWindow 'Welcome to Fieldwork'
    $item = Find-FwElement $welcome 'first-light' -Type 'ListItem' -Timeout 3000 -Optional
    Check ($item -ne $null) 'the recent list survives a restart'
    if ($item) { Invoke-FwElement $item }
    $editor = Wait-FwWindow 'first-light*'
    Start-Sleep -Milliseconds 1000
    Check ((Tour $editor) -eq $null) 'the closed tour stays closed after a restart'
    Check (MenuChecked $editor 'View' 'Dark') 'the appearance is remembered'
    Check ([Math]::Abs((DividerX $editor) - $remembered) -le 2) "the Sets panel width is remembered ($remembered, $(DividerX $editor))"

    # 10. Clear Menu empties the recent list, in the menu and on Welcome.
    Menu $editor 'File' 'Clear Menu'
    Open-Menu $editor 'File'
    Check ((Has $editor 'No Recent Shows') -and -not (Has $editor 'first-light' 'MenuItem')) 'Clear Menu empties Open Recent'
    Close-Menu
    Send-FwKeys 'Ctrl+W'
    $welcome = Wait-FwWindow 'Welcome to Fieldwork'
    Check (-not (Has $welcome 'first-light' 'ListItem')) 'Welcome no longer lists the show'
    Quit-App

    # 11. A show that needs a newer Fieldwork opens read-only: the reason shows, Save is off and
    # edits are refused.
    Start-App @($future)
    $readOnly = Wait-FwWindow 'future*'
    Start-Sleep -Milliseconds 800
    $tour = Tour $readOnly
    if ($tour) { Invoke-FwElement (E $tour 'Close' 'Button') }
    Check (Has $readOnly '*open read-only*') 'the window explains that the show is read-only'
    Open-Menu $readOnly 'File'
    Check (-not (E $readOnly 'Save' 'MenuItem').Current.IsEnabled) 'File › Save is unavailable'
    Close-Menu
    $field = E $readOnly 'Field' 'Custom'
    $dot = @($field.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) | Where-Object { $_.Current.Name -like 'T1,*' } | Select-Object -First 1
    $name = $dot.Current.Name
    $c = Get-FwCenter $dot
    Click-FwPoint $c.X $c.Y
    Start-Sleep -Milliseconds 200
    Send-FwKeys 'Right'
    Start-Sleep -Milliseconds 400
    $dot = @($field.FindAll([System.Windows.Automation.TreeScope]::Children, [System.Windows.Automation.Condition]::TrueCondition)) | Where-Object { $_.Current.Name -like 'T1,*' } | Select-Object -First 1
    Check ((Title $readOnly) -notlike '`**' -and ($dot.Current.Name -replace ', selected', '') -eq ($name -replace ', selected', '')) 'a nudge does not change a read-only show'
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
