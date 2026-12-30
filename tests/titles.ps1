param(
  [string]$Exe = "",
  [string]$WorkDir = (Join-Path $env:TEMP "rnotes-titles")
)
if (-not $Exe) { $Exe = Join-Path (Split-Path -Path $PSScriptRoot -Parent) "bin\Release\net481\rNotes.exe" }

# A working folder reused from an older build can still hold the old beside-the-exe
# notes\, exports\ and editor\ folders. Remove them (and the app's own data folder)
# before arranging, so a migration never merges a previous run into this one.
foreach ($junk in @("libs", "rNotes", "notes", "exports", "editor", "webview2", "rnotes.cfg")) {
  $stale = Join-Path $WorkDir $junk
  if (Test-Path $stale) { Remove-Item $stale -Recurse -Force }
}
New-Item -ItemType Directory -Path (Join-Path $WorkDir "libs\cfg") -Force | Out-Null

# A note's first line is its file name: the file follows the line when the note is
# saved (autosave, Ctrl+S, switching notes), a name that is taken gets a number, and
# a first line with no usable name leaves the file where it is.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes

Add-Type @"
using System;
using System.Runtime.InteropServices;
public class T {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll", EntryPoint="GetForegroundWindow")] public static extern IntPtr KbFg();
  [DllImport("user32.dll", EntryPoint="GetWindowThreadProcessId")] public static extern uint KbThread(IntPtr h, out uint pid);
  [DllImport("user32.dll", EntryPoint="AttachThreadInput")] public static extern bool KbAttach(uint a, uint b, bool attach);
  [DllImport("kernel32.dll", EntryPoint="GetCurrentThreadId")] public static extern uint KbTid();
  [DllImport("user32.dll", EntryPoint="BringWindowToTop")] public static extern bool KbTop(IntPtr h);
  [DllImport("user32.dll", EntryPoint="SetForegroundWindow")] public static extern bool KbSetFg(IntPtr h);
  [DllImport("user32.dll", EntryPoint="SetFocus")] public static extern IntPtr KbSetFocus(IntPtr h);
  // Takes the foreground: attach to both the current foreground thread and the target
  // thread, raise and focus the window, then detach. No key is injected, so the next
  // SendKeys arrives as typed (an Alt tap to unlock SetForegroundWindow leaves a stale
  // Alt state that turns the next key chord into Alt+<key>).
  public static bool AltBring(IntPtr h) {
    uint pid;
    IntPtr fg = KbFg();
    uint ft = KbThread(fg, out pid);
    uint tt = KbThread(h, out pid);
    uint mt = KbTid();
    KbAttach(mt, ft, true);
    KbAttach(mt, tt, true);
    KbTop(h);
    KbSetFg(h);
    KbSetFocus(h);
    KbAttach(mt, tt, false);
    KbAttach(mt, ft, false);
    System.Threading.Thread.Sleep(80);
    return true;
  }
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
}
"@

. (Join-Path $PSScriptRoot "waits.ps1")

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function Activate($h) {
  $fg = [T]::GetForegroundWindow()
  $ft = [T]::GetWindowThreadProcessId($fg, [IntPtr]::Zero)
  $mt = [T]::GetCurrentThreadId()
  [T]::AttachThreadInput($mt, $ft, $true) | Out-Null
  [T]::AltBring($h) | Out-Null
  [T]::AttachThreadInput($mt, $ft, $false) | Out-Null
  # The window is foreground when the call returns; wait for it to be so, then
  # let the activation paint, instead of sleeping a flat 350 ms.
  $deadline = (Get-Date).AddMilliseconds(400)
  while ((Get-Date) -lt $deadline -and [T]::GetForegroundWindow() -ne $h) { Start-Sleep -Milliseconds 15 }
  Start-Sleep -Milliseconds 40
}

