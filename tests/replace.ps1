param(
  [string]$Exe = "",
  [string]$WorkDir = (Join-Path $env:TEMP "rnotes-replace")
)
if (-not $Exe) { $Exe = Join-Path (Split-Path -Path $PSScriptRoot -Parent) "bin\Release\net481\rNotes.exe" }

# Find and replace in the open note. Ctrl+R opens the replace row under the
# editor toolbar and puts the caret in the replacement box (or in the find box
# when it is still empty). Enter or the Replace button replaces the current
# match and selects the next one; Replace all replaces every match. The Match
# case button (Aa) applies to finding and replacing alike.
# The find and replace text stay in their boxes when the note switches, so the
# same string can be found or replaced in the next note without retyping it.
# Escape in the editor or in a box clears both texts and hides the replace row;
# the X in the find box clears only the search, the X in the replace box clears
# only the replacement.

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class RP {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll", EntryPoint="GetForegroundWindow")] public static extern IntPtr KbFg();
  [DllImport("user32.dll", EntryPoint="GetWindowThreadProcessId")] public static extern uint KbThread(IntPtr h, out uint pid);
  [DllImport("user32.dll", EntryPoint="AttachThreadInput")] public static extern bool KbAttach(uint a, uint b, bool attach);
  [DllImport("kernel32.dll", EntryPoint="GetCurrentThreadId")] public static extern uint KbTid();
  [DllImport("user32.dll", EntryPoint="BringWindowToTop")] public static extern bool KbTop(IntPtr h);
  [DllImport("user32.dll", EntryPoint="SetForegroundWindow")] public static extern bool KbSetFg(IntPtr h);
  [DllImport("user32.dll", EntryPoint="SetFocus")] public static extern IntPtr KbSetFocus(IntPtr h);
  // Takes the foreground without injecting a key (a stale Alt state would turn
  // the next SendKeys chord into an Alt combination).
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

if (Test-Path $WorkDir) { Remove-Item $WorkDir -Recurse -Force }
$notes = Join-Path $WorkDir "notes"
New-Item -ItemType Directory -Path $notes -Force | Out-Null
& (Join-Path $PSScriptRoot "app.ps1") -Exe $Exe -WorkDir $WorkDir

$utf8 = New-Object System.Text.UTF8Encoding($false)
$alphaText = "Alpha`r`n=====`r`n`r`nred green Red blue red`r`n"
$betaText = "Beta`r`n====`r`n`r`nbody beta red`r`n"
$gammaText = "Gamma`r`n=====`r`n`r`ntick tick tick`r`n"
$alphaPath = Join-Path $notes "Alpha.md"
$betaPath = Join-Path $notes "Beta.md"
$gammaPath = Join-Path $notes "Gamma.md"
[System.IO.File]::WriteAllText($alphaPath, $alphaText, $utf8)
[System.IO.File]::WriteAllText($betaPath, $betaText, $utf8)
[System.IO.File]::WriteAllText($gammaPath, $gammaText, $utf8)

$p = Start-App
$h = $p.MainWindowHandle
[RP]::Activate($h)
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the first note opens ('" + $p.MainWindowTitle + "')")

# ---------------------------------------------------------------- replace one
[System.Windows.Forms.SendKeys]::SendWait("^f")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("red")
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "3 matches") ("Ctrl+F counts the matches ('" + $status + "')")

[System.Windows.Forms.SendKeys]::SendWait("^r")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("blue")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep -Milliseconds 800
$status = StatusText $h
Assert ($status -match "Replaced 1 match") ("Ctrl+R and Enter replace the current match ('" + $status + "')")
Assert ($status -match "2 matches left") ("the status counts the matches left ('" + $status + "')")
Assert ($status -match "4:15") ("the next match is selected after the replacement (" + (PositionText $status) + ")")

$onDisk = [System.IO.File]::ReadAllText($alphaPath)
Assert ($onDisk -eq $alphaText) "replacing edits the editor without writing the file yet"

