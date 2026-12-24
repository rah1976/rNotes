param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-restore"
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

# The note that was open when the app closed must come back on the next launch.
# A settings file copied from another folder, a note that has been deleted, and a
# path outside the notes folder must all fall back to the first note instead of
# opening a file that is not part of this portable folder.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class RS {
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
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr param);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
  public delegate bool EnumProc(IntPtr h, IntPtr p);

  public static void Activate(IntPtr h) {
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true); AltBring(h); AttachThreadInput(mt, ft, false);
    System.Threading.Thread.Sleep(300);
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
  /// <summary>Visible top-level windows of the process, as class:title.</summary>
  public static string Windows(int pid) {
    var found = new System.Text.StringBuilder();
    EnumWindows(delegate(IntPtr h, IntPtr p) {
      uint wpid; GetWindowThreadProcessId(h, out wpid);
      if (wpid == (uint)pid && IsWindowVisible(h)) {
        var title = new System.Text.StringBuilder(256); GetWindowText(h, title, 256);
        if (found.Length > 0) found.Append(" | ");
        found.Append(title.ToString());
      }
      return true;
    }, IntPtr.Zero);
    return found.ToString();
  }
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function Start-App {
  $p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
  $d = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 3500
  [RS]::Activate($p.MainWindowHandle)
  $p
}

function Stop-App($p) {
  $p.Refresh()
  if ($p.HasExited) { return }
  $p.CloseMainWindow() | Out-Null
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
  Start-Sleep -Milliseconds 400
}

function Cfg($pairs) {
  $lines = @("# rNotes settings - test fixture")
  foreach ($k in $pairs.Keys) { $lines += ($k + "=" + $pairs[$k]) }
  Set-Content -LiteralPath (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg") -Value $lines -Encoding UTF8
}

# ---------------------------------------------------------------- arrange
if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "rNotes\notes"
$elsewhere = Join-Path $WorkDir "elsewhere"
foreach ($dir in @($notes, $elsewhere)) {
  if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
  New-Item -ItemType Directory -Path $dir | Out-Null
}
Set-Content -LiteralPath (Join-Path $notes "Alpha.md") -Value "Alpha`r`n=====`r`n`r`nbody alpha`r`n" -Encoding UTF8
Set-Content -LiteralPath (Join-Path $notes "Beta.md") -Value "Beta`r`n====`r`n`r`nbody beta`r`n" -Encoding UTF8
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"
if (Test-Path $cfgPath) { Remove-Item $cfgPath -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

# ---------------------------------------------------------------- first launch
$p = Start-App
$h = $p.MainWindowHandle
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("a settings-free first launch opens the first note ('" + $p.MainWindowTitle + "')")

# Open Beta by clicking its row, then close: Beta is now the last note.
[RS]::Click($h, 90, 80 + 1 * 22 + 11)
Start-Sleep -Milliseconds 600
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - Beta") ("clicking the second row opens Beta ('" + $p.MainWindowTitle + "')")
Stop-App $p

$lastLine = (Get-Content $cfgPath | Where-Object { $_ -match "^last=" } | Select-Object -First 1)
Assert ($lastLine -match "Beta\.md$") ("the settings file records the last note (" + $lastLine + ")")

# ---------------------------------------------------------------- restore
$p = Start-App
Assert ($p.MainWindowTitle -eq "rNotes - Beta") ("the last note is reopened on the next launch ('" + $p.MainWindowTitle + "')")
Stop-App $p

# ---------------------------------------------------------------- note gone
Remove-Item (Join-Path $notes "Beta.md") -Force
$p = Start-App
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("a last note that was deleted falls back to the first note ('" + $p.MainWindowTitle + "')")
Stop-App $p

# ---------------------------------------------------------------- outside the folder
$outside = Join-Path $elsewhere "Outside.md"
Set-Content -LiteralPath $outside -Value "OUTSIDE-TEXT`r`n" -Encoding UTF8
Cfg @{ last = $outside; width = "900"; height = "650" }
$p = Start-App
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("a last= path outside the notes folder is ignored ('" + $p.MainWindowTitle + "')")
Start-Sleep -Milliseconds 500
Assert ((Get-Content -Raw -LiteralPath $outside) -match "OUTSIDE-TEXT") "the outside file is never opened or written"
Assert ($p.HasExited -eq $false) "the app is still running"
Stop-App $p

# ---------------------------------------------------------------- relative path
Cfg @{ last = "Alpha.md"; width = "900"; height = "650" }
$p = Start-App
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("a relative last= path is resolved inside the notes folder ('" + $p.MainWindowTitle + "')")
Stop-App $p

# ---------------------------------------------------------------- cleanup
Remove-Item $notes -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item $elsewhere -Recurse -Force -ErrorAction SilentlyContinue

Write-Output ("fails=" + $script:fails)
exit $script:fails
