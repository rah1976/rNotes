param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-welcome"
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
  [WN]::AltBring($h) | Out-Null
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
$notes = Join-Path $WorkDir "rNotes\notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force
$cfg = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"
if (Test-Path $cfg) { Remove-Item $cfg -Force }

$p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(15)
while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
if ($p.MainWindowHandle -eq 0) { throw "no window" }
Start-Sleep -Milliseconds 3500
$h = $p.MainWindowHandle
Activate $h
Shot $h "01-welcome"

$path = Join-Path $notes "Welcome to rNotes.md"
Assert (Test-Path $path) "first run creates notes\\Welcome to rNotes.md"
$text = Get-Content -Raw -LiteralPath $path
Assert ($text -match "How to format") "the guide explains formatting"
Assert ($text -match '\*\*Bold\*\*') "the guide shows the bold syntax"
Assert ($text -match "\*Italic\*") "the guide shows the italic syntax"
Assert ($text -match "``Inline code``|``") "the guide shows inline code"
Assert ($text -match "## Heading two") "the guide shows hash headings"
Assert ($text -match '```') "the guide shows a fenced code block"
Assert ($text -match "> A quote") "the guide shows a quote"

# ---- the guide is overwritten only after a warning -----------------------
function EditorText($h) {
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  $cond = New-Object System.Windows.Automation.PropertyCondition([System.Windows.Automation.AutomationElement]::ControlTypeProperty, [System.Windows.Automation.ControlType]::Document)
  $doc = $root.FindFirst([System.Windows.Automation.TreeScope]::Descendants, $cond)
  if (-not $doc) { return "" }
  return $doc.GetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern).DocumentRange.GetText(-1)
}

Activate $h
ClickAt $h 600 340
[System.Windows.Forms.SendKeys]::SendWait("MYEDIT")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 600
Assert ((Get-Content -Raw -LiteralPath $path) -match "MYEDIT") "the open note can be edited"

ClickAt $h 112 20
Start-Sleep -Milliseconds 800
Shot $h "02-warning"
[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 600
Assert ((Get-Content -Raw -LiteralPath $path) -match "MYEDIT") "cancelling the warning leaves the note untouched"
# The WebView2 text is not a UIA Document; prove the editor kept its text by
# typing at the end and seeing both words on disk.
Activate $h
ClickAt $h 600 340
[System.Windows.Forms.SendKeys]::SendWait("^{END} STILL-THERE")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 700
$kept = Get-Content -Raw -LiteralPath $path
Assert (($kept -match "MYEDIT") -and ($kept -match "STILL-THERE")) "cancelling keeps the editor as it was"

ClickAt $h 112 20
Start-Sleep -Milliseconds 800
[System.Windows.Forms.SendKeys]::SendWait("%y")
Start-Sleep -Milliseconds 900
$fresh = Get-Content -Raw -LiteralPath $path
Assert ($fresh -notmatch "MYEDIT") "confirming replaces the note with a fresh guide"
Assert ($fresh -match "How to format") "the fresh copy is complete"
Assert ((EditorText $h) -notmatch "MYEDIT") "the editor reloads the fresh copy"
Shot $h "03-reloaded"

$status1 = StatusText $h
Write-Output ("status: " + $status1)
Assert ($status1 -match "\d+ words") "status bar shows the word count"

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
Shot $h "02-recreated"

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }

# ---- a guide left read-only by an older build becomes editable again ------
# Older builds wrote notes\Welcome.md, which is still unlocked at startup.
$legacy = Join-Path $notes "Welcome.md"
Set-Content -LiteralPath $legacy -Value "Hand edited`r`n===================" -NoNewline
(Get-Item $legacy).Attributes = [IO.FileAttributes]::ReadOnly

$p3 = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(15)
while ((Get-Date) -lt $d) { $p3.Refresh(); if ($p3.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
Start-Sleep -Milliseconds 800
# The startup scan may also move the unlocked guide to the name its first line asks for.
$renamedLegacy = Join-Path $notes "Hand edited.md"
$actual = $legacy
if (Test-Path $renamedLegacy) { $actual = $renamedLegacy }
$attrs = (Get-Item $actual).Attributes
Assert (($attrs -band [IO.FileAttributes]::ReadOnly) -eq 0) "a read-only guide from an older build is unlocked at startup"
Assert ((Get-Content -Raw -LiteralPath $actual) -match "Hand edited") "unlocking does not rewrite the note"
$p3.CloseMainWindow() | Out-Null
if (-not $p3.WaitForExit(5000)) { $p3.Kill() }

Write-Output ("fails=" + $script:fails)
exit $script:fails