function Click($h, $x, $y) {
  $pt = New-Object T+POINT
  $pt.X = $x; $pt.Y = $y
  [T]::ClientToScreen($h, [ref]$pt) | Out-Null
  [T]::SetCursorPos($pt.X, $pt.Y) | Out-Null
  Start-Sleep -Milliseconds 120
  [T]::mouse_event(2,0,0,0,[IntPtr]::Zero)
  Start-Sleep -Milliseconds 70
  [T]::mouse_event(4,0,0,0,[IntPtr]::Zero)
  # Clicking may open a dialog or move the selection; wait for the app to have
  # handled it rather than for a fixed 400 ms.
  Wait-InputIdle $h 400
  Start-Sleep -Milliseconds 60
}

# Replace the first line of the open note: focus the editor, select line one, type.
function Retype-FirstLine($h, $text) {
  Click $h 600 340
  [System.Windows.Forms.SendKeys]::SendWait("^{HOME}")
  Start-Sleep -Milliseconds 150
  [System.Windows.Forms.SendKeys]::SendWait("+{END}")
  Start-Sleep -Milliseconds 150
  [System.Windows.Forms.SendKeys]::SendWait($text)
  Start-Sleep -Milliseconds 500
}

function Shot($h, $name) {
  $r = New-Object T+RECT
  [T]::GetWindowRect($h, [ref]$r) | Out-Null
  $bmp = New-Object System.Drawing.Bitmap(($r.Right - $r.Left), ($r.Bottom - $r.Top))
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  [T]::PrintWindow($h, $hdc, 2) | Out-Null
  $g.ReleaseHdc($hdc)
  $g.Dispose()
  $dir = Join-Path $WorkDir "shots"
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $bmp.Save((Join-Path $dir ($name + ".png")), [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  Write-Output ("shot " + (Join-Path $dir ($name + ".png")))
}

function StatusText($h) {
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $bar = $all | Where-Object { $_.Current.Name -match "notes" } | Select-Object -First 1
  if ($bar) { return $bar.Current.Name } else { return "" }
}

function Open-Row($h, $row) {
  Click $h 90 (80 + $row * 22 + 11)
  [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
  Start-Sleep -Milliseconds 600
}

function Start-App {
  $p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
  $d = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 3500
  Activate $p.MainWindowHandle
  $p
}

function Stop-App($p) {
  $p.Refresh()
  if ($p.HasExited) { return }
  $p.CloseMainWindow() | Out-Null
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
}

# ---------------------------------------------------------------- arrange
if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
New-Item -ItemType Directory -Path $notes | Out-Null
Set-Content -LiteralPath (Join-Path $notes "Alpha.md") -Value "Alpha`r`n=====`r`n`r`nbody alpha`r`n" -Encoding UTF8
Set-Content -LiteralPath (Join-Path $notes "Beta.md") -Value "Beta`r`n====`r`n`r`nbody beta`r`n" -Encoding UTF8
Set-Content -LiteralPath (Join-Path $notes "Taken.md") -Value "Taken`r`n=====`r`n`r`nbelongs to Taken`r`n" -Encoding UTF8
if (Test-Path (Join-Path $WorkDir "libs\cfg\rnotes.cfg")) { Remove-Item (Join-Path $WorkDir "libs\cfg\rnotes.cfg") -Force }
& (Join-Path $PSScriptRoot "app.ps1") -Exe $Exe -WorkDir $WorkDir

$p = Start-App
$h = $p.MainWindowHandle
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the first note opens ('" + $p.MainWindowTitle + "')")

# ---------------------------------------------------------------- autosave rename
Retype-FirstLine $h "Renamed Alpha"
Start-Sleep -Milliseconds 300
$early = Join-Path $notes "Renamed Alpha.md"
Assert (Test-Path (Join-Path $notes "Alpha.md")) "the file keeps its name until the note is saved"
Assert (-not (Test-Path $early)) "typing alone does not create the new file"

Start-Sleep -Seconds 12
Assert (-not (Test-Path (Join-Path $notes "Alpha.md"))) "autosave moves the note to the file named by its first line"
Assert (Test-Path $early) "the note is now notes\\Renamed Alpha.md"
$body = Get-Content -Raw -LiteralPath $early
Assert ($body -match "body alpha") "the text survives the rename"
Assert ($body -match "^Renamed Alpha") "the first line is the new name"
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - Renamed Alpha") ("the title bar follows the rename ('" + $p.MainWindowTitle + "')")
Shot $h "01-renamed"

# The list is sorted by file name, so the row has to move too.
$rows = @(Get-ChildItem $notes -Filter "*.md" | Sort-Object Name | ForEach-Object { $_.BaseName })
Assert (($rows -join "|") -eq "Beta|Renamed Alpha|Taken") ("the folder holds the renamed note (" + ($rows -join "|") + ")")

# ---------------------------------------------------------------- a taken name
Open-Row $h 0
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - Beta") ("clicking the row opens Beta ('" + $p.MainWindowTitle + "')")
Retype-FirstLine $h "Taken"
Start-Sleep -Milliseconds 300
Save-Note $notes 1200
$taken2 = Join-Path $notes "Taken 2.md"
Assert (Test-Path $taken2) "a name that is taken gets a number instead of overwriting the other note"
$taken2Text = Get-Content -Raw -LiteralPath $taken2
Assert ($taken2Text -match "^Taken 2(`r`n|`n|`r)") "the numbered file's first line carries the number"
Assert (Test-Path (Join-Path $notes "Taken.md")) "the note that owned the name is still there"
Assert ((Get-Content -Raw -LiteralPath (Join-Path $notes "Taken.md")) -match "belongs to Taken") "the other note keeps its text"
Assert (-not (Test-Path (Join-Path $notes "Beta.md"))) "the renamed note left its old file"
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - Taken 2") ("the renamed note stays open ('" + $p.MainWindowTitle + "')")

# Saving again with the same first line must not churn the numbered name.
Click $h 600 340
[System.Windows.Forms.SendKeys]::SendWait("^{END}")
[System.Windows.Forms.SendKeys]::SendWait(" more body")
Start-Sleep -Milliseconds 300
Save-Note $notes 1200
$status = StatusText $h
Assert (Test-Path $taken2) "a numbered note keeps its name on the next save"
Assert (-not (Test-Path (Join-Path $notes "Taken 3.md"))) "the note does not chase the name another note owns"
Assert ((Get-Content -Raw -LiteralPath $taken2) -match "more body") "the second save lands in the numbered file"
Assert (-not ($status -match "could not be renamed")) ("a repeat save reports no rename trouble ('" + $status + "')")

# ---------------------------------------------------------------- no usable name
Retype-FirstLine $h "{DELETE}"
Start-Sleep -Milliseconds 300
Save-Note $notes 1200
Assert (Test-Path $taken2) "an empty first line leaves the file name alone"
Assert (@(Get-ChildItem $notes -Filter "*.md").Count -eq 3) ("no extra file appeared (" + @(Get-ChildItem $notes -Filter "*.md").Count + ")")

# ---------------------------------------------------------------- a name Windows cannot use
Retype-FirstLine $h "A/B:C"
Start-Sleep -Milliseconds 300
Save-Note $notes 1200
Assert (Test-Path (Join-Path $notes "A B C.md")) "characters Windows forbids become spaces"
Assert (-not (Test-Path $taken2)) "the file moved again"

# ---------------------------------------------------------------- heading mark
Retype-FirstLine $h "# Project"
Start-Sleep -Milliseconds 300
Save-Note $notes 1200
Assert (Test-Path (Join-Path $notes "Project.md")) "a leading heading mark is not part of the name"
Assert (-not (Test-Path (Join-Path $notes "# Project.md"))) "the file is not called '# Project.md'"

# ---------------------------------------------------------------- a switch saves too
Retype-FirstLine $h "Project renamed"
Start-Sleep -Milliseconds 300
# Rows: Project, Renamed Alpha, Taken, Taken 2 - the third one is Taken.
Open-Row $h 2
Start-Sleep -Milliseconds 900
Assert (Test-Path (Join-Path $notes "Project renamed.md")) "switching notes saves the outgoing note under its new name"
Assert (-not (Test-Path (Join-Path $notes "Project.md"))) "the outgoing note left its old file"
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - Taken") ("the clicked note is open ('" + $p.MainWindowTitle + "')")

# ---------------------------------------------------------------- reserved device names
# CON, NUL, COM1 and the like are Windows devices whatever extension follows, so
# a note titled after one gets an underscore in its stem and a real file on disk.
Retype-FirstLine $h "CON"
Start-Sleep -Milliseconds 300
Save-Note $notes 1200
$conFile = Join-Path $notes "CON_.md"
Assert (Test-Path $conFile) "a reserved device name gets an underscore (CON_.md)"
Assert (-not (Test-Path (Join-Path $notes "Taken.md"))) "the note left its old file"
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - CON_") ("the device-titled note stays open ('" + $p.MainWindowTitle + "')")
Assert ((Get-Content -Raw -LiteralPath $conFile) -match "belongs to Taken") "the renamed note keeps its text"

Retype-FirstLine $h "NUL.txt"
Start-Sleep -Milliseconds 300
Save-Note $notes 1200
$nulFile = Join-Path $notes "NUL_.txt.md"
Assert (Test-Path $nulFile) "a device name before an extension is broken the same way (NUL_.txt.md)"
Assert (-not (Test-Path $conFile)) "the first device note left its old file"
Assert ((Get-Content -Raw -LiteralPath $nulFile) -match "^NUL\.txt") "the first line itself is left as typed"

Stop-App $p
Start-Sleep -Milliseconds 400

# ---------------------------------------------------------------- every numbered name taken
# FreePath tries Ideas, Ideas 2 ... Ideas 999 and then draws a random suffix; the
# random name has to be checked against the folder as well. A note titled Ideas
# arrives while all 999 numbered files already exist.
Remove-Item (Join-Path $notes "*.md") -Force
$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText((Join-Path $notes "Ideas.md"), "Ideas`r`n`r`nfirst`r`n", $utf8)
for ($n = 2; $n -le 999; $n++) {
  $title = "Ideas " + $n
  [IO.File]::WriteAllText((Join-Path $notes ($title + ".md")), ($title + "`r`n`r`ncopy`r`n"), $utf8)
}
[IO.File]::WriteAllText((Join-Path $notes "Other.md"), "Ideas`r`n`r`nlate arrival`r`n", $utf8)
$p3 = Start-App
Wait-Until { -not (Test-Path (Join-Path $notes "Other.md")) } 8000 | Out-Null
$loose = @(Get-ChildItem $notes -Filter "Ideas *.md" | Where-Object { $_.BaseName -match '^Ideas [0-9a-f]{8}$' })
Assert (-not (Test-Path (Join-Path $notes "Other.md"))) "the late note was moved off its temporary name"
Assert ($loose.Count -eq 1) ("a name past the 999 numbered copies falls back to one random suffix (" + $loose.Count + " found)")
if ($loose.Count -eq 1) {
  $moved = Get-Content -Raw -LiteralPath $loose[0].FullName
  Assert ($moved -match "late arrival") "the moved note is the one titled Ideas"
  Assert ($moved -match ("^" + [regex]::Escape($loose[0].BaseName))) "the moved note's first line carries the random name"
}
Assert (@(Get-ChildItem $notes -Filter "*.md").Count -eq 1000) ("no note was lost or duplicated (" + @(Get-ChildItem $notes -Filter "*.md").Count + ")")

Stop-App $p3
Start-Sleep -Milliseconds 400

# ---------------------------------------------------------------- the welcome guide
$w = Join-Path $notes "Welcome to rNotes.md"
Remove-Item (Join-Path $notes "*.md") -Force
$p2 = Start-App
$h2 = $p2.MainWindowHandle
Assert (Test-Path $w) "first run seeds the guide as notes\\Welcome to rNotes.md"
Assert ($p2.MainWindowTitle -eq "rNotes - Welcome to rNotes") ("the guide opens ('" + $p2.MainWindowTitle + "')")
Stop-App $p2

Write-Output ("fails=" + $script:fails)
exit $script:fails
