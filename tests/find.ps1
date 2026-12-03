param(
  [string]$Exe = "rNotes/bin/Release/net481/rNotes.exe",
  [string]$WorkDir = "%TEMP%/rnotes-find"
)

# The editor toolbar has its own search box for the open note. Ctrl+Shift+F
# focuses it; typing highlights every match, Enter moves to the next one,
# Shift+Enter to the previous one, and Escape clears the search.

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
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  public static void Activate(IntPtr h) {
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true); SetForegroundWindow(h); AttachThreadInput(mt, ft, false);
    System.Threading.Thread.Sleep(350);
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

function Start-App {
  $p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
  $d = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 900
  $p
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
New-Item -ItemType Directory -Path $notes | Out-Null
$cfgPath = Join-Path $WorkDir "rnotes.cfg"
if (Test-Path $cfgPath) { Remove-Item $cfgPath -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$body = "one alpha two alpha three"
$text = "Alpha`r`n=====`r`n`r`n$body`r`n"
$utf8 = New-Object System.Text.UTF8Encoding($false)
$notePath = Join-Path $notes "Alpha.md"
[System.IO.File]::WriteAllText($notePath, $text, $utf8)

$p = Start-App
$h = $p.MainWindowHandle
[FN]::Activate($h)
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the note opens ('" + $p.MainWindowTitle + "')")

# ---------------------------------------------------------------- find box
[System.Windows.Forms.SendKeys]::SendWait("^+f")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("alpha")
Start-Sleep -Milliseconds 800
$status = StatusText $h
Assert ($status -match "3 matches") ("the in-note search counts the title and body matches ('" + $status + "')")
Assert ($status -match "1 note") "the note list is not filtered by the in-note search"

# Enter walks forward; Shift+Enter walks back. The count stays the same.
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep -Milliseconds 400
$status = StatusText $h
Assert ($status -match "3 matches") ("Enter keeps the match count ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("+{ENTER}")
Start-Sleep -Milliseconds 400
$status = StatusText $h
Assert ($status -match "3 matches") ("Shift+Enter keeps the match count ('" + $status + "')")

# ---------------------------------------------------------------- no match
[System.Windows.Forms.SendKeys]::SendWait("^a")
Start-Sleep -Milliseconds 150
[System.Windows.Forms.SendKeys]::SendWait("zebra")
Start-Sleep -Milliseconds 800
$status = StatusText $h
Assert ($status -match "No matches") ("a term with no hits says so ('" + $status + "')")

# ---------------------------------------------------------------- clear
[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 600
$status = StatusText $h
Assert (-not ($status -match "matches")) ("Escape clears the search status ('" + $status + "')")
Assert (-not $p.HasExited) "the app is still running"

$after = [System.IO.File]::ReadAllText($notePath)
Assert ($after -eq $text) "searching leaves the note text alone"
Assert (@(Get-ChildItem $notes -Filter "*.md").Count -eq 1) "searching creates no files"
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the note stays open ('" + $p.MainWindowTitle + "')")

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }

Write-Output ("fails=" + $script:fails)
exit $script:fails
