param(
  [string]$Exe = "",
  [string]$WorkDir = (Join-Path $env:TEMP "rnotes-notes-io")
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

# Note storage must survive a hostile file system: a note that cannot be opened
# must not hand the editor to another file, the notes folder must come back when
# its contents are moved away under a running app, and a save must never leave a
# half-written note or a stray temporary behind.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

Add-Type -ReferencedAssemblies "System.dll", "System.Drawing.dll" @"
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text;
public class Io {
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
  [DllImport("user32.dll")] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
  public delegate bool EnumProc(IntPtr h, IntPtr p);

  /// <summary>Visible top-level windows owned by the process.</summary>
  public static int Windows(int pid) {
    int n = 0;
    EnumWindows(delegate(IntPtr h, IntPtr p) {
      uint wpid; GetWindowThreadProcessId(h, out wpid);
      if (wpid == (uint)pid && IsWindowVisible(h)) n++;
      return true;
    }, IntPtr.Zero);
    return n;
  }

  public static void Activate(IntPtr h) {
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true); AltBring(h); AttachThreadInput(mt, ft, false);
  }
  public static void Click(IntPtr h, int x, int y) {
    POINT p = new POINT(); p.X = x; p.Y = y;
    ClientToScreen(h, ref p);
    SetCursorPos(p.X, p.Y);
    System.Threading.Thread.Sleep(120);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(60);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(350);
  }
  /// <summary>Number of visible message-box windows owned by the process.</summary>
  public static int Dialogs(int pid) {
    int n = 0;
    EnumWindows(delegate(IntPtr h, IntPtr p) {
      uint wpid; GetWindowThreadProcessId(h, out wpid);
      if (wpid == (uint)pid && IsWindowVisible(h)) {
        var cls = new StringBuilder(256); GetClassName(h, cls, 256);
        if (cls.ToString() == "#32770") n++;
      }
      return true;
    }, IntPtr.Zero);
    return n;
  }
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function Start-App($dir) {
  $p = Start-Process -FilePath (Join-Path $dir "rNotes.exe") -PassThru
  $deadline = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $deadline) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 3500
  [Io]::Activate($p.MainWindowHandle)
  $p
}

# ---------------------------------------------------------------- arrange
if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notesDir = Join-Path $WorkDir "notes"
if (Test-Path $notesDir) { Remove-Item $notesDir -Recurse -Force }
New-Item -ItemType Directory -Path $notesDir | Out-Null
Set-Content -LiteralPath (Join-Path $notesDir "Note 01.md") -Value "Note 01`r`n`r`nORIGINAL-ONE`r`n`r`nbody one`r`n" -Encoding UTF8
Set-Content -LiteralPath (Join-Path $notesDir "Note 02.md") -Value "Note 02`r`n`r`nORIGINAL-TWO`r`n`r`nbody two`r`n" -Encoding UTF8
if (Test-Path (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg")) { Remove-Item (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg") -Force }
& (Join-Path $PSScriptRoot "app.ps1") -Exe $Exe -WorkDir $WorkDir
$note1 = Join-Path $notesDir "Note 01.md"
$note2 = Join-Path $notesDir "Note 02.md"

$p = Start-App $WorkDir
$h = $p.MainWindowHandle
Assert ($p.MainWindowTitle -eq "rNotes - Note 01") ("the first note opens ('" + $p.MainWindowTitle + "')")

