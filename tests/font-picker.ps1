param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-font"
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
# The gear button opens the settings window, where the font family and size are
# chosen with the keyboard: the list has focus on opening, type-ahead selects a
# family, Tab reaches the sizes. A pick must reach the settings file immediately,
# survive a restart, and an unknown family must fall back to a real one.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -ReferencedAssemblies "System.dll", "System.Drawing.dll" @"
using System;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Text;
public class FP {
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
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  public delegate bool EnumProc(IntPtr h, IntPtr p);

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
  public static void Shot(IntPtr h, string path) {
    RECT r; GetWindowRect(h, out r);
    int w = r.Right - r.Left, hh = r.Bottom - r.Top;
    using (Bitmap b = new Bitmap(w, hh))
    using (Graphics g = Graphics.FromImage(b)) {
      IntPtr dc = g.GetHdc(); PrintWindow(h, dc, 2); g.ReleaseHdc(dc);
      b.Save(path, System.Drawing.Imaging.ImageFormat.Png);
    }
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

function Open-Settings($p) {
  $main = $p.MainWindowHandle
  [FP]::Activate($main)
  [FP]::Click($main, 142, 20)
  Start-Sleep -Milliseconds 700
  return [FP]::Find($p.Id, "rNotes settings")
}

function Close-Settings($p, $settings) {
  if ($settings -eq [IntPtr]::Zero) { return }
  [FP]::Activate($settings)
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 600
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

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
New-Item -ItemType Directory -Path (Join-Path $WorkDir "shots") -Force | Out-Null
$notes = Join-Path $WorkDir "rNotes\notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
New-Item -ItemType Directory -Path $notes | Out-Null
Set-Content -LiteralPath (Join-Path $notes "Alpha.md") -Value "Alpha`r`n=====`r`n`r`nbody alpha`r`n" -Encoding UTF8
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"
if (Test-Path $cfgPath) { Remove-Item $cfgPath -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

# Same enumeration and sort as the app, so Home plus Down can walk to Arial.
$families = New-Object System.Collections.Generic.List[string]
foreach ($family in [System.Drawing.FontFamily]::Families) { $families.Add($family.Name) }
$families.Sort([System.StringComparer]::OrdinalIgnoreCase)
$arialIndex = $families.IndexOf("Arial")

# ---------------------------------------------------------------- settings opens
$p = Start-App
$h = $p.MainWindowHandle
[FP]::Activate($h)
$settings = Open-Settings $p
Assert ($settings -ne [IntPtr]::Zero) ("the gear button opens rNotes settings (" + [FP]::Windows($p.Id) + ")")
if ($settings -eq [IntPtr]::Zero) { Stop-App $p; exit 1 }
[FP]::Activate($settings)
Start-Sleep -Milliseconds 300

# The family list has focus when the window opens; Home returns to the first family
# and Down walks to Arial.
[System.Windows.Forms.SendKeys]::SendWait("{HOME}")
Start-Sleep -Milliseconds 400
for ($i = 0; $i -lt $arialIndex; $i++) {
  [System.Windows.Forms.SendKeys]::SendWait("{DOWN}")
  Start-Sleep -Milliseconds 100
}
Wait-Cfg $cfgPath "font" "Arial" 2000 | Out-Null
$cfg = Cfg $cfgPath
Assert ($cfg["font"] -eq "Arial") ("Down walks to Arial (" + $cfg["font"] + ")")

# Tab reaches the size list; Home then Down walks to 14.
[System.Windows.Forms.SendKeys]::SendWait("{TAB}")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("{HOME}")
Start-Sleep -Milliseconds 300
for ($i = 0; $i -lt 9; $i++) {
  [System.Windows.Forms.SendKeys]::SendWait("{DOWN}")
  Start-Sleep -Milliseconds 100
}
Wait-Cfg $cfgPath "size" "14" 2000 | Out-Null
$cfg = Cfg $cfgPath
Assert ($cfg["size"] -eq "14") ("Down walks to size 14 (" + $cfg["size"] + ")")
[FP]::Shot($settings, (Join-Path $WorkDir "shots/01-picked.png"))

Close-Settings $p $settings
Assert ([FP]::Find($p.Id, "rNotes settings") -eq [IntPtr]::Zero) "Escape hides the settings window"
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the note stays open while settings are used ('" + $p.MainWindowTitle + "')")
Stop-App $p

# ---------------------------------------------------------------- restart
$p = Start-App
$settings = Open-Settings $p
Assert ($settings -ne [IntPtr]::Zero) "the settings window opens after a restart"
[FP]::Activate($settings)
Start-Sleep -Milliseconds 300

# The family list opens on the saved family: one Down leaves it, one Up returns.
[System.Windows.Forms.SendKeys]::SendWait("{DOWN}")
Wait-Cfg $cfgPath "font" "Arial" 2000 -Not | Out-Null
$cfg = Cfg $cfgPath
$afterDown = $cfg["font"]
Assert ($afterDown -ne "Arial") ("the saved family was selected at open (Down chose '" + $afterDown + "')")
[System.Windows.Forms.SendKeys]::SendWait("{UP}")
Wait-Cfg $cfgPath "font" "Arial" 2000 | Out-Null
$cfg = Cfg $cfgPath
Assert ($cfg["font"] -eq "Arial") ("Up returns to the saved family (" + $cfg["font"] + ")")

# The size list likewise opens on 14; Down goes to 15 and Up comes back.
[System.Windows.Forms.SendKeys]::SendWait("{TAB}")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("{DOWN}")
Wait-Cfg $cfgPath "size" "15" 2000 | Out-Null
$cfg = Cfg $cfgPath
Assert ($cfg["size"] -eq "15") ("the saved size was selected at open (Down chose " + $cfg["size"] + ")")
[System.Windows.Forms.SendKeys]::SendWait("{UP}")
Wait-Cfg $cfgPath "size" "14" 2000 | Out-Null
$cfg = Cfg $cfgPath
Assert ($cfg["size"] -eq "14") ("Up returns to the saved size (" + $cfg["size"] + ")")
[FP]::Shot($settings, (Join-Path $WorkDir "shots/02-restart.png"))
Close-Settings $p $settings
Stop-App $p

# ---------------------------------------------------------------- unknown family
$cfgText = Get-Content -Raw -LiteralPath $cfgPath
$cfgText = $cfgText -replace "(?m)^font=.*$", "font=No Such Font Family"
Set-Content -LiteralPath $cfgPath -Value $cfgText -Encoding ASCII

$p = Start-App
$settings = Open-Settings $p
Assert ($settings -ne [IntPtr]::Zero) "the settings window opens with an unknown saved family"
[FP]::Activate($settings)
Start-Sleep -Milliseconds 300

# Down then Up applies the family the list actually opened on; the settings file
# must record that real family, never the name that was rejected.
[System.Windows.Forms.SendKeys]::SendWait("{DOWN}")
Start-Sleep -Milliseconds 700
[System.Windows.Forms.SendKeys]::SendWait("{UP}")
Wait-Cfg $cfgPath "font" "No Such Font Family" 2000 -Not | Out-Null
$cfg = Cfg $cfgPath
$shownFont = $cfg["font"]
Assert ($shownFont.Length -gt 0 -and $shownFont -ne "No Such Font Family") ("an unknown family falls back to a real one (" + $shownFont + ")")
[FP]::Shot($settings, (Join-Path $WorkDir "shots/03-fallback.png"))
Close-Settings $p $settings
Stop-App $p

Write-Output ("fails=" + $script:fails)
exit $script:fails
