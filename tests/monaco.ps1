param(
  [string]$Exe = "rNotes/bin/Release/net481/rNotes.exe",
  [string]$WorkDir = "%TEMP%/rnotes-monaco-test"
)

# The settings window offers Built-in or Monaco (WebView2). This harness starts
# on Monaco, types into it, saves with Ctrl+S and autosave, searches inside the
# note, switches surfaces both ways from the gear window, restarts, and finally
# proves the app still starts with the built-in editor when the WebView2 files
# are missing.

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public class MN {
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool SetFocus(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int dx, int dy, uint d, IntPtr e);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cw, int ch, uint flags);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr h, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Auto)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Auto)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr LoadCursor(IntPtr inst, IntPtr name);
  [DllImport("user32.dll")] public static extern bool GetCursorInfo(ref CURSORINFO info);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct CURSORINFO {
    public int cbSize; public int flags; public IntPtr hCursor; public POINT ptScreenPos;
  }
  public static void Activate(IntPtr h) {
    IntPtr fg = GetForegroundWindow();
    uint pid; uint ft = GetWindowThreadProcessId(fg, out pid);
    uint mt = GetCurrentThreadId();
    AttachThreadInput(mt, ft, true);
    SetForegroundWindow(h);
    SetFocus(h);
    AttachThreadInput(mt, ft, false);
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
    System.Threading.Thread.Sleep(450);
  }
  public static IntPtr FindWindow(int pid, string title) {
    IntPtr found = IntPtr.Zero;
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      uint wp; GetWindowThreadProcessId(h, out wp);
      if (wp == (uint)pid && IsWindowVisible(h)) {
        var t = new StringBuilder(256); GetWindowText(h, t, 256);
        if (t.ToString() == title) { found = h; return false; }
      }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  public static int VisibleChromeChildren(IntPtr root) {
    int count = 0;
    EnumChildWindows(root, delegate(IntPtr h, IntPtr l) {
      var c = new StringBuilder(128); GetClassName(h, c, 128);
      if (c.ToString() == "Chrome_RenderWidgetHostHWND" && IsWindowVisible(h)) count++;
      return true;
    }, IntPtr.Zero);
    return count;
  }
  public static string CursorAt(IntPtr h, int x, int y) {
    POINT p = new POINT(); p.X = x; p.Y = y;
    ClientToScreen(h, ref p);
    SetCursorPos(p.X, p.Y);
    System.Threading.Thread.Sleep(450);
    var info = new CURSORINFO();
    info.cbSize = Marshal.SizeOf(typeof(CURSORINFO));
    GetCursorInfo(ref info);
    if (info.hCursor == LoadCursor(IntPtr.Zero, (IntPtr)32513)) return "IBEAM";
    if (info.hCursor == LoadCursor(IntPtr.Zero, (IntPtr)32514)) return "WAIT";
    if (info.hCursor == LoadCursor(IntPtr.Zero, (IntPtr)32650)) return "APPSTARTING";
    if (info.hCursor == LoadCursor(IntPtr.Zero, (IntPtr)32512)) return "ARROW";
    return "other";
  }
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function StatusText($h) {
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $bar = $all | Where-Object { $_.Current.Name -match "words" } | Select-Object -First 1
  if ($bar) { return $bar.Current.Name } else { return "" }
}

function PositionText($status) {
  if ($status -match "(\d+:\d+)") { return $matches[1] } else { return "" }
}

function Cfg($path) {
  $values = @{}
  foreach ($line in Get-Content $path) {
    if ($line -match "^([^#][^=]*)=(.*)$") { $values[$matches[1].Trim()] = $matches[2].Trim() }
  }
  return $values
}

function Shot($h, $path, $screen) {
  $r = New-Object MN+RECT
  [MN]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
  if ($screen) {
    [MN]::SetWindowPos($h, [IntPtr](-1), 0, 0, 0, 0, 0x0013) | Out-Null
    [MN]::SetForegroundWindow($h) | Out-Null
    Start-Sleep -Milliseconds 700
  }
  $bmp = New-Object System.Drawing.Bitmap($w, $hh)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  if ($screen) {
    $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $hh)))
  } else {
    $hdc = $g.GetHdc()
    [MN]::PrintWindow($h, $hdc, 2) | Out-Null
    $g.ReleaseHdc($hdc)
  }
  $g.Dispose()
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