# ---------------------------------------------------------------- locked note
# The read fails. The editor must keep Note 01, so typing and saving can never
# write Note 01's text into Note 02.
$lock = [System.IO.File]::Open($note2, 'Open', 'ReadWrite', 'None')
try {
  [Io]::Click($h, 90, 80 + 1 * 22 + 11)
  Start-Sleep -Milliseconds 600
  $p.Refresh()
  Assert ($p.MainWindowTitle -eq "rNotes - Note 01") ("a note that cannot be read does not take over the editor ('" + $p.MainWindowTitle + "')")
  Assert ([Io]::Dialogs($p.Id) -eq 0) "an unreadable note raises no error dialog"

  [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
  Start-Sleep -Milliseconds 250
  [System.Windows.Forms.SendKeys]::SendWait("TYPED-INTO-ONE ")
  Start-Sleep -Milliseconds 400
} finally {
  $lock.Dispose()
}
[Io]::Activate($h)
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 900

$two = Get-Content -Raw -LiteralPath $note2
Assert ($two -match "ORIGINAL-TWO") "the locked note keeps its own text (no cross-write)"
Assert ($two -notmatch "TYPED-INTO-ONE") "typing after the failed open never lands in the other note"

# The note that was open saved itself under the name its first line now asks for.
$saved = @(Get-ChildItem $notesDir -Filter "*.md" | Where-Object { $_.Name -ne "Note 02.md" })
Assert ($saved.Count -eq 1) ("the open note is still the only other file (" + $saved.Count + ")")
Assert ($saved.Count -eq 1 -and ((Get-Content -Raw -LiteralPath $saved[0].FullName) -match "TYPED-INTO-ONE")) "the text stays with the note that was open"

# ---------------------------------------------------------------- atomic save
$leftovers = @(Get-ChildItem $notesDir -Filter "*.tmp")
Assert ($leftovers.Count -eq 0) ("no temporary files are left beside the notes (" + $leftovers.Count + ")")

# ---------------------------------------------------------------- folder gone
Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 400
$p = Start-App $WorkDir
$h = $p.MainWindowHandle
Remove-Item $notesDir -Recurse -Force
[Io]::Activate($h)

[System.Windows.Forms.SendKeys]::SendWait("^+f")
Start-Sleep -Milliseconds 200
[System.Windows.Forms.SendKeys]::SendWait("zz")
Start-Sleep -Milliseconds 800
$p.Refresh()
Assert (-not $p.HasExited) "the app survives its notes folder being deleted"
Assert ([Io]::Dialogs($p.Id) -eq 0) "searching after the folder vanished raises no error dialog"

[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 250
[Io]::Click($h, 22, 20)
Start-Sleep -Milliseconds 1200
Assert (Test-Path $notesDir) "pressing + recreates the notes folder"
Assert (@(Get-ChildItem $notesDir -Filter "*.md").Count -eq 1) ("the new note is written (" + @(Get-ChildItem $notesDir -Filter "*.md").Count + " file)")
Assert ($p.MainWindowTitle -like "rNotes - New Note - *") ("the new note opens ('" + $p.MainWindowTitle + "')")

# ---------------------------------------------------------------- search-create, no folder
# Deleting the only note empties the list, so Enter in the search box takes the
# create path. With the notes folder replaced by a plain file that create throws;
# it has to be reported in the status bar, never raised as an error dialog.
[Io]::Activate($h)
[Io]::Click($h, 90, 91)
Start-Sleep -Milliseconds 500
[Io]::Click($h, 82, 20)
Start-Sleep -Milliseconds 700
[System.Windows.Forms.SendKeys]::SendWait("%y")
Start-Sleep -Milliseconds 900
Assert (@(Get-ChildItem $notesDir -Filter "*.md").Count -eq 0) "the list can be emptied before the folder is broken"

$held = $notesDir + "-held"
if (Test-Path $held) { Remove-Item $held -Recurse -Force }
Rename-Item -LiteralPath $notesDir -NewName "notes-held"
Set-Content -LiteralPath $notesDir -Value "not a folder" -Encoding ASCII

[Io]::Activate($h)
[System.Windows.Forms.SendKeys]::SendWait("^+f")
Start-Sleep -Milliseconds 250
[System.Windows.Forms.SendKeys]::SendWait("zzz")
Start-Sleep -Milliseconds 700
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep -Milliseconds 1200

$p.Refresh()
Assert (-not $p.HasExited) "a create from the search box that cannot write does not kill the app"
Assert ([Io]::Windows($p.Id) -eq 1) ("no error dialog covers the window (" + [Io]::Windows($p.Id) + " visible windows)")

$p.Refresh()
if (-not $p.HasExited) { $p.CloseMainWindow() | Out-Null; if (-not $p.WaitForExit(5000)) { $p.Kill() } }
Remove-Item -LiteralPath $notesDir -Force
Rename-Item -LiteralPath $held -NewName "notes"
Remove-Item $notesDir -Recurse -Force -ErrorAction SilentlyContinue

Write-Output ("fails=" + $script:fails)
exit $script:fails
