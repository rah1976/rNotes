param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-scrollbar",
  [int]$Notes = 40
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

# The note list draws a scrollbar once the notes outgrow the panel. It must be
# dark like the rest of the window, not the stock light system scrollbar.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

Add-Type -ReferencedAssemblies "System.dll", "System.Drawing.dll" @"
using System;
using System.Drawing;
using System.Runtime.InteropServices;
public class ScrollProbe {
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
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }

  public static void Activate(IntPtr h) {
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true); AltBring(h); AttachThreadInput(mt, ft, false);
  }

  // Mean brightness and brightest pixel of the scrollbar column, read from the
  // screen so what the user sees is what gets measured.
  public static string Column(IntPtr hwnd, int clientX, int top, int bottom, int width) {
    POINT p = new POINT(); p.X = clientX; p.Y = top;
    ClientToScreen(hwnd, ref p);
    int h = bottom - top;
    long total = 0; int brightest = 0;
    using (Bitmap bmp = new Bitmap(width, h))
    using (Graphics g = Graphics.FromImage(bmp)) {
      g.CopyFromScreen(p.X, p.Y, 0, 0, new Size(width, h), CopyPixelOperation.SourceCopy);
      for (int y = 0; y < h; y++)
        for (int x = 0; x < width; x++) {
          Color c = bmp.GetPixel(x, y);
          int lum = (c.R + c.G + c.B) / 3;
          total += lum;
          if (lum > brightest) brightest = lum;
        }
    }
    return (total / (width * h)) + "|" + brightest;
  }

  public static void Shot(IntPtr h, string path) {
    RECT r; GetWindowRect(h, out r);
    int w = r.Right - r.Left, hh = r.Bottom - r.Top;
    using (Bitmap bmp = new Bitmap(w, hh)) {
      using (Graphics g = Graphics.FromImage(bmp)) {
        IntPtr dc = g.GetHdc();
        PrintWindow(h, dc, 2);
        g.ReleaseHdc(dc);
      }
      bmp.Save(path, System.Drawing.Imaging.ImageFormat.Png);
    }
  }
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notesDir = Join-Path $WorkDir "rNotes\notes"
if (Test-Path $notesDir) { Remove-Item $notesDir -Recurse -Force }
New-Item -ItemType Directory -Path $notesDir | Out-Null
foreach ($line in 1..$Notes) {
  $n = "Note " + ("{0:D2}" -f $line)
  Set-Content -LiteralPath (Join-Path $notesDir ($n + ".md")) -Value ($n + "`r`n`r`nbody`r`n") -Encoding UTF8
}
if (Test-Path (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg")) { Remove-Item (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg") -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$deadline = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $deadline) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
Start-Sleep -Milliseconds 3500
$h = $p.MainWindowHandle
[ScrollProbe]::Activate($h)
Start-Sleep -Milliseconds 400

[ScrollProbe]::Shot($h, (Join-Path $WorkDir "list.png"))

# The list is 190 px wide (default sidebar); the scrollbar occupies its right edge.
$column = [ScrollProbe]::Column($h, 181, 130, 600, 8)
$mean, $brightest = $column.Split("|")
Write-Output ("scrollbar mean=" + $mean + " brightest=" + $brightest)

# A stock light scrollbar averages ~240; the themed one is dark with a light
# thumb, so the mean is what separates them.
Assert ([int]$mean -lt 110) ("the list scrollbar is dark-themed (mean " + $mean + ", brightest " + $brightest + ")")
Assert ([int]$brightest -lt 200) ("no part of the scrollbar is stock-light (brightest " + $brightest + ")")

$p.Refresh()
if (-not $p.HasExited) { $p.CloseMainWindow() | Out-Null; if (-not $p.WaitForExit(5000)) { $p.Kill() } }
Remove-Item $notesDir -Recurse -Force

Write-Output ("fails=" + $script:fails)
exit $script:fails
