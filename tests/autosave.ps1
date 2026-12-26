param(
  [string]$Exe = "",
  [string]$WorkDir = (Join-Path $env:TEMP "rnotes-autosave")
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

# The settings window offers the autosave delay (5, 10, 15, 30 or 60 seconds) next
# to line numbers. A fresh settings file records the 5-second default; a pick in
# the list reaches rnotes.cfg at once, the list reopens on the saved choice, and
# the delay really governs the timer: past the old 5-second mark an edit is still
# unwritten with 10 seconds chosen, and back at 5 seconds the edit saves inside
# the 5-second window instead of waiting 10.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -ReferencedAssemblies "System.dll", "System.Drawing.dll" @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class AS {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SetFocus(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
  public delegate bool EnumProc(IntPtr h, IntPtr p);

  // Takes the foreground: attach to both the current foreground thread and the target
  // thread, raise and focus the window, then detach. No key is injected, so the next
  // SendKeys arrives as typed (an Alt tap to unlock SetForegroundWindow leaves a stale
  // Alt state that turns the next key chord into Alt+<key>).
  public static bool AltBring(IntPtr h) {
    uint pid;
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, out pid);
    uint tt = GetWindowThreadProcessId(h, out pid);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true);
    AttachThreadInput(mt, tt, true);
    BringWindowToTop(h);
    SetForegroundWindow(h);
    SetFocus(h);
    AttachThreadInput(mt, tt, false);
    AttachThreadInput(mt, ft, false);
    System.Threading.Thread.Sleep(80);
    return true;
  }
  public static void Activate(IntPtr h) {
    uint pid;
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, out pid);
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
    System.Threading.Thread.Sleep(500);
  }
  public static IntPtr Find(int pid, string title) {
    IntPtr found = IntPtr.Zero;
    EnumWindows(delegate(IntPtr h, IntPtr p) {
      uint wpid; GetWindowThreadProcessId(h, out wpid);
      if (wpid == (uint)pid && IsWindowVisible(h)) {
        var s = new StringBuilder(256); GetWindowText(h, s, 256);
        if (s.ToString() == title) { found = h; return false; }
      }
      return true;
    }, IntPtr.Zero);
    return found;
  }
}
"@

. (Join-Path $PSScriptRoot "waits.ps1")

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function Cfg($path) {
  $values = @{}
  foreach ($line in Get-Content $path) {
    if ($line -match "^([^#][^=]*)=(.*)$") { $values[$matches[1].Trim()] = $matches[2].Trim() }
  }
  return $values
}

function Start-App {
  $p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
  $d = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 3500
  $p
}

function Stop-App($p) {
  $p.Refresh()
  if ($p.HasExited) { return }
  $p.CloseMainWindow() | Out-Null
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
  Start-Sleep -Milliseconds 400
}

function Open-Settings($p) {
  $main = $p.MainWindowHandle
  [AS]::Activate($main)
  [AS]::Click($main, 142, 20)
  return (Wait-Window { [AS]::Find($p.Id, "rNotes settings") } 4000)
}

function Close-Settings($p, $settings) {
  if ($settings -eq [IntPtr]::Zero) { return }
  [AS]::Activate($settings)
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 600
}

