param(
  [string]$Exe = "rNotes/bin/Release/net481/rNotes.exe",
  [string]$WorkDir = "%TEMP%/rnotes-welcome"
)
# The welcome guide must exist on first run, showcase every markdown feature, be
# deletable, and come back from the book button. The status bar must show a word count.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class WN {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function Activate($h) {
  $fg = [WN]::GetForegroundWindow()
  $ft = [WN]::GetWindowThreadProcessId($fg, [IntPtr]::Zero)
  $mt = [WN]::GetCurrentThreadId()
  [WN]::AttachThreadInput($mt, $ft, $true) | Out-Null
  [WN]::SetForegroundWindow($h) | Out-Null
  [WN]::AttachThreadInput($mt, $ft, $false) | Out-Null
  Start-Sleep -Milliseconds 350
}

function ClickAt($h, $x, $y) {
  $pt = New-Object WN+POINT
  $pt.X = $x; $pt.Y = $y
  [WN]::ClientToScreen($h, [ref]$pt) | Out-Null
  [WN]::SetCursorPos($pt.X, $pt.Y) | Out-Null
  Start-Sleep -Milliseconds 120
  [WN]::mouse_event(2,0,0,0,[IntPtr]::Zero)
  Start-Sleep -Milliseconds 70
  [WN]::mouse_event(4,0,0,0,[IntPtr]::Zero)
  Start-Sleep -Milliseconds 450
}

function Shot($h, $name) {
  $r = New-Object WN+RECT
  [WN]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap($w, $hh)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  [WN]::PrintWindow($h, $hdc, 2) | Out-Null
  $g.ReleaseHdc($hdc)
  $g.Dispose()
  $dir = Join-Path $WorkDir "shots"
  if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $bmp.Save((Join-Path $dir ($name + ".png")), [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

function WindowTitle($h) {
  return ([System.Windows.Automation.AutomationElement]::FromHandle($h)).Current.Name
}

function StatusText($h) {
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $bar = $all | Where-Object { $_.Current.Name -match "words" } | Select-Object -First 1
  if ($bar) { return $bar.Current.Name } else { return "" }
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force
$cfg = Join-Path $WorkDir "rnotes.cfg"
if (Test-Path $cfg) { Remove-Item $cfg -Force }

$p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(15)
while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
if ($p.MainWindowHandle -eq 0) { throw "no window" }
Start-Sleep -Milliseconds 900
$h = $p.MainWindowHandle
Activate $h
Shot $h "01-welcome"

$path = Join-Path $notes "Welcome.md"
Assert (Test-Path $path) "first run creates notes\\Welcome.md"
$text = Get-Content -Raw -LiteralPath $path
Assert ($text -match "How to format") "the guide explains formatting"
Assert ($text -match '\*\*Bold\*\*') "the guide shows the bold syntax"
Assert ($text -match "\*Italic\*") "the guide shows the italic syntax"
Assert ($text -match "``Inline code``|``") "the guide shows inline code"
Assert ($text -match "## Heading two") "the guide shows hash headings"
Assert ($text -match '```') "the guide shows a fenced code block"
Assert ($text -match "> A quote") "the guide shows a quote"

$attrs = (Get-Item $path).Attributes
Assert (($attrs -band [IO.FileAttributes]::ReadOnly) -ne 0) "the guide is read-only on disk"
Assert ((WindowTitle $h) -like "*read-only*") ("the title marks the note read-only: '" + (WindowTitle $h) + "'")

Activate $h
ClickAt $h 600 340
[System.Windows.Forms.SendKeys]::SendWait("zzz")
Start-Sleep -Milliseconds 700
$after = Get-Content -Raw -LiteralPath $path
Assert ($after -eq $text) "typing does not modify a read-only note"
Assert ((StatusText $h) -match "Read-only") "the status bar says the note is read-only"

[System.Windows.Forms.SendKeys]::SendWait("^+l")
Start-Sleep -Milliseconds 600
$attrs2 = (Get-Item $path).Attributes
Assert (($attrs2 -band [IO.FileAttributes]::ReadOnly) -eq 0) "Ctrl+Shift+L unlocks the note"
[System.Windows.Forms.SendKeys]::SendWait("X")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 700
$edited = Get-Content -Raw -LiteralPath $path
Assert ($edited -ne $text) "an unlocked note can be edited and saved"

[System.Windows.Forms.SendKeys]::SendWait("^+l")
Start-Sleep -Milliseconds 600
$attrs3 = (Get-Item $path).Attributes
Assert (($attrs3 -band [IO.FileAttributes]::ReadOnly) -ne 0) "Ctrl+Shift+L locks it again"

$status1 = StatusText $h
Write-Output ("status: " + $status1)
Assert ($status1 -match "\d+ words") "status bar shows the word count"

ClickAt $h 112 20
Start-Sleep -Milliseconds 600
Assert ((WindowTitle $h) -like "rNotes - Welcome*") ("the book button opens the guide: '" + (WindowTitle $h) + "'")

ClickAt $h 82 20
Start-Sleep -Milliseconds 700
[System.Windows.Forms.SendKeys]::SendWait("%y")
Start-Sleep -Milliseconds 800
Assert (-not (Test-Path $path)) "the guide can be deleted"

ClickAt $h 112 20
Start-Sleep -Milliseconds 900
Assert (Test-Path $path) "the book button recreates the guide"
$text2 = Get-Content -Raw -LiteralPath $path
Assert ($text2 -match "Welcome to rNotes" -and $text2 -match "How to format") "the recreated guide is complete"
Assert ((WindowTitle $h) -like "rNotes - Welcome*") "the recreated guide opens"
$attrs4 = (Get-Item $path).Attributes
Assert (($attrs4 -band [IO.FileAttributes]::ReadOnly) -ne 0) "the recreated guide is read-only again"
Shot $h "02-recreated"

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }
Write-Output ("fails=" + $script:fails)
exit $script:fails
