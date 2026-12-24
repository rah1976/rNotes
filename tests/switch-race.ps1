param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-switch-race"
)
if (-not $Exe) { $Exe = Join-Path (Split-Path -Path $PSScriptRoot -Parent) "bin\Release\net481\rNotes.exe" }

# A keystroke typed into a large note and a click on another note row right after it:
# the page's change message for the outgoing note is still in flight when the switch
# happens. The switch must not let that message land in the note that opens next
# (the editor's text is requested before the switch), and the keystroke must be
# saved with the note it was typed in.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class SR {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [DllImport("user32.dll", EntryPoint="keybd_event")] public static extern void kbTap(byte vk, byte scan, uint flags, UIntPtr extra);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  public static void Activate(IntPtr h) {
    uint pid;
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, out pid);
    uint tt = GetWindowThreadProcessId(h, out pid);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true);
    AttachThreadInput(mt, tt, true);
    SetForegroundWindow(h);
    AttachThreadInput(mt, tt, false);
    AttachThreadInput(mt, ft, false);
    System.Threading.Thread.Sleep(100);
  }
  public static void Click(IntPtr h, int x, int y) {
    POINT p = new POINT(); p.X = x; p.Y = y; ClientToScreen(h, ref p);
    SetCursorPos(p.X, p.Y); System.Threading.Thread.Sleep(100);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(60);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(350);
  }
  // A click with no pause before it: the note switch is handled while the page is
  // still busy with the keystroke's change message.
  public static void ClickNow(IntPtr h, int x, int y) {
    POINT p = new POINT(); p.X = x; p.Y = y; ClientToScreen(h, ref p);
    SetCursorPos(p.X, p.Y);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
  public static void Tap(byte vk) {
    kbTap(vk, 0, 0, UIntPtr.Zero);
    kbTap(vk, 0, 2, UIntPtr.Zero);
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

if (Test-Path $WorkDir) { Remove-Item $WorkDir -Recurse -Force }
$notes = Join-Path $WorkDir "rNotes\notes"
New-Item -ItemType Directory -Path $notes -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $WorkDir "rNotes\lib\cfg") -Force | Out-Null
$utf8 = New-Object System.Text.UTF8Encoding($false)
$alpha = Join-Path $notes "Alpha.md"
$beta = Join-Path $notes "Beta.md"
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"

# A 3.4 MB note: its change message takes long enough to still be in flight when
# the click on Beta is handled.
$alphaLines = @("Alpha", "=====", "")
for ($i = 1; $i -le 40000; $i++) { $alphaLines += ("alpha line $i of the big note with quite a few words in it to make the text long") }
[IO.File]::WriteAllText($alpha, (($alphaLines -join "`r`n") + "`r`n"), $utf8)
[IO.File]::WriteAllText($beta, "Beta`r`n====`r`n`r`nbody beta`r`n", $utf8)
[IO.File]::WriteAllLines($cfgPath, @("width=940", "height=720", "maximized=0", "sidebar=190", "linenumbers=1", "font=Segoe UI", "size=9.5", ("last=" + $alpha)), $utf8)
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
Start-Sleep -Milliseconds 4500
$h = $p.MainWindowHandle
[SR]::Activate($h)

$deadline = (Get-Date).AddSeconds(12)
while ((Get-Date) -lt $deadline) { $s = StatusText $h; if ($s -match "760001 words") { break }; Start-Sleep -Milliseconds 100 }
$before = StatusText $h
Assert ($before -match "760001 words") ("the big note is open before the switch (" + $before + ")")

[SR]::Click($h, 400, 140)
[SR]::Tap(0x5A)                 # z (no letter z in the note), no pause after this
[SR]::ClickNow($h, 90, 120)     # the Beta row, handled while the page is still busy
Start-Sleep -Milliseconds 1800
$p.Refresh()
$status = StatusText $h
$betaNow = if (Test-Path $beta) { Get-Content -Raw -LiteralPath $beta } else { "" }
Assert ($p.MainWindowTitle -eq "rNotes - Beta") ("the click switched to Beta ('" + $p.MainWindowTitle + "')")
Assert ($status -notmatch "Unsaved changes") ("no stale change marks Beta dirty (" + $status + ")")
Assert ($status -match " 3 words") ("the word count is Beta's (" + $status + ")")
Assert ($betaNow -match "body beta" -and $betaNow -notmatch "alpha line") "Beta's text did not change in the editor"

[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 1200
$alphaNow = Get-Content -Raw -LiteralPath $alpha
$betaNow = if (Test-Path $beta) { Get-Content -Raw -LiteralPath $beta } else { "" }
$names = @(Get-ChildItem $notes -Filter "*.md" | Sort-Object Name | ForEach-Object { $_.BaseName })
Assert (($names -join "|") -eq "Alpha|Beta") ("no extra or renamed note appeared (" + ($names -join "|") + ")")
Assert ($betaNow -match "body beta" -and $betaNow -notmatch "alpha line") "Beta's file still holds Beta's text after a save"
Assert ($alphaNow -cmatch "z") "the keystroke typed before the switch was saved to Alpha"

$p.Refresh()
if (-not $p.HasExited) { $p.CloseMainWindow() | Out-Null; if (-not $p.WaitForExit(5000)) { $p.Kill() } }

Write-Output ("fails=" + $script:fails)
exit $script:fails