# The client area without the window frame, so screenshot pixels and the click
# coordinates in this harness are the same space.
function ShotClient($h, $path) {
  $r = New-Object MN+RECT
  [MN]::GetClientRect($h, [ref]$r) | Out-Null
  $p = New-Object MN+POINT
  [MN]::ClientToScreen($h, [ref]$p) | Out-Null
  $w = $r.Right - $r.Left; $ht = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap($w, $ht)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($p.X, $p.Y, 0, 0, (New-Object System.Drawing.Size($w, $ht)))
  $g.Dispose()
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

# Monaco's line-number gutter pushes the text right; with the gutter hidden the
# first glyph starts at the page edge. The leftmost inked column is therefore a
# clean on-screen proof of which state the editor is in.
function LeftmostInk($path) {
  $bmp = [System.Drawing.Bitmap]::FromFile($path)
  $found = -1
  for ($x = 196; $x -lt 360; $x++) {
    for ($y = 52; $y -lt 640; $y++) {
      $c = $bmp.GetPixel($x, $y)
      if ($c.R -gt 70 -and $c.G -gt 70 -and $c.B -gt 70) { $found = $x; break }
    }
    if ($found -ge 0) { break }
  }
  $bmp.Dispose()
  return $found
}

function Start-App($dir) {
  $p = Start-Process -FilePath (Join-Path $dir "rNotes.exe") -PassThru
  $d = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 900
  $p
}

function Stop-App($p) {
  $p.Refresh()
  if ($p.HasExited) { return }
  $p.CloseMainWindow() | Out-Null
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
  Start-Sleep -Milliseconds 400
}

function Wait-ForFileText($path, $needle, $seconds) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    if ((Get-Content -LiteralPath $path -Raw) -like ("*" + $needle + "*")) { return $true }
    Start-Sleep -Milliseconds 250
  }
  return $false
}

function Prepare-Folder($dir, $copyRuntime) {
  if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
  New-Item -ItemType Directory -Path $dir | Out-Null
  New-Item -ItemType Directory -Path (Join-Path $dir "shots") -Force | Out-Null
  if ($copyRuntime) {
    $exeDir = Split-Path $Exe -Parent
    Get-ChildItem -Path $exeDir | ForEach-Object {
      Copy-Item -Path $_.FullName -Destination $dir -Recurse -Force
    }
    foreach ($junk in @("notes", "exports", "editor", "webview2", "rNotes\notes", "rNotes\exports", "rNotes\lib\dlls", "rNotes\lib\editor", "rNotes\lib\webview2", "rNotes\lib\cfg", "rnotes.cfg", "monaco-preview.png")) {
      $p = Join-Path $dir $junk
      if (Test-Path $p) { Remove-Item $p -Recurse -Force }
    }
  } else {
    Copy-Item -Path $Exe -Destination (Join-Path $dir "rNotes.exe") -Force
  }
  New-Item -ItemType Directory -Path (Join-Path $dir "rNotes\lib\cfg") -Force | Out-Null
}

# ---------------------------------------------------------------- main run
Prepare-Folder $WorkDir $true
$notes = Join-Path $WorkDir "rNotes\notes"
New-Item -ItemType Directory -Path $notes | Out-Null
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"
$utf8 = New-Object System.Text.UTF8Encoding($false)
$alphaPath = Join-Path $notes "Alpha.md"
$betaPath = Join-Path $notes "Beta.md"
[System.IO.File]::WriteAllText($alphaPath, "Alpha`r`n`r`none alpha two alpha three alpha`r`n", $utf8)
[System.IO.File]::WriteAllText($betaPath, "Beta`r`n`r`nbody beta`r`n", $utf8)
[System.IO.File]::WriteAllText($cfgPath,
  "width=940`r`nheight=720`r`nmaximized=0`r`nsidebar=190`r`neditor=monaco`r`nfont=Segoe UI`r`nsize=11.5`r`nlast=`r`n", $utf8)

$p = Start-App $WorkDir
Start-Sleep -Milliseconds 3500
$h = $p.MainWindowHandle
[MN]::Activate($h)
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the first note opens ('" + $p.MainWindowTitle + "')")
Assert ([MN]::VisibleChromeChildren($h) -eq 1) "the WebView2 browser window is visible inside the editor"
Assert (Test-Path (Join-Path $WorkDir "rNotes\lib\dlls\Microsoft.Web.WebView2.Core.dll")) "the exe unpacks the WebView2 assemblies into rNotes\\lib\\dlls"
Assert (Test-Path (Join-Path $WorkDir "rNotes\lib\dlls\WebView2Loader.dll")) "the exe unpacks the native WebView2 loader"
$status = StatusText $h
Assert ($status -match "2 notes") ("the status bar reports both notes ('" + $status + "')")
Shot $h (Join-Path $WorkDir "shots/01-monaco-start.png") $true

