param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-menus",
  [int]$Cycles = 12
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

# The settings window is built on the first gear press and hidden on close. It must
# not be rebuilt per opening (WinForms leaves a GDI handle behind for every ListBox
# it creates), so this harness opens and closes it in a loop and measures the
# process's GDI and USER counts.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -ReferencedAssemblies "System.dll", "System.Drawing.dll" @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class MN {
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
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr process, uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  public delegate bool EnumProc(IntPtr h, IntPtr p);

  public static void Activate(IntPtr h) {
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true); AltBring(h); AttachThreadInput(mt, ft, false);
    System.Threading.Thread.Sleep(250);
  }
  public static void Click(int x, int y) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(120);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(70);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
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
  public static string Windows(int pid) {
    var found = new StringBuilder();
    EnumWindows(delegate(IntPtr h, IntPtr p) {
      uint wpid; GetWindowThreadProcessId(h, out wpid);
      if (wpid == (uint)pid && IsWindowVisible(h)) {
        var title = new StringBuilder(256); GetWindowText(h, title, 256);
        if (found.Length > 0) found.Append(" | ");
        found.Append(title.ToString());
      }
      return true;
    }, IntPtr.Zero);
    return found.ToString();
  }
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

. (Join-Path $PSScriptRoot "waits.ps1")

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function GearPoint($h) {
  $pt = New-Object MN+POINT
  $pt.X = 142; $pt.Y = 20
  [MN]::ClientToScreen($h, [ref]$pt) | Out-Null
  return $pt
}

function Open-Settings($p) {
  [MN]::Activate($p.MainWindowHandle)
  $pt = GearPoint $p.MainWindowHandle
  [MN]::Click($pt.X, $pt.Y)
  # Wait for the window itself, not for a fixed 600 ms.
  return Wait-Window { [MN]::Find($p.Id, "rNotes settings") } 4000
}

function Close-Settings($settings) {
  [MN]::Activate($settings)
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  # Escape hides the window; wait for it to be gone rather than 450 ms of hope.
  Wait-NoWindow $settings 4000
}

function Gui($proc, $flag) {
  return [MN]::GetGuiResources($proc.Handle, $flag)
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "rNotes\notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
New-Item -ItemType Directory -Path $notes | Out-Null
Set-Content -LiteralPath (Join-Path $notes "Alpha.md") -Value "Alpha`r`n=====`r`n`r`nbody alpha`r`n" -Encoding UTF8
if (Test-Path (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg")) { Remove-Item (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg") -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
Start-Sleep -Milliseconds 3500
$h = $p.MainWindowHandle
[MN]::Activate($h)

# One warm-up opening builds the settings window and its lists.
$settings = Open-Settings $p
if ($settings -eq [IntPtr]::Zero) { Write-Output "FAIL  the gear button did not open the settings window"; $p.Kill(); exit 1 }
Close-Settings $settings
Assert ([MN]::Find($p.Id, "rNotes settings") -eq [IntPtr]::Zero) "the settings window hides on Escape"

$gdiBefore = Gui $p 0
$userBefore = Gui $p 1

for ($i = 0; $i -lt $Cycles; $i++) {
  $settings = Open-Settings $p
  if ($settings -eq [IntPtr]::Zero) { Write-Output ("FAIL  settings did not open on cycle " + $i); break }
  Close-Settings $settings
}

$gdiAfter = Gui $p 0
$userAfter = Gui $p 1
Write-Output ("settings x" + $Cycles + ": gdi " + $gdiBefore + "->" + $gdiAfter + ", user " + $userBefore + "->" + $userAfter)

Assert (($gdiAfter - $gdiBefore) -le 6) ("reopening the settings window does not grow GDI handles (" + $gdiBefore + " -> " + $gdiAfter + ")")
Assert (($userAfter - $userBefore) -le 4) ("reopening the settings window does not grow USER objects (" + $userBefore + " -> " + $userAfter + ")")

# The settings window still works after all that churn, and no error dialog is left behind.
$p.Refresh()
Assert (-not $p.HasExited) "the app is still running"
Assert ([MN]::Dialogs($p.Id) -eq 0) ("no error dialog is open (" + [MN]::Windows($p.Id) + ")")

$settings = Open-Settings $p
Assert ($settings -ne [IntPtr]::Zero) "the settings window still opens after the cycles"
Assert ([MN]::Dialogs($p.Id) -eq 0) "no error dialog appears while opening settings again"
Close-Settings $settings

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }

Write-Output ("fails=" + $script:fails)
exit $script:fails
