param(
  [string]$Exe = "",
  [string]$WorkDir = (Join-Path $env:TEMP "rnotes-focus-caret")
)
if (-not $Exe) { $Exe = Join-Path (Split-Path -Path $PSScriptRoot -Parent) "bin\Release\net481\rNotes.exe" }

# Switching notes puts the caret in the editor, and each note reopens at the
# caret it had when it was left - including after a restart.

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class FC {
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
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool SetFocus(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Auto)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Auto)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public static void Activate(IntPtr h) {
    IntPtr fg = GetForegroundWindow(); uint pid;
    uint ft = GetWindowThreadProcessId(fg, out pid); uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true); AltBring(h); SetFocus(h); AttachThreadInput(mt, ft, false);
    System.Threading.Thread.Sleep(300);
  }
  public static void Click(IntPtr h, int x, int y) {
    POINT p = new POINT(); p.X = x; p.Y = y; ClientToScreen(h, ref p);
    SetCursorPos(p.X, p.Y); System.Threading.Thread.Sleep(100);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(60);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero); System.Threading.Thread.Sleep(500);
  }
  public static int ChromeChildren(IntPtr root) {
    int count = 0;
    EnumChildWindows(root, delegate(IntPtr h, IntPtr l) {
      var c = new StringBuilder(128); GetClassName(h, c, 128);
      if (c.ToString() == "Chrome_RenderWidgetHostHWND" && IsWindowVisible(h)) count++;
      return true;
    }, IntPtr.Zero);
    return count;
  }
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function Shot($h, $path) {
  $r = New-Object FC+RECT
  [FC]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap($w, $hh)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  [FC]::PrintWindow($h, $hdc, 2) | Out-Null
  $g.ReleaseHdc($hdc)
  $g.Dispose()
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

function Start-App {
  $p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
  $deadline = (Get-Date).AddSeconds(25)
  while ((Get-Date) -lt $deadline) {
    $p.Refresh()
    if ($p.MainWindowHandle -ne 0) { break }
    Start-Sleep -Milliseconds 100
  }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  $h = $p.MainWindowHandle
  $deadline = (Get-Date).AddSeconds(15)
  while ((Get-Date) -lt $deadline) {
    if ([FC]::ChromeChildren($h) -gt 0) { break }
    Start-Sleep -Milliseconds 150
  }
  Start-Sleep -Milliseconds 1500
  [FC]::Activate($h)
  $p
}

function Stop-App($p) {
  $p.Refresh()
  if ($p.HasExited) { return }
  $p.CloseMainWindow() | Out-Null
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
  Start-Sleep -Milliseconds 400
}

function Cfg($path) {
  $values = @{}
  foreach ($line in Get-Content $path) {
    if ($line -match "^([^#][^=]*)=(.*)$") { $values[$matches[1].Trim()] = $matches[2].Trim() }
  }
  return $values
}

if (Test-Path $WorkDir) { Remove-Item $WorkDir -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $WorkDir "notes") -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $WorkDir "rNotes\lib\cfg") -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $WorkDir "shots") -Force | Out-Null

$notes = Join-Path $WorkDir "notes"
$alpha = Join-Path $notes "Alpha.md"
$beta = Join-Path $notes "Beta.md"
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"
$utf8 = New-Object System.Text.UTF8Encoding($false)
[IO.File]::WriteAllText($alpha, "Alpha`r`n=====`r`n`r`nbody alpha`r`n", $utf8)
[IO.File]::WriteAllText($beta, "Beta`r`n====`r`n`r`nbody beta`r`n", $utf8)
[IO.File]::WriteAllLines($cfgPath, @(
  "width=940", "height=720", "maximized=0", "sidebar=190", "linenumbers=0",
  "font=Segoe UI", "size=11.5", ("last=" + $alpha)
), $utf8)
& (Join-Path $PSScriptRoot "app.ps1") -Exe $Exe -WorkDir $WorkDir

$p = Start-App
$h = $p.MainWindowHandle
Shot $h (Join-Path $WorkDir "shots/01-start.png")
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the first note opens ('" + $p.MainWindowTitle + "')")

# Put the caret on the body line and mark the spot.
Start-Sleep -Milliseconds 500
[System.Windows.Forms.SendKeys]::SendWait("^{END}{UP}{END} A1")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 700
Assert ((Get-Content -Raw -LiteralPath $alpha).Contains("body alpha A1")) "the caret accepts typing in Alpha"

# Click Beta, then type at once: the click must leave the caret in the editor.
[FC]::Activate($h)
[FC]::Click($h, 90, 120)
Start-Sleep -Milliseconds 500
[System.Windows.Forms.SendKeys]::SendWait("^{END}{UP}{END} B1")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 700
Assert ((Get-Content -Raw -LiteralPath $beta).Contains("body beta B1")) "clicking a note focuses the editor"

# Back to Alpha. No click in the editor: the caret should be where A1 left it.
[FC]::Activate($h)
[FC]::Click($h, 90, 92)
Start-Sleep -Milliseconds 500
[System.Windows.Forms.SendKeys]::SendWait(" A2")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 700
$alphaText = Get-Content -Raw -LiteralPath $alpha
Assert ($alphaText.Contains("body alpha A1 A2")) ("re-entering Alpha restores the caret (" + $alphaText.Trim() + ")")
Shot $h (Join-Path $WorkDir "shots/02-caret.png")

$cfg = Cfg $cfgPath
$alphaCaret = 0
$betaCaret = 0
foreach ($line in Get-Content $cfgPath) {
  if ($line -match "^caret=(\d+)\|(.*)$") {
    if ($matches[2].Trim() -eq $alpha) { $alphaCaret = [int]$matches[1] }
    if ($matches[2].Trim() -eq $beta) { $betaCaret = [int]$matches[1] }
  }
}
Assert (($alphaCaret -gt 0) -and ($betaCaret -gt 0)) ("settings record both carets (" + $alphaCaret + "/" + $betaCaret + ")")

# A restart reopens Alpha at the same caret and with focus in the editor.
Stop-App $p
$p = Start-App
$h = $p.MainWindowHandle
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the last note reopens ('" + $p.MainWindowTitle + "')")
# A click on the open row is also a switch into the editor; the caret it
# restores comes from the settings written before the restart.
[FC]::Activate($h)
[FC]::Click($h, 90, 92)
Start-Sleep -Milliseconds 500
[System.Windows.Forms.SendKeys]::SendWait(" A3")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 700
$alphaText = Get-Content -Raw -LiteralPath $alpha
Assert ($alphaText.Contains("body alpha A1 A2 A3")) ("the caret survives a restart (" + $alphaText.Trim() + ")")
Shot $h (Join-Path $WorkDir "shots/03-restart.png")

Stop-App $p
Write-Output ("fails=" + $script:fails)
exit $script:fails
