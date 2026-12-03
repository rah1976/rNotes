param(
  [string]$Exe = "rNotes/bin/Release/net481/rNotes.exe",
  [string]$WorkDir = "%TEMP%/rnotes-font"
)
# Font/size picker: opening must be instant (a 227-item ContextMenuStrip took ~2.7 s),
# a selection must reach the editor and the settings file, and it must survive a restart.

Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class N {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cw, int ch, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function Activate($h) {
  $fg = [N]::GetForegroundWindow()
  $ft = [N]::GetWindowThreadProcessId($fg, [IntPtr]::Zero)
  $mt = [N]::GetCurrentThreadId()
  [N]::AttachThreadInput($mt, $ft, $true) | Out-Null
  [N]::SetForegroundWindow($h) | Out-Null
  [N]::AttachThreadInput($mt, $ft, $false) | Out-Null
  Start-Sleep -Milliseconds 400
}

function Shot($h, $name) {
  $r = New-Object N+RECT
  [N]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap($w, $hh)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  [N]::PrintWindow($h, $hdc, 2) | Out-Null
  $g.ReleaseHdc($hdc)
  $g.Dispose()
  $dir = Join-Path $WorkDir "shots"
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $bmp.Save((Join-Path $dir ($name + ".png")), [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force
$notes = Join-Path $WorkDir "notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
$cfgPath = Join-Path $WorkDir "rnotes.cfg"
if (Test-Path $cfgPath) { Remove-Item $cfgPath -Force }

$p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(15)
while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
if ($p.MainWindowHandle -eq 0) { throw "no window" }
$h = $p.MainWindowHandle
[N]::SetWindowPos($h, [IntPtr]::Zero, 960, 300, 900, 700, 0x0040) | Out-Null
Activate $h
Start-Sleep -Milliseconds 600

$root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
$all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
$pill = $all | Where-Object { $_.Current.Name -eq "Segoe UI" } | Select-Object -First 1
if (-not $pill) { Write-Output "FAIL  font pill not found"; $p.Kill(); exit 1 }
$b = $pill.Current.BoundingRectangle
$cx = [int]($b.Left + $b.Width / 2); $cy = [int]($b.Top + $b.Height / 2)

# activating click, then the real click on the pill
[N]::SetCursorPos(1400, 700) | Out-Null
Start-Sleep -Milliseconds 100
[N]::mouse_event(2,0,0,0,[IntPtr]::Zero); Start-Sleep -Milliseconds 60
[N]::mouse_event(4,0,0,0,[IntPtr]::Zero); Start-Sleep -Milliseconds 300

$clock = [System.Diagnostics.Stopwatch]::StartNew()
[N]::SetCursorPos($cx, $cy) | Out-Null
Start-Sleep -Milliseconds 100
[N]::mouse_event(2,0,0,0,[IntPtr]::Zero); Start-Sleep -Milliseconds 60
[N]::mouse_event(4,0,0,0,[IntPtr]::Zero)
Start-Sleep -Milliseconds 600
$openMs = $clock.ElapsedMilliseconds
Shot $h "01-picker"

Assert ($openMs -lt 1000) ("font picker opens without freezing the UI (" + $openMs + " ms)")

[System.Windows.Forms.SendKeys]::SendWait("{DOWN}{DOWN}{DOWN}{DOWN}")
Start-Sleep -Milliseconds 200
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep -Milliseconds 800
Shot $h "02-picked"

$cfg = @{}
foreach ($line in Get-Content $cfgPath) {
  if ($line -match "^([^#][^=]*)=(.*)$") { $cfg[$matches[1].Trim()] = $matches[2].Trim() }
}
Assert ($cfg.ContainsKey("font") -and $cfg["font"] -ne "Segoe UI") ("settings saved the chosen font (" + $cfg["font"] + ")")

$all2 = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
$pills = @($all2 | Where-Object { $_.Current.BoundingRectangle.Width -eq 176 })
$shown = if ($pills.Count -gt 0) { $pills[0].Current.Name } else { "" }
Assert ($shown -eq $cfg["font"]) ("the pill shows the new font ('" + $shown + "')")

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }

$p2 = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(15)
while ((Get-Date) -lt $d) { $p2.Refresh(); if ($p2.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
Start-Sleep -Milliseconds 900
$root2 = [System.Windows.Automation.AutomationElement]::FromHandle($p2.MainWindowHandle)
$all3 = $root2.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
$pill2 = $all3 | Where-Object { $_.Current.BoundingRectangle.Width -eq 176 } | Select-Object -First 1
Assert ($pill2 -ne $null -and $pill2.Current.Name -eq $cfg["font"]) "the font survives a restart"
$p2.CloseMainWindow() | Out-Null
if (-not $p2.WaitForExit(5000)) { $p2.Kill() }

# ---------------------------------------------------------------- unknown family
# A font that is no longer installed (or a hand-edited name) must not leave the
# pill naming a face the editor is not using.
$cfgText = Get-Content -Raw -LiteralPath $cfgPath
$cfgText = $cfgText -replace "(?m)^font=.*$", "font=No Such Font Family"
Set-Content -LiteralPath $cfgPath -Value $cfgText -Encoding ASCII

$p3 = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(15)
while ((Get-Date) -lt $d) { $p3.Refresh(); if ($p3.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
Start-Sleep -Milliseconds 900
$root3 = [System.Windows.Automation.AutomationElement]::FromHandle($p3.MainWindowHandle)
$all4 = $root3.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
$pill3 = $all4 | Where-Object { [int]$_.Current.BoundingRectangle.Width -eq 176 } | Select-Object -First 1
$shown3 = if ($pill3) { $pill3.Current.Name } else { "" }
Assert ($shown3.Length -gt 0 -and $shown3 -ne "No Such Font Family") ("an unknown font falls back to a real family on the pill ('" + $shown3 + "')")
$p3.CloseMainWindow() | Out-Null
if (-not $p3.WaitForExit(5000)) { $p3.Kill() }

$cfg3 = @{}
foreach ($line in Get-Content $cfgPath) {
  if ($line -match "^([^#][^=]*)=(.*)$") { $cfg3[$matches[1].Trim()] = $matches[2].Trim() }
}
Assert ($cfg3["font"] -eq $shown3) ("the family actually in use is saved back (" + $cfg3["font"] + ")")

Write-Output ("fails=" + $script:fails)
exit $script:fails
