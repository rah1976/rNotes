param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-trim"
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

# On startup every note is read and whitespace at the very start of the file is
# trimmed, so a note that was saved with blank lines or indentation before its
# first line still names itself. The body must stay untouched, and a file that
# cannot be rewritten must not stop the app or the other notes.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -ReferencedAssemblies "System.dll", "System.Drawing.dll" @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class TR {
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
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
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public delegate bool EnumProc(IntPtr h, IntPtr p);

  public static void Activate(IntPtr h) {
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true); AltBring(h); AttachThreadInput(mt, ft, false);
    System.Threading.Thread.Sleep(300);
  }
  public static string Windows(int pid) {
    var s = new StringBuilder();
    EnumWindows(delegate(IntPtr h, IntPtr p) {
      uint wpid; GetWindowThreadProcessId(h, out wpid);
      if (wpid == (uint)pid && IsWindowVisible(h)) {
        var t = new StringBuilder(256); GetWindowText(h, t, 256);
        if (s.Length > 0) s.Append(" | "); s.Append(t.ToString());
      }
      return true;
    }, IntPtr.Zero);
    return s.ToString();
  }
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "rNotes\notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
New-Item -ItemType Directory -Path $notes | Out-Null
if (Test-Path (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg")) { Remove-Item (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg") -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$utf8 = New-Object System.Text.UTF8Encoding($false)
$blank = Join-Path $notes "Blanks.md"
$blankNew = Join-Path $notes "Blanks ahead.md"
$indented = Join-Path $notes "Indented.md"
$clean = Join-Path $notes "Clean.md"
$onlyWhitespace = Join-Path $notes "Only whitespace.md"
$inMiddle = Join-Path $notes "Middle.md"
$middleNew = Join-Path $notes "Middle name.md"
$dupOne = Join-Path $notes "Dup One.md"
$dupTwo = Join-Path $notes "Dup Two.md"
$shared = Join-Path $notes "Shared.md"
$shared2 = Join-Path $notes "Shared 2.md"

[System.IO.File]::WriteAllText($blank, "`r`n`r`n  Blanks ahead`r`n`r`nbody before`r`nkeep this`r`n", $utf8)
[System.IO.File]::WriteAllText($indented, "   # Indented`r`nbody indented`r`n", $utf8)
[System.IO.File]::WriteAllText($clean, "Clean`r`n=====`r`n`r`nbody clean`r`n", $utf8)
[System.IO.File]::WriteAllText($onlyWhitespace, "   `r`n`t`r`n", $utf8)
[System.IO.File]::WriteAllText($inMiddle, "   Middle name`r`n`r`n  body keeps its indent`r`n", $utf8)
[System.IO.File]::WriteAllText($dupOne, "Shared`r`n`r`nfirst duplicate`r`n", $utf8)
[System.IO.File]::WriteAllText($dupTwo, "Shared`r`n`r`nsecond duplicate`r`n", $utf8)
$cleanStamp = (Get-Item $clean).LastWriteTimeUtc

$p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
Start-Sleep -Milliseconds 3500
[TR]::Activate($p.MainWindowHandle)

# ---------------------------------------------------------------- trimmed + renamed
Assert (-not (Test-Path $blank)) "the trimmed note left its old file name"
Assert (Test-Path $blankNew) "the trimmed note moved to the file named by its first line"
$blankText = [System.IO.File]::ReadAllText($blankNew)
Assert ($blankText.StartsWith("Blanks ahead")) ("leading blank lines are trimmed (" + ($blankText.Substring(0, [Math]::Min(12, $blankText.Length)) -replace "`r|`n", "\n") + ")")
Assert ($blankText -match "(?s)body before`r`nkeep this`r`n$") "the body after the first line is untouched"
Assert ($blankText.EndsWith("keep this`r`n")) "trailing whitespace is not part of the trim"

$indentedText = [System.IO.File]::ReadAllText($indented)
Assert ($indentedText.StartsWith("# Indented")) ("indentation before the first line is trimmed (" + $indentedText.Substring(0, [Math]::Min(10, $indentedText.Length)) + ")")
Assert ($indentedText -match "body indented`r`n$") "the rest of the indented note is untouched"
Assert (Test-Path $indented) "a heading mark does not rename the file ('# Indented' is Indented.md)"

Assert (-not (Test-Path $inMiddle)) "the note whose first line differs left its old file name"
Assert (Test-Path $middleNew) "the startup scan renames a note to its first line"
$middleText = [System.IO.File]::ReadAllText($middleNew)
Assert ($middleText.StartsWith("Middle name")) "the first line starts at column one"
Assert ($middleText -match "  body keeps its indent") "indentation later in the note is left alone"

$onlyText = [System.IO.File]::ReadAllText($onlyWhitespace)
Assert ($onlyText.Length -eq 0) ("a whitespace-only note becomes empty (" + $onlyText.Length + " chars)")
Assert (Test-Path $onlyWhitespace) "a note with no usable first line keeps its file name"

$cleanText = [System.IO.File]::ReadAllText($clean)
Assert ($cleanText -eq "Clean`r`n=====`r`n`r`nbody clean`r`n") "a note without leading whitespace is unchanged"
Assert ((Get-Item $clean).LastWriteTimeUtc -eq $cleanStamp) "an unchanged note is not rewritten"

# Two notes with the same first line: one takes the plain name, the other is
# numbered and its first line is updated to carry the same number.
Assert (-not (Test-Path $dupOne) -and -not (Test-Path $dupTwo)) "both duplicate files left their old names"
Assert (Test-Path $shared) "one duplicate takes the plain name"
Assert (Test-Path $shared2) "the other duplicate gets the next numbered name"
$shared2Text = [System.IO.File]::ReadAllText($shared2)
Assert ($shared2Text -match "^Shared 2`r`n") "the numbered duplicate's first line carries the number"

$leftovers = @(Get-ChildItem $notes -Filter "*.tmp") + @(Get-ChildItem $notes -Filter "*.bak")
Assert ($leftovers.Count -eq 0) ("no temporary or backup files are left behind (" + $leftovers.Count + ")")
Assert (-not $p.HasExited) "the app is still running"
Assert ([TR]::Windows($p.Id) -notmatch "error|rNotes settings") ("no error or settings window was left open (" + [TR]::Windows($p.Id) + ")")

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }

Write-Output ("fails=" + $script:fails)
exit $script:fails
