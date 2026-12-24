param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-hover",
  [int]$Notes = 15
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

# Hovering the note list used to repaint every row (and erase the whole control)
# on each row boundary, which showed up as a flicker. The list now repaints only
# the two rows that changed colour, so this harness checks the result of a full
# sweep: the selection bar survives, exactly one row carries the hover colour, no
# row keeps a stale band, and the strip under the last row stays background.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

Add-Type -ReferencedAssemblies "System.dll", "System.Drawing.dll" @"
using System;
using System.Drawing;
using System.Runtime.InteropServices;

public class HoverProbe {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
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
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }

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
    System.Threading.Thread.Sleep(150);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(60);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(300);
  }

  /// <summary>Parks the mouse on each row in turn, sampling the orange row 0 strip.
  /// Returns "frames|blankFrames" - blank frames mean the selection bar was erased
  /// and had to be redrawn.</summary>
  public static string Sweep(IntPtr hwnd, int cx, int cy, int rowH, int rows, int msPerRow) {
    POINT p = new POINT(); p.X = cx; p.Y = cy;
    ClientToScreen(hwnd, ref p);
    int sx = p.X, sy = p.Y;
    int frames = 0, blank = 0;
    using (Bitmap bmp = new Bitmap(60, rowH))
    using (Graphics g = Graphics.FromImage(bmp)) {
      var clock = System.Diagnostics.Stopwatch.StartNew();
      for (int row = 0; row < rows; row++) {
        SetCursorPos(sx + 30, sy + row * rowH + rowH / 2);
        int until = (row + 1) * msPerRow;
        while (clock.ElapsedMilliseconds < until) {
          g.CopyFromScreen(sx, sy, 0, 0, new Size(60, rowH), CopyPixelOperation.SourceCopy);
          int orange = 0;
          for (int y = 0; y < bmp.Height; y++)
            for (int x = 0; x < bmp.Width; x++) {
              Color c = bmp.GetPixel(x, y);
              if (c.R > 180 && c.G > 50 && c.G < 130 && c.B < 80) orange++;
            }
          frames++;
          if (orange < 100) blank++;
        }
      }
    }
    return frames + "|" + blank;
  }

  public static string At(IntPtr hwnd, int x, int y) {
    POINT p = new POINT(); p.X = x; p.Y = y;
    ClientToScreen(hwnd, ref p);
    using (Bitmap bmp = new Bitmap(1, 1)) {
      using (Graphics g = Graphics.FromImage(bmp)) {
        g.CopyFromScreen(p.X, p.Y, 0, 0, new Size(1, 1), CopyPixelOperation.SourceCopy);
      }
      Color c = bmp.GetPixel(0, 0);
      return c.R + "," + c.G + "," + c.B;
    }
  }
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

# ---------------------------------------------------------------- arrange
if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notesDir = Join-Path $WorkDir "rNotes\notes"
if (Test-Path $notesDir) { Remove-Item $notesDir -Recurse -Force }
New-Item -ItemType Directory -Path $notesDir | Out-Null
foreach ($line in 1..$Notes) {
  $n = "Note " + ("{0:D2}" -f $line)
  Set-Content -LiteralPath (Join-Path $notesDir ($n + ".md")) -Value ($n + "`r`n" + ("=" * $n.Length) + "`r`n`r`nsample body`r`n") -Encoding UTF8
}
if (Test-Path (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg")) { Remove-Item (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg") -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$deadline = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $deadline) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
Start-Sleep -Milliseconds 3500
$h = $p.MainWindowHandle
[HoverProbe]::Activate($h)
Start-Sleep -Milliseconds 300

# The first click focuses the list, so the selection paints in orange.
[HoverProbe]::Click($h, 90, 91)
[HoverProbe]::Activate($h)

# ---------------------------------------------------------------- sweep
# The list sits under the 40 px toolbar and 40 px search host; rows are 22 px.
$result = [HoverProbe]::Sweep($h, 0, 80, 22, $Notes, 70)
$frames, $blank = $result.Split("|")
Write-Output ("frames=" + $frames + " blank=" + $blank)

Start-Sleep -Milliseconds 250
$accent = [HoverProbe]::At($h, 170, 80 + 0 * 22 + 11)
$first  = [HoverProbe]::At($h, 170, 80 + 1 * 22 + 11)
$middle = [HoverProbe]::At($h, 170, 80 + 7 * 22 + 11)
$delta  = [HoverProbe]::At($h, 170, 80 + 13 * 22 + 11)
$hot    = [HoverProbe]::At($h, 170, 80 + ($Notes - 1) * 22 + 11)
$tail   = [HoverProbe]::At($h, 90, 80 + ($Notes + 4) * 22)

Assert ([int]$frames -gt 40) ("captured the list while hovering (" + $frames + " frames)")
Assert ([int]$blank -eq 0) ("selection bar stayed painted in every hover frame (" + $blank + " blank)")
Assert ($accent -eq "224,87,26") ("the selected row keeps its orange bar (" + $accent + ")")
Assert ($hot -eq "44,43,43") ("the row under the cursor carries the hover tint (" + $hot + ")")
Assert (($first -eq "32,31,31") -and ($middle -eq "32,31,31") -and ($delta -eq "32,31,31")) ("rows the cursor left went back to the window colour (" + $first + " / " + $middle + " / " + $delta + ")")
Assert ($tail -eq "32,31,31") ("the strip under the last note stays background (" + $tail + ")")

$p.Refresh()
if (-not $p.HasExited) { $p.CloseMainWindow() | Out-Null; if (-not $p.WaitForExit(5000)) { $p.Kill() } }
Remove-Item $notesDir -Recurse -Force

Write-Output ("fails=" + $script:fails)
exit $script:fails
