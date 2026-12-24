param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-long"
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

# A note title longer than Windows likes must still produce a usable file name:
# the file name (including ".md" and any " 2" suffix) is capped at 250 characters,
# both when the startup scan renames a note and when autosave follows its first line.

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class LN {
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

function Start-App {
  $p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
  $d = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 3500
  $p
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "rNotes\notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
New-Item -ItemType Directory -Path $notes | Out-Null
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"
if (Test-Path $cfgPath) { Remove-Item $cfgPath -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$utf8 = New-Object System.Text.UTF8Encoding($false)
$titleA = "A" * 300
[System.IO.File]::WriteAllText((Join-Path $notes "Short.md"), ($titleA + "`r`n`r`nbody`r`n"), $utf8)

$p = Start-App
$h = $p.MainWindowHandle
[LN]::Activate($h)

# ---------------------------------------------------------------- startup rename
$files = [System.IO.Directory]::GetFiles($notes, "*.md")
Assert ($files.Count -eq 1) ("the startup scan leaves one note (" + $files.Count + ")")
$name = [System.IO.Path]::GetFileName($files[0])
$base = [System.IO.Path]::GetFileNameWithoutExtension($name)
Assert ($name.Length -le 250) ("the startup name is at most 250 characters (" + $name.Length + ")")
Assert ($name.Length -eq 250) ("the startup name uses the full allowance (" + $name.Length + ")")
Assert ($base.Length -eq 247) ("the title part is 247 characters before .md (" + $base.Length + ")")
$first = ([System.IO.File]::ReadAllText($files[0]) -split "`r?`n")[0]
Assert ($first.Length -eq 300 -and $first -match "^A+$") ("the note text is not truncated (" + $first.Length + ")")

# ---------------------------------------------------------------- autosave rename
[LN]::Activate($h)
[System.Windows.Forms.SendKeys]::SendWait("^n")
Start-Sleep -Milliseconds 800
$titleB = "B" * 300
[System.Windows.Forms.SendKeys]::SendWait("^a")
Start-Sleep -Milliseconds 200
[System.Windows.Forms.SendKeys]::SendWait($titleB)
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}{ENTER}body")
Start-Sleep -Milliseconds 500
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 1000

$files = [System.IO.Directory]::GetFiles($notes, "*.md")
$longB = $null
foreach ($file in $files) {
  $text = [System.IO.File]::ReadAllText($file)
  if ($text.StartsWith("B")) { $longB = $file; break }
}
Assert ($longB -ne $null) "the autosaved note exists"
if ($longB -ne $null) {
  $nameB = [System.IO.Path]::GetFileName($longB)
  $baseB = [System.IO.Path]::GetFileNameWithoutExtension($nameB)
  Assert ($nameB.Length -le 250) ("the autosaved name is at most 250 characters (" + $nameB.Length + ")")
  Assert ($nameB.Length -eq 250) ("the autosaved name uses the full allowance (" + $nameB.Length + ")")
  Assert ($baseB.Length -eq 247) ("the autosaved title part is 247 characters (" + $baseB.Length + ")")
  $textB = [System.IO.File]::ReadAllText($longB)
  Assert ($textB -match "^B{300}\r?\n") "the autosaved note keeps its 300-character first line"
}

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }
Start-Sleep -Milliseconds 300
try { [System.IO.Directory]::Delete($notes, $true) } catch { }
try { [System.IO.Directory]::Delete($WorkDir, $true) } catch { }

Write-Output ("fails=" + $script:fails)
exit $script:fails
