param(
  [string]$Exe = "",
  [string]$WorkDir = (Join-Path $env:TEMP "rnotes-find")
)
if (-not $Exe) { $Exe = Join-Path (Split-Path -Path $PSScriptRoot -Parent) "bin\Release\net481\rNotes.exe" }

# A working folder reused from an older build can still hold the old beside-the-exe
# notes\, exports\ and editor\ folders. Remove them (and the app's own data folder)
# before arranging, so a migration never merges a previous run into this one.
foreach ($junk in @("rNotes", "notes", "exports", "editor", "webview2", "rnotes.cfg")) {
  $stale = Join-Path $WorkDir $junk
  if (Test-Path $stale) { Remove-Item $stale -Recurse -Force }
}
New-Item -ItemType Directory -Path (Join-Path $WorkDir "rNotes\lib\cfg") -Force | Out-Null

# Ctrl+F finds in the open note's content: the box at the right of the editor
# toolbar. Typing highlights every match, Enter/F3 moves to the next one,
# Shift+Enter to the previous one, and the Match case button narrows the search
# to the exact case. The find text stays in its box when the note switches, so
# the next note is searched for the same string straight away. Escape in the box
# or in the editor, or the X in the box, clears it.
# Ctrl+Shift+F focuses the sidebar search box, which filters the note list and
# has its own X that clears the filter and shows all notes.

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class FN {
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
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  public static void Activate(IntPtr h) {
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true); AltBring(h); AttachThreadInput(mt, ft, false);
    System.Threading.Thread.Sleep(350);
  }
  public static void Click(IntPtr h, int x, int y) {
    POINT p = new POINT(); p.X = x; p.Y = y;
    ClientToScreen(h, ref p);
    SetCursorPos(p.X, p.Y);
    System.Threading.Thread.Sleep(120);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(70);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(400);
  }
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function StatusText($h) {
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $bar = $all | Where-Object { $_.Current.Name -match "words" } | Select-Object -First 1
  if ($bar) { return $bar.Current.Name } else { return "" }
}

function PositionText($status) {
  if ($status -match "(\d+:\d+)") { return $matches[1] } else { return "" }
}

function Start-App {
  $p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
  $d = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 3500
  $p
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
New-Item -ItemType Directory -Path $notes | Out-Null
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"
if (Test-Path $cfgPath) { Remove-Item $cfgPath -Force }
& (Join-Path $PSScriptRoot "app.ps1") -Exe $Exe -WorkDir $WorkDir

$utf8 = New-Object System.Text.UTF8Encoding($false)
$alphaText = "Alpha`r`n=====`r`n`r`none alpha two alpha three`r`n"
$betaText = "Beta`r`n====`r`n`r`nbody beta alpha`r`n"
$alphaPath = Join-Path $notes "Alpha.md"
$betaPath = Join-Path $notes "Beta.md"
[System.IO.File]::WriteAllText($alphaPath, $alphaText, $utf8)
[System.IO.File]::WriteAllText($betaPath, $betaText, $utf8)

$p = Start-App
$h = $p.MainWindowHandle
[FN]::Activate($h)
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the first note opens ('" + $p.MainWindowTitle + "')")

# ---------------------------------------------------------------- sidebar X
[System.Windows.Forms.SendKeys]::SendWait("^+f")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("Al")
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "1 note") ("Ctrl+Shift+F focuses the sidebar search and filters to Alpha ('" + $status + "')")

[FN]::Click($h, 168, 60)
Start-Sleep -Milliseconds 700
$status = StatusText $h
if (-not ($status -match "2 notes")) {
  # A click can be swallowed while the window settles into the foreground; retry once.
  [FN]::Click($h, 168, 60)
  Start-Sleep -Milliseconds 700
  $status = StatusText $h
}
Assert ($status -match "2 notes") ("the sidebar X clears the filter and shows both notes ('" + $status + "')")
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") "clearing the sidebar search leaves the open note alone"

# ---------------------------------------------------------------- in-note search
[System.Windows.Forms.SendKeys]::SendWait("^f")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("alpha")
Start-Sleep -Milliseconds 800
$status = StatusText $h
Assert ($status -match "3 matches") ("Ctrl+F searches the note content and counts the title and body matches ('" + $status + "')")
Assert ($status -match "2 notes") "the note list is not filtered by the in-note search"