# Clicks into the editor and puts the caret at the end of the note, so the typed
# text never lands on the first line and renames the file under the test.
function Type-AtEnd($h, $text) {
  [AS]::Activate($h)
  [AS]::Click($h, 600, 320)
  Start-Sleep -Milliseconds 250
  [System.Windows.Forms.SendKeys]::SendWait("^{END}")
  Start-Sleep -Milliseconds 200
  [System.Windows.Forms.SendKeys]::SendWait($text)
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
New-Item -ItemType Directory -Path $notes | Out-Null
Set-Content -LiteralPath (Join-Path $notes "Alpha.md") -Value "Alpha`r`n=====`r`n`r`nbody alpha`r`n" -Encoding UTF8
$alphaPath = Join-Path $notes "Alpha.md"
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"
if (Test-Path $cfgPath) { Remove-Item $cfgPath -Force }
& (Join-Path $PSScriptRoot "app.ps1") -Exe $Exe -WorkDir $WorkDir

# ---------------------------------------------------------------- default is 5 seconds
$p = Start-App
Assert (Wait-Cfg $cfgPath "autosave" "5" 3000) ("a fresh settings file records the 5-second autosave default (" + (Get-CfgValue $cfgPath "autosave") + ")")

# ---------------------------------------------------------------- pick 10 seconds
$settings = Open-Settings $p
Assert ($settings -ne [IntPtr]::Zero) "the gear opens the settings window"
if ($settings -eq [IntPtr]::Zero) { Stop-App $p; exit 1 }
[AS]::Activate($settings)
Start-Sleep -Milliseconds 300
# The Autosave list sits beside Line numbers; its second row (10 seconds) is at y=63.
[AS]::Click($settings, 204, 63)
Assert (Wait-Cfg $cfgPath "autosave" "10" 2000) ("picking 10 seconds records autosave=10 (" + (Get-CfgValue $cfgPath "autosave") + ")")
Close-Settings $p $settings
Stop-App $p

# ---------------------------------------------------------------- the saved choice reopens
$p = Start-App
$settings = Open-Settings $p
Assert ($settings -ne [IntPtr]::Zero) "the settings window opens after a restart"
if ($settings -ne [IntPtr]::Zero) {
  [AS]::Activate($settings)
  Start-Sleep -Milliseconds 300
  # The font list has focus on open; Shift+Tab reaches the Autosave list, which must
  # be sitting on 10 seconds. Down goes to 15 and Up comes back to 10.
  [System.Windows.Forms.SendKeys]::SendWait("+{TAB}")
  Start-Sleep -Milliseconds 300
  [System.Windows.Forms.SendKeys]::SendWait("{DOWN}")
  Wait-Cfg $cfgPath "autosave" "15" 2000 | Out-Null
  $cfg = Cfg $cfgPath
  Assert ($cfg["autosave"] -eq "15") ("the saved delay was selected at open (Down chose " + $cfg["autosave"] + ")")
  [System.Windows.Forms.SendKeys]::SendWait("{UP}")
  Wait-Cfg $cfgPath "autosave" "10" 2000 | Out-Null
  $cfg = Cfg $cfgPath
  Assert ($cfg["autosave"] -eq "10") ("Up returns to the saved delay (" + $cfg["autosave"] + ")")
  Close-Settings $p $settings
}

# ---------------------------------------------------------------- the 10-second delay governs the timer
Type-AtEnd $p.MainWindowHandle " ten-second-delay"
Start-Sleep -Milliseconds 6000
$early = Get-Content -Raw -LiteralPath $alphaPath
Assert ($early -notmatch "ten-second-delay") "with 10 seconds chosen the edit is still unwritten past the old 5-second mark"
Wait-Until { (Get-Content -Raw -LiteralPath $alphaPath -ErrorAction SilentlyContinue) -match "ten-second-delay" } 9000 100 | Out-Null
$late = Get-Content -Raw -LiteralPath $alphaPath
Assert ($late -match "ten-second-delay") "the edit is autosaved once the 10-second delay passes"

# ---------------------------------------------------------------- back to 5 seconds
$settings = Open-Settings $p
Assert ($settings -ne [IntPtr]::Zero) "the settings window reopens after the 10-second save"
if ($settings -ne [IntPtr]::Zero) {
  [AS]::Activate($settings)
  Start-Sleep -Milliseconds 300
  # Clicking the list gives it the keyboard focus (it may be scrolled to the saved
  # 10 seconds); Home then selects its first row -- 5 seconds -- whatever is shown.
  [AS]::Click($settings, 204, 41)
  Start-Sleep -Milliseconds 200
  [System.Windows.Forms.SendKeys]::SendWait("{HOME}")
  $pickedFive = Wait-Cfg $cfgPath "autosave" "5" 2000
  if (-not $pickedFive) { Start-Sleep -Milliseconds 300 }
  Assert $pickedFive ("picking 5 seconds records autosave=5 (" + (Get-CfgValue $cfgPath "autosave") + ")")
  Close-Settings $p $settings
}
$watch = [System.Diagnostics.Stopwatch]::StartNew()
Type-AtEnd $p.MainWindowHandle " back-to-five"
Wait-Until { (Get-Content -Raw -LiteralPath $alphaPath -ErrorAction SilentlyContinue) -match "back-to-five" } 8000 100 | Out-Null
$watch.Stop()
$final = Get-Content -Raw -LiteralPath $alphaPath
$elapsed = [math]::Round($watch.Elapsed.TotalSeconds, 1)
Assert ($final -match "back-to-five") "with 5 seconds chosen the edit is autosaved"
Assert ($elapsed -ge 3.5 -and $elapsed -lt 9.5) ("the 5-second delay is what timed the write (" + $elapsed + " s)")
Stop-App $p

Write-Output ("fails=" + $script:fails)
exit $script:fails