# ---------------------------------------------------------------- typing and saving
[MN]::Activate($h)
[MN]::Click($h, 500, 300)
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait(" typed-in-monaco")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("^s")
Assert (Wait-ForFileText $alphaPath "typed-in-monaco" 6) "Ctrl+S in Monaco writes the note"
[System.Windows.Forms.SendKeys]::SendWait(" more-autosave")
Assert (Wait-ForFileText $alphaPath "more-autosave" 14) "typing in Monaco autosaves after the idle delay"

# ---------------------------------------------------------------- in-note search
[System.Windows.Forms.SendKeys]::SendWait("^+f")
Start-Sleep -Milliseconds 500
[System.Windows.Forms.SendKeys]::SendWait("alpha")
Start-Sleep -Milliseconds 600
$status = StatusText $h
Assert ($status -match "4 matches") ("the in-note search counts the matches ('" + $status + "')")
$before = PositionText $status
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
Start-Sleep -Milliseconds 500
$status = StatusText $h
Assert ($status -match "4 matches") "Enter keeps the match count in Monaco"
Assert ((PositionText $status) -ne $before) ("Enter moves to the next match (" + $before + " -> " + (PositionText $status) + ")")
[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 500
$status = StatusText $h
Assert (-not ($status -match "matches")) ("Escape clears the in-note search ('" + $status + "')")

# Ctrl+F from the WebView focuses the sidebar search.
[System.Windows.Forms.SendKeys]::SendWait("^f")
Start-Sleep -Milliseconds 500
[System.Windows.Forms.SendKeys]::SendWait("Beta")
Start-Sleep -Milliseconds 500
$status = StatusText $h
Assert ($status -match "1 note") ("Ctrl+F from Monaco filters the note list ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 500

# ---------------------------------------------------------------- line numbers
# Monaco is the only surface with a line-number gutter; the settings window can
# hide it. The gutter pushes the text right, so the leftmost inked column in the
# shots tells the two states apart.
[MN]::Activate($h)
[MN]::Click($h, 142, 20)
Start-Sleep -Milliseconds 800
$settings = [MN]::FindWindow($p.Id, "rNotes settings")
Assert ($settings -ne [IntPtr]::Zero) "the gear opens the settings window for line numbers"
if ($settings -ne [IntPtr]::Zero) {
  Shot $settings (Join-Path $WorkDir "shots/05-settings-line-numbers.png") $false
  [MN]::Activate($settings)
  [MN]::Click($settings, 360, 63)
  Start-Sleep -Milliseconds 1200
  $cfg = Cfg $cfgPath
  Assert ($cfg["linenumbers"] -eq "0") ("picking Off for Monaco line numbers records linenumbers=0 (" + $cfg["linenumbers"] + ")")
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 700
  [MN]::Activate($h)
  Start-Sleep -Milliseconds 500
  ShotClient $h (Join-Path $WorkDir "shots/06-line-numbers-off.png")
  $offLeft = LeftmostInk (Join-Path $WorkDir "shots/06-line-numbers-off.png")

  [MN]::Click($h, 142, 20)
  Start-Sleep -Milliseconds 700
  $settings = [MN]::FindWindow($p.Id, "rNotes settings")
  Assert ($settings -ne [IntPtr]::Zero) "the gear reopens the settings window"
  [MN]::Activate($settings)
  [MN]::Click($settings, 360, 41)
  Start-Sleep -Milliseconds 1200
  $cfg = Cfg $cfgPath
  Assert ($cfg["linenumbers"] -eq "1") ("picking On records linenumbers=1 (" + $cfg["linenumbers"] + ")")
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 700
  [MN]::Activate($h)
  Start-Sleep -Milliseconds 500
  ShotClient $h (Join-Path $WorkDir "shots/07-line-numbers-on.png")
  $onLeft = LeftmostInk (Join-Path $WorkDir "shots/07-line-numbers-on.png")
  Assert (($offLeft -gt 0) -and ($onLeft -gt 0)) ("both states show the editor text (" + $offLeft + "/" + $onLeft + ")")
  Assert ($onLeft -gt ($offLeft + 5)) ("showing line numbers keeps the text clear of the gutter (" + $offLeft + " -> " + $onLeft + ")")
}

# ---------------------------------------------------------------- settings switch
[MN]::Activate($h)
[MN]::Click($h, 142, 20)
Start-Sleep -Milliseconds 800
$settings = [MN]::FindWindow($p.Id, "rNotes settings")
Assert ($settings -ne [IntPtr]::Zero) "the gear opens the settings window"
if ($settings -ne [IntPtr]::Zero) {
  Shot $settings (Join-Path $WorkDir "shots/02-settings-monaco.png") $false
  [MN]::Activate($settings)
  [MN]::Click($settings, 100, 41)
  Start-Sleep -Milliseconds 1500
  $cfg = Cfg $cfgPath
  Assert ($cfg["editor"] -eq "builtin") ("picking Built-in editor writes editor=builtin (" + $cfg["editor"] + ")")
  Assert ([MN]::VisibleChromeChildren($h) -eq 0) "the WebView2 window is hidden after switching to the built-in editor"
  [MN]::Activate($settings)
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 700
  Assert ([MN]::FindWindow($p.Id, "rNotes settings") -eq [IntPtr]::Zero) "Escape hides the settings window after the editor switch"
  [MN]::Activate($h)
  $cursor = [MN]::CursorAt($h, 500, 300)
  Assert ($cursor -eq "IBEAM") ("the cursor over the built-in editor is an I-beam, not a wait spinner (" + $cursor + ")")
  Shot $h (Join-Path $WorkDir "shots/03-builtin.png") $true

  [MN]::Click($h, 142, 20)
  Start-Sleep -Milliseconds 800
  $settings = [MN]::FindWindow($p.Id, "rNotes settings")
  Assert ($settings -ne [IntPtr]::Zero) "the gear reopens the settings window"
  [MN]::Activate($settings)
  [MN]::Click($settings, 100, 63)
  Start-Sleep -Milliseconds 3000
  $cfg = Cfg $cfgPath
  Assert ($cfg["editor"] -eq "monaco") ("picking Monaco writes editor=monaco (" + $cfg["editor"] + ")")
  Assert ([MN]::VisibleChromeChildren($h) -eq 1) "the WebView2 window is back after picking Monaco"
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 600
}
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") "the note stays open while the editor surface changes"
[MN]::Activate($h)
Shot $h (Join-Path $WorkDir "shots/04-monaco-again.png") $true

# The text survives both switches and the restart.
$textAfterSwitches = Get-Content -LiteralPath $alphaPath -Raw
Assert ($textAfterSwitches.Contains("typed-in-monaco") -and $textAfterSwitches.Contains("more-autosave")) "the note text survives the editor switches"

# Hide the numbers once more and restart: the choice travels in the init message
# to the page, not just in the live update.
[MN]::Activate($h)
[MN]::Click($h, 142, 20)
Start-Sleep -Milliseconds 800
$settings = [MN]::FindWindow($p.Id, "rNotes settings")
Assert ($settings -ne [IntPtr]::Zero) "the gear opens the settings window before the restart"
if ($settings -ne [IntPtr]::Zero) {
  [MN]::Activate($settings)
  [MN]::Click($settings, 360, 63)
  Start-Sleep -Milliseconds 1000
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 500
}
$cfg = Cfg $cfgPath
Assert ($cfg["linenumbers"] -eq "0") ("hiding the numbers before the restart records linenumbers=0 (" + $cfg["linenumbers"] + ")")

Stop-App $p
$p = Start-App $WorkDir
Start-Sleep -Milliseconds 3500
$h = $p.MainWindowHandle
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") "the Monaco note reopens after a restart"
Assert ([MN]::VisibleChromeChildren($h) -eq 1) "Monaco starts again after a restart"
[MN]::Activate($h)
Start-Sleep -Milliseconds 600
ShotClient $h (Join-Path $WorkDir "shots/08-numbers-off-after-restart.png")
$restartLeft = LeftmostInk (Join-Path $WorkDir "shots/08-numbers-off-after-restart.png")
$cfg = Cfg $cfgPath
Assert ($cfg["linenumbers"] -eq "0") "the line-number choice survives the restart"
Assert ($restartLeft -le ($offLeft + 3)) ("the restart starts with the line numbers still hidden (" + $restartLeft + ")")

# Switching notes saves the outgoing Monaco text, and closing the window saves
# the note the WebView had focus on.
[MN]::Activate($h)
[MN]::Click($h, 500, 300)
[System.Windows.Forms.SendKeys]::SendWait(" switch-source")
Start-Sleep -Milliseconds 400
[MN]::Click($h, 60, 113)
Start-Sleep -Milliseconds 1200
$p.Refresh()
Assert ($p.MainWindowTitle -eq "rNotes - Beta") ("clicking Beta opens it ('" + $p.MainWindowTitle + "')")
Assert ((Get-Content -LiteralPath $alphaPath -Raw).Contains("switch-source")) "switching notes saves the outgoing Monaco note"
[MN]::Click($h, 500, 300)
[System.Windows.Forms.SendKeys]::SendWait(" close-save")
Start-Sleep -Milliseconds 500
$p.CloseMainWindow() | Out-Null
$exited = $p.WaitForExit(5000)
if (-not $exited) { $p.Kill() }
Start-Sleep -Milliseconds 400
Assert ((Get-Content -LiteralPath $betaPath -Raw).Contains("close-save")) "closing the window saves the Monaco note"

# ---------------------------------------------------------------- exe only
# The whole point of the embedded files: one exe in a folder, no DLLs, and
# Monaco still starts by unpacking what it needs.
$onlyDir = Join-Path $WorkDir "exe-only"
Prepare-Folder $onlyDir $false
New-Item -ItemType Directory -Path (Join-Path $onlyDir "rNotes\notes") | Out-Null
[System.IO.File]::WriteAllText((Join-Path $onlyDir "rNotes/notes/Alpha.md"),
  "Alpha`r`n`r`nbody alpha`r`n", $utf8)
[System.IO.File]::WriteAllText((Join-Path $onlyDir "rNotes\lib\cfg\rnotes.cfg"),
  "editor=monaco`r`nfont=Segoe UI`r`nsize=11.5`r`n", $utf8)
$p = Start-App $onlyDir
$h = $p.MainWindowHandle
Start-Sleep -Milliseconds 3500
$status = StatusText $h
Assert (-not $p.HasExited) "a folder holding only rNotes.exe starts"
Assert ([MN]::VisibleChromeChildren($h) -eq 1) "the exe alone unpacks the WebView2 files and starts Monaco"
Assert (Test-Path (Join-Path $onlyDir "rNotes\lib\dlls\WebView2Loader.dll")) "the unpacked native loader lands in rNotes\\lib\\dlls"
$cfg = Cfg (Join-Path $onlyDir "rNotes\lib\cfg\rnotes.cfg")
Assert ($cfg["editor"] -eq "monaco") "Monaco stays selected with nothing beside the exe"
Stop-App $p

# ---------------------------------------------------------------- blocked unpack
# The exe carries the WebView2 files, so a copy without a dlls folder is no longer
# broken: it unpacks them itself. A file where rNotes\lib\dlls should be makes the
# unpack impossible, which must fall back to the built-in editor instead of dying.
$missingDir = Join-Path $WorkDir "missing"
Prepare-Folder $missingDir $false
New-Item -ItemType Directory -Path (Join-Path $missingDir "rNotes\notes") | Out-Null
[System.IO.File]::WriteAllText((Join-Path $missingDir "rNotes/notes/Alpha.md"),
  "Alpha`r`n`r`nbody alpha`r`n", $utf8)
[System.IO.File]::WriteAllText((Join-Path $missingDir "rNotes\lib\cfg\rnotes.cfg"),
  "editor=monaco`r`nfont=Segoe UI`r`nsize=11.5`r`n", $utf8)
Set-Content -LiteralPath (Join-Path $missingDir "rNotes\lib\dlls") -Value "not a folder" -Encoding ASCII
$p = Start-App $missingDir
$h = $p.MainWindowHandle
Start-Sleep -Milliseconds 800
$status = StatusText $h
Assert (-not $p.HasExited) "the app still runs when the WebView2 files cannot be unpacked"
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") "the note opens in the fallback editor"
Assert ($status -match "unavailable") ("the status bar says Monaco is unavailable ('" + $status + "')")
Assert ((Get-Item (Join-Path $missingDir "rNotes\lib\dlls")).PSIsContainer -eq $false) "the blocked path is left alone"
$cfg = Cfg (Join-Path $missingDir "rNotes\lib\cfg\rnotes.cfg")
Assert ($cfg["editor"] -eq "builtin") ("the fallback is remembered as editor=builtin (" + $cfg["editor"] + ")")
Stop-App $p

Write-Output ("failures=" + $script:fails)
exit $script:fails
