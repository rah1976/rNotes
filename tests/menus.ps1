param(
  [string]$Exe = "rNotes/bin/Release/net481/rNotes.exe",
  [string]$WorkDir = "%TEMP%/rnotes-menus",
  [int]$Cycles = 12
)

# The font and size drop-downs are created per opening. They must be released
# when they close: before the fix every opening left a Font (a GDI handle) and a
# drop-down window behind, so the process grew with each use. This harness opens
# and closes each menu in a loop and measures the process's GDI and USER counts.

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class MN {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr param);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetWindowText(IntPtr h, System.Text.StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetGuiResources(IntPtr process, uint flags);
  public delegate bool EnumProc(IntPtr h, IntPtr p);

  public static void Activate(IntPtr h) {
    IntPtr fg = GetForegroundWindow();
    uint ft = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true); SetForegroundWindow(h); AttachThreadInput(mt, ft, false);
    System.Threading.Thread.Sleep(250);
  }
  public static void Click(int x, int y) {
    SetCursorPos(x, y);
    System.Threading.Thread.Sleep(120);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(70);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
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

function Get-Pill($root, $width) {
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  return ($all | Where-Object { [int]$_.Current.BoundingRectangle.Width -eq $width } | Select-Object -First 1)
}

function Open-Menu($pill, $label) {
  $b = $pill.Current.BoundingRectangle
  $cx = [int]($b.Left + $b.Width / 2)
  $cy = [int]($b.Top + $b.Height / 2)
  [MN]::Click($cx, $cy)
  Start-Sleep -Milliseconds 550
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 400
}

function Gui($proc, $flag) {
  return [MN]::GetGuiResources($proc.Handle, $flag)
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "notes"
if (Test-Path $notes) { Remove-Item $notes -Recurse -Force }
if (Test-Path (Join-Path $WorkDir "rnotes.cfg")) { Remove-Item (Join-Path $WorkDir "rnotes.cfg") -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
$d = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
Start-Sleep -Milliseconds 1000
$h = $p.MainWindowHandle
[MN]::Activate($h)

$root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
$fontPill = Get-Pill $root 176
$sizePill = Get-Pill $root 66
if (-not $fontPill -or -not $sizePill) {
  Write-Output "FAIL  the font and size pills were not found on the font bar"
  $p.Kill()
  exit 1
}

# One warm-up opening of each: the first paint allocates the transient resources
# every later opening reuses.
Open-Menu $fontPill "font"
Open-Menu $sizePill "size"

$gdiBefore = Gui $p 0
$userBefore = Gui $p 1

for ($i = 0; $i -lt $Cycles; $i++) {
  Open-Menu $fontPill "font"
  Open-Menu $sizePill "size"
}

$gdiAfter = Gui $p 0
$userAfter = Gui $p 1
Write-Output ("font+size x" + $Cycles + ": gdi " + $gdiBefore + "->" + $gdiAfter + ", user " + $userBefore + "->" + $userAfter)

Assert (($gdiAfter - $gdiBefore) -le 6) ("closing the pickers releases their GDI objects (" + $gdiBefore + " -> " + $gdiAfter + ")")
Assert (($userAfter - $userBefore) -le 4) ("closing the pickers releases their windows (" + $userBefore + " -> " + $userAfter + ")")

# The menus still work after all that churn, and no error dialog is left behind.
$windows = [MN]::Windows($p.Id)
$p.Refresh()
Assert (-not $p.HasExited) "the app is still running"
Assert (-not ($windows -split " \| " | Where-Object { $_ -eq "rNotes" })) ("no error dialog is open (" + $windows + ")")

$root2 = [System.Windows.Automation.AutomationElement]::FromHandle($h)
$fontPill2 = Get-Pill $root2 176
$b = $fontPill2.Current.BoundingRectangle
[MN]::Click([int]($b.Left + $b.Width / 2), [int]($b.Top + $b.Height / 2))
Start-Sleep -Milliseconds 600
[System.Windows.Forms.SendKeys]::SendWait("{DOWN}{ENTER}")
Start-Sleep -Milliseconds 700
$cfgText = Get-Content -Raw (Join-Path $WorkDir "rnotes.cfg")
$fontLine = ($cfgText -split "`r?`n" | Where-Object { $_ -match "^font=" } | Select-Object -First 1)
Assert ($fontLine -and $fontLine -ne "font=Segoe UI") ("picking from the font menu still applies a font (" + $fontLine + ")")

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }

Write-Output ("fails=" + $script:fails)
exit $script:fails