# Enter walks forward; Shift+Enter walks back. The count stays the same.
$before = PositionText (StatusText $h)
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep -Milliseconds 400
$status = StatusText $h
Assert ($status -match "3 matches") ("Enter keeps the match count ('" + $status + "')")
Assert ((PositionText $status) -ne $before) ("Enter moves to the next match (" + $before + " -> " + (PositionText $status) + ")")

# F3 is the find-next key even when the editor, not the find box, has focus.
[FN]::Click($h, 600, 340)
Start-Sleep -Milliseconds 300
$before = PositionText (StatusText $h)
[System.Windows.Forms.SendKeys]::SendWait("{F3}")
Start-Sleep -Milliseconds 400
$status = StatusText $h
Assert ($status -match "3 matches") ("F3 keeps the match count ('" + $status + "')")
Assert ((PositionText $status) -ne $before) ("F3 moves to the next match from the editor (" + $before + " -> " + (PositionText $status) + ")")

[System.Windows.Forms.SendKeys]::SendWait("+{F3}")
Start-Sleep -Milliseconds 400
$status = StatusText $h
Assert ($status -match "3 matches") ("Shift+F3 keeps the match count ('" + $status + "')")

# ---------------------------------------------------------------- match case
# The Aa button is the right end of the find box. Checked, only the two lowercase
# 'alpha' in the body match; the title's 'Alpha' drops out.
[FN]::Click($h, 915, 20)
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "2 matches") ("Match case narrows the count to the exact case ('" + $status + "')")
Assert ($status -match "4:10") ("the first exact-case match is selected (" + (PositionText $status) + ")")
[FN]::Click($h, 915, 20)
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "3 matches") ("Match case off counts both cases again ('" + $status + "')")

# ---------------------------------------------------------------- persists across notes
# The find text stays in its box when the note switches: Beta is searched at
# once for the same term, and switching back searches Alpha again.
[FN]::Click($h, 90, 113)
Start-Sleep -Milliseconds 900
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - Beta") ("clicking Beta opens it ('" + $p.MainWindowTitle + "')")
$status = StatusText $h
Assert ($status -match "1 match") ("switching notes keeps the find text and searches the new note ('" + $status + "')")

[FN]::Click($h, 90, 92)
Start-Sleep -Milliseconds 900
$p.Refresh()
$status = StatusText $h
Assert ($status -match "3 matches") ("switching back searches Alpha again ('" + $status + "')")

# ---------------------------------------------------------------- Escape clears
# Escape in the editor clears the find text and the highlights; F3 then has no
# term to repeat, and the next typed term is searched from an empty box.
[FN]::Click($h, 600, 340)
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert (-not ($status -match "matches")) ("Escape in the editor clears the search ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("{F3}")
Start-Sleep -Milliseconds 400
$status = StatusText $h
Assert (-not ($status -match "matches")) ("F3 after Escape has no term to repeat ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("two")
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "1 match") ("the cleared box takes a new term ('" + $status + "')")

# ---------------------------------------------------------------- find box X
[FN]::Click($h, 883, 20)
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert (-not ($status -match "matches")) ("the find box X clears the search ('" + $status + "')")
Assert ($status -match "2 notes") "clearing the find leaves the list alone"

# ---------------------------------------------------------------- no match
[System.Windows.Forms.SendKeys]::SendWait("^f")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("zebra")
Start-Sleep -Milliseconds 800
$status = StatusText $h
Assert ($status -match "No matches") ("a term with no hits says so ('" + $status + "')")

[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 600
$status = StatusText $h
Assert (-not ($status -match "matches")) ("Escape clears the search status ('" + $status + "')")
Assert (-not $p.HasExited) "the app is still running"

$afterAlpha = [System.IO.File]::ReadAllText($alphaPath)
$afterBeta = [System.IO.File]::ReadAllText($betaPath)
Assert ($afterAlpha -eq $alphaText -and $afterBeta -eq $betaText) "searching leaves the notes alone"
Assert (@(Get-ChildItem $notes -Filter "*.md").Count -eq 2) "searching creates no files"
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the note stays open ('" + $p.MainWindowTitle + "')")

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }

Write-Output ("fails=" + $script:fails)
exit $script:fails
