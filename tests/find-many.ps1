param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-find-many"
)
if (-not $Exe) { $Exe = Join-Path (Split-Path -Path $PSScriptRoot -Parent) "bin\Release\net481\rNotes.exe" }

# In-note search on a note with more matches than Monaco's findMatches default
# limit (999). The search must still count every match and move to the exact match
# the host asks for - Shift+Enter from the first match wraps to the LAST match
# (line 1203), and Enter from there wraps back to the first.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class FM {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool SetFocus(IntPtr h);
  public static void Activate(IntPtr h) {
    uint pid;
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, out pid);
    uint tt = GetWindowThreadProcessId(h, out pid);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true);
    AttachThreadInput(mt, tt, true);
    SetForegroundWindow(h);
    SetFocus(h);
    AttachThreadInput(mt, tt, false);
    AttachThreadInput(mt, ft, false);
    System.Threading.Thread.Sleep(120);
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
function Wait-Status($h, $pattern, $ms) {
  $deadline = (Get-Date).AddMilliseconds($ms)
  while ((Get-Date) -lt $deadline) {
    $s = StatusText $h
    if ($s -match $pattern) { return $s }
    Start-Sleep -Milliseconds 80
  }
  return (StatusText $h)
}

if (Test-Path $WorkDir) { Remove-Item $WorkDir -Recurse -Force }
$notes = Join-Path $WorkDir "rNotes\notes"
New-Item -ItemType Directory -Path $notes -Force | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$lines = @("Many", "=====", "")
for ($i = 1; $i -le 1200; $i++) { $lines += "aaa" }
[IO.File]::WriteAllText((Join-Path $notes "Many.md"), (($lines -join "`r`n") + "`r`n"), $utf8)
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
Start-Sleep -Milliseconds 4000
$h = $p.MainWindowHandle
[FM]::Activate($h)

$status = Wait-Status $h "1201 words" 8000
Assert ($status -match "1201 words") ("the 1 200-line note is open (" + $status + ")")

[System.Windows.Forms.SendKeys]::SendWait("^+f")
Start-Sleep -Milliseconds 250
[System.Windows.Forms.SendKeys]::SendWait("aaa")
$status = Wait-Status $h "1200 matches" 4000
Assert ($status -match "1200 matches") ("the search counts all 1 200 matches (" + $status + ")")
Assert ($status -match "4:4") ("the first match is selected first (" + $status + ")")

[System.Windows.Forms.SendKeys]::SendWait("+{ENTER}")
$status = Wait-Status $h "1203:" 4000
Assert ($status -match "1200 matches, 1203:") ("Shift+Enter wraps to the LAST match past the 999 limit (" + $status + ")")

[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
$status = Wait-Status $h "1200 matches, 4:" 4000
Assert ($status -match "1200 matches, 4:4") ("Enter from the last match wraps back to the first (" + $status + ")")

[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 400
$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }

Write-Output ("fails=" + $script:fails)
exit $script:fails