[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 900
$onDisk = [System.IO.File]::ReadAllText($alphaPath)
Assert ($onDisk -eq "Alpha`r`n=====`r`n`r`nblue green Red blue red`r`n") ("Ctrl+S writes the replaced text ('" + ($onDisk -replace "`r`n", "\n") + "')")

# ---------------------------------------------------------------- persists across notes
# The find and replace text stay in their boxes: Beta is searched at once, and
# Enter in the replace box uses the replacement typed in Alpha.
[RP]::Click($h, 90, 113)
Start-Sleep -Milliseconds 900
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - Beta") ("clicking Beta opens it ('" + $p.MainWindowTitle + "')")
$status = StatusText $h
Assert ($status -match "1 match") ("switching notes keeps the find text and searches the new note ('" + $status + "')")

[System.Windows.Forms.SendKeys]::SendWait("^r")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep -Milliseconds 800
$status = StatusText $h
Assert ($status -match "Replaced 1 match") ("Ctrl+R in the next note keeps the replacement text ('" + $status + "')")
Assert ($status -match "no matches left") ("the replaced note has no match left ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 900
$onDisk = [System.IO.File]::ReadAllText($betaPath)
Assert ($onDisk -eq "Beta`r`n====`r`n`r`nbody beta blue`r`n") ("the persisted replacement was written to Beta ('" + ($onDisk -replace "`r`n", "\n") + "')")

[RP]::Click($h, 90, 92)
Start-Sleep -Milliseconds 900
$p.Refresh()
$status = StatusText $h
Assert ($status -match "2 matches") ("switching back searches Alpha again ('" + $status + "')")

# ---------------------------------------------------------------- match case
# Aa narrows the search to the exact case: only the lowercase 'red' matches, so
# Replace all leaves 'Red' alone.
[RP]::Click($h, 915, 20)
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "1 match") ("Match case narrows the count to the exact case ('" + $status + "')")
[RP]::Click($h, 889, 60)
Start-Sleep -Milliseconds 800
$status = StatusText $h
Assert ($status -match "Replaced 1 match") ("Replace all with Match case replaces only the exact case ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 900
$onDisk = [System.IO.File]::ReadAllText($alphaPath)
Assert ($onDisk -eq "Alpha`r`n=====`r`n`r`nblue green Red blue blue`r`n") ("Replace all under Match case wrote only the lowercase match ('" + ($onDisk -replace "`r`n", "\n") + "')")
[RP]::Click($h, 915, 20)
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "1 match") ("Match case off counts the remaining 'Red' again ('" + $status + "')")

# ---------------------------------------------------------------- replace all
# Gamma: three matches, Replace all replaces every one of them.
[RP]::Click($h, 90, 135)
Start-Sleep -Milliseconds 900
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - Gamma") ("clicking Gamma opens it ('" + $p.MainWindowTitle + "')")
[System.Windows.Forms.SendKeys]::SendWait("^f")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("tick")
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "3 matches") ("Gamma counts its three matches ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("^r")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("tock")
Start-Sleep -Milliseconds 400
[RP]::Click($h, 889, 60)
Start-Sleep -Milliseconds 800
$status = StatusText $h
Assert ($status -match "Replaced 3 matches") ("the Replace all button replaces every match ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 900
$onDisk = [System.IO.File]::ReadAllText($gammaPath)
Assert ($onDisk -eq "Gamma`r`n=====`r`n`r`ntock tock tock`r`n") ("Replace all wrote every match ('" + ($onDisk -replace "`r`n", "\n") + "')")

# ---------------------------------------------------------------- Escape clears
# Escape in the editor clears both texts and hides the replace row: Ctrl+R then
# puts the caret in the (empty) find box, so the next typed term is searched.
[RP]::Click($h, 600, 340)
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert (-not ($status -match "matches")) ("Escape in the editor clears the search ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("^r")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("tock")
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "3 matches") ("after Escape, Ctrl+R starts again in the empty find box ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 500

# ---------------------------------------------------------------- replace box X
# The X in the replace box clears only the replacement: the find text and its
# matches stay, and the next replace uses what is typed after the X.
[System.Windows.Forms.SendKeys]::SendWait("^f")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("tock")
Start-Sleep -Milliseconds 700
[System.Windows.Forms.SendKeys]::SendWait("^r")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("xyz")
Start-Sleep -Milliseconds 400
[RP]::Click($h, 747, 60)
Start-Sleep -Milliseconds 500
$status = StatusText $h
Assert ($status -match "3 matches") ("the replace box X leaves the find text and its matches alone ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("Q")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep -Milliseconds 800
$status = StatusText $h
Assert ($status -match "Replaced 1 match") ("the replacement typed after the X is the one used ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 900
$onDisk = [System.IO.File]::ReadAllText($gammaPath)
Assert ($onDisk -eq "Gamma`r`n=====`r`n`r`nQ tock tock`r`n") ("the cleared replacement was not kept ('" + ($onDisk -replace "`r`n", "\n") + "')")

# ---------------------------------------------------------------- find box X
# The X in the find box clears the search only.
[RP]::Click($h, 883, 20)
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert (-not ($status -match "matches")) ("the find box X clears the search ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("^r")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("Q")
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "1 match") ("after the find X, Ctrl+R starts again in the empty find box ('" + $status + "')")

# ---------------------------------------------------------------- no match
# A term with no match replaces nothing and says so.
[System.Windows.Forms.SendKeys]::SendWait("^f")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("zebra")
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "No matches") ("a term with no hits says so ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("^r")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("z")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep -Milliseconds 700
$status = StatusText $h
Assert ($status -match "No matches") ("replacing a term with no hits says so ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 800
$onDisk = [System.IO.File]::ReadAllText($gammaPath)
Assert ($onDisk -eq "Gamma`r`n=====`r`n`r`nQ tock tock`r`n") "a replace with no match leaves the note alone"

[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 500
Assert (-not $p.HasExited) "the app is still running"
Assert ($p.MainWindowTitle -eq "rNotes - Gamma") ("the note stays open ('" + $p.MainWindowTitle + "')")

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }

Write-Output ("fails=" + $script:fails)
exit $script:fails
