param(
  [string]$Exe = "",
  [string]$WorkDir = (Join-Path $env:TEMP "rnotes-monaco-test")
)
if (-not $Exe) { $Exe = Join-Path (Split-Path -Path $PSScriptRoot -Parent) "bin\Release\net481\rNotes.exe" }

# Monaco is the only editor. This harness starts the app, types into the
# WebView2 editor, saves with Ctrl+S and autosave, searches inside the note,
# hides and shows the line-number gutter from the settings window, restarts,
# and finally proves the app stops with a clear error when the WebView2 files
# or the editor files it ships with are missing.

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
    AltBring(h);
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

. (Join-Path $PSScriptRoot "waits.ps1")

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

# Every text a window shows (a message box reports its message as one control).
function WindowTexts($h) {
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  return (@($all | ForEach-Object { $_.Current.Name }) -join " | ")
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
    [MN]::AltBring($h) | Out-Null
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
    foreach ($junk in @("notes", "exports", "editor", "webview2", "rNotes", "libs\webview2", "libs\cfg", "rnotes.cfg", "monaco-preview.png")) {
      $p = Join-Path $dir $junk
      if (Test-Path $p) { Remove-Item $p -Recurse -Force }
    }
  } else {
    & (Join-Path $PSScriptRoot "app.ps1") -Exe $Exe -WorkDir $dir
  }
  New-Item -ItemType Directory -Path (Join-Path $dir "libs\cfg") -Force | Out-Null
}

# ---------------------------------------------------------------- main run
Prepare-Folder $WorkDir $true
$notes = Join-Path $WorkDir "notes"
New-Item -ItemType Directory -Path $notes | Out-Null
$cfgPath = Join-Path $WorkDir "libs\cfg\rnotes.cfg"
$utf8 = New-Object System.Text.UTF8Encoding($false)
$alphaPath = Join-Path $notes "Alpha.md"
$betaPath = Join-Path $notes "Beta.md"
[System.IO.File]::WriteAllText($alphaPath, "Alpha`r`n=====`r`n`r`none alpha two alpha three alpha`r`n", $utf8)
[System.IO.File]::WriteAllText($betaPath, "Beta`r`n====`r`n`r`nbody beta`r`n", $utf8)
[System.IO.File]::WriteAllText($cfgPath,
  "width=940`r`nheight=720`r`nmaximized=0`r`nsidebar=190`r`nfont=Segoe UI`r`nsize=11.5`r`nlast=" + $alphaPath + "`r`n", $utf8)

$p = Start-App $WorkDir
Start-Sleep -Milliseconds 1500
$h = $p.MainWindowHandle
[MN]::Activate($h)
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the first note opens ('" + $p.MainWindowTitle + "')")
Assert ([MN]::VisibleChromeChildren($h) -eq 1) "the WebView2 browser window is visible inside the editor"
Assert ([MN]::IsWindowVisible($h)) "the main window is shown"
Assert (Test-Path (Join-Path $WorkDir "libs\dlls\Microsoft.Web.WebView2.Core.dll")) "the WebView2 assemblies ship in libs\dlls"
Assert (Test-Path (Join-Path $WorkDir "libs\dlls\WebView2Loader.dll")) "the native WebView2 loader ships in libs\dlls"
Assert (Test-Path (Join-Path $WorkDir "libs\editor\index.html")) "the Monaco page ships in libs\editor"
Assert (Test-Path (Join-Path $WorkDir "libs\editor\vs\loader.js")) "the Monaco loader ships in libs\editor"
Assert (Test-Path (Join-Path $WorkDir "libs\editor\vs\editor\editor.main.js")) "the Monaco editor bundle ships in libs\editor"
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
[System.Windows.Forms.SendKeys]::SendWait("^f")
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

# Ctrl+Shift+F from the WebView focuses the sidebar search.
[System.Windows.Forms.SendKeys]::SendWait("^+f")
Start-Sleep -Milliseconds 500
[System.Windows.Forms.SendKeys]::SendWait("Beta")
Start-Sleep -Milliseconds 500
$status = StatusText $h
Assert ($status -match "1 note") ("Ctrl+Shift+F from Monaco filters the note list ('" + $status + "')")
[System.Windows.Forms.SendKeys]::SendWait("{ESC}")
Start-Sleep -Milliseconds 500

# ---------------------------------------------------------------- line numbers
# Monaco is the only editor; the settings window can hide its gutter. The
# gutter pushes the text right, so the leftmost inked column in the shots
# tells the two states apart.
[MN]::Activate($h)
[MN]::Click($h, 142, 20)
$settings = Wait-Window { [MN]::FindWindow($p.Id, "rNotes settings") } 4000
Assert ($settings -ne [IntPtr]::Zero) "the gear opens the settings window for line numbers"
if ($settings -ne [IntPtr]::Zero) {
  Shot $settings (Join-Path $WorkDir "shots/02-settings-line-numbers.png") $false
  [MN]::Activate($settings)
  [MN]::Click($settings, 60, 63)
  Wait-Cfg $cfgPath "linenumbers" "0" 3000 | Out-Null
  $cfg = Cfg $cfgPath
  Assert ($cfg["linenumbers"] -eq "0") ("picking Off for line numbers records linenumbers=0 (" + $cfg["linenumbers"] + ")")
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 700
  [MN]::Activate($h)
  Start-Sleep -Milliseconds 500
  ShotClient $h (Join-Path $WorkDir "shots/03-line-numbers-off.png")
  $offLeft = LeftmostInk (Join-Path $WorkDir "shots/03-line-numbers-off.png")

  [MN]::Click($h, 142, 20)
  Start-Sleep -Milliseconds 700
  $settings = [MN]::FindWindow($p.Id, "rNotes settings")
  Assert ($settings -ne [IntPtr]::Zero) "the gear reopens the settings window"
  [MN]::Activate($settings)
  [MN]::Click($settings, 60, 41)
  Wait-Cfg $cfgPath "linenumbers" "1" 3000 | Out-Null
  $cfg = Cfg $cfgPath
  Assert ($cfg["linenumbers"] -eq "1") ("picking On records linenumbers=1 (" + $cfg["linenumbers"] + ")")
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 700
  [MN]::Activate($h)
  Start-Sleep -Milliseconds 500
  ShotClient $h (Join-Path $WorkDir "shots/04-line-numbers-on.png")
  $onLeft = LeftmostInk (Join-Path $WorkDir "shots/04-line-numbers-on.png")
  Assert (($offLeft -gt 0) -and ($onLeft -gt 0)) ("both states show the editor text (" + $offLeft + "/" + $onLeft + ")")
  Assert ($onLeft -gt ($offLeft + 5)) ("showing line numbers keeps the text clear of the gutter (" + $offLeft + " -> " + $onLeft + ")")
}

# Hide the numbers once more and restart: the choice travels in the init message
# to the page, not just in the live update.
[MN]::Activate($h)
[MN]::Click($h, 142, 20)
$settings = Wait-Window { [MN]::FindWindow($p.Id, "rNotes settings") } 4000
Assert ($settings -ne [IntPtr]::Zero) "the gear opens the settings window before the restart"
if ($settings -ne [IntPtr]::Zero) {
  [MN]::Activate($settings)
  [MN]::Click($settings, 60, 63)
  Wait-Cfg $cfgPath "linenumbers" "0" 3000 | Out-Null
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 500
}
$cfg = Cfg $cfgPath
Assert ($cfg["linenumbers"] -eq "0") ("hiding the numbers before the restart records linenumbers=0 (" + $cfg["linenumbers"] + ")")

Stop-App $p
$p = Start-App $WorkDir
Start-Sleep -Milliseconds 1500
$h = $p.MainWindowHandle
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") "the Monaco note reopens after a restart"
Assert ([MN]::VisibleChromeChildren($h) -eq 1) "Monaco starts again after a restart"
[MN]::Activate($h)
Start-Sleep -Milliseconds 600
ShotClient $h (Join-Path $WorkDir "shots/05-numbers-off-after-restart.png")
$restartLeft = LeftmostInk (Join-Path $WorkDir "shots/05-numbers-off-after-restart.png")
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
Wait-Until { (Get-Content -LiteralPath $alphaPath -Raw).Contains("switch-source") } 2500 | Out-Null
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

# ---------------------------------------------------------------- missing WebView2 files
# The WebView2 files ship in libs\dlls, not inside the exe: a folder that
# holds only rNotes.exe has no editor, and the app must say so and stop before
# opening a note.
$onlyDir = Join-Path $WorkDir "no-dlls"
Prepare-Folder $onlyDir $false
Remove-Item (Join-Path $onlyDir "libs\dlls") -Recurse -Force
New-Item -ItemType Directory -Path (Join-Path $onlyDir "notes") | Out-Null
[System.IO.File]::WriteAllText((Join-Path $onlyDir "notes\Alpha.md"),
  "Alpha`r`n`r`nbody alpha`r`n", $utf8)
[System.IO.File]::WriteAllText((Join-Path $onlyDir "libs\cfg\rnotes.cfg"),
  "font=Segoe UI`r`nsize=11.5`r`n", $utf8)
$p = Start-Process -FilePath (Join-Path $onlyDir "rNotes.exe") -PassThru
$deadline = (Get-Date).AddSeconds(15)
while ((Get-Date) -lt $deadline) {
  $p.Refresh()
  if ($p.MainWindowHandle -ne 0 -or $p.HasExited) { break }
  Start-Sleep -Milliseconds 150
}
Assert ($p.HasExited -or ($p.MainWindowTitle -eq "rNotes")) ("a folder holding only rNotes.exe reports an error ('" + $p.MainWindowTitle + "')")
Assert (-not ($p.MainWindowTitle -like "rNotes - *")) "no note window is shown when the WebView2 files are missing"
if (-not $p.HasExited) {
  [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
}

# A partial set is just as fatal: with the native loader gone the app stops with
# the same report and leaves the files that are there alone.
$partialDir = Join-Path $WorkDir "partial-dlls"
Prepare-Folder $partialDir $false
Remove-Item (Join-Path $partialDir "libs\dlls\WebView2Loader.dll") -Force
New-Item -ItemType Directory -Path (Join-Path $partialDir "notes") | Out-Null
[System.IO.File]::WriteAllText((Join-Path $partialDir "notes\Alpha.md"),
  "Alpha`r`n`r`nbody alpha`r`n", $utf8)
$p = Start-Process -FilePath (Join-Path $partialDir "rNotes.exe") -PassThru
$deadline = (Get-Date).AddSeconds(15)
while ((Get-Date) -lt $deadline) {
  $p.Refresh()
  if ($p.MainWindowHandle -ne 0 -or $p.HasExited) { break }
  Start-Sleep -Milliseconds 150
}
Assert ($p.HasExited -or ($p.MainWindowTitle -eq "rNotes")) ("a missing WebView2 loader reports an error ('" + $p.MainWindowTitle + "')")
Assert (-not ($p.MainWindowTitle -like "rNotes - *")) "no note window is shown when the WebView2 loader is missing"
if (-not $p.HasExited) {
  [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
}
Assert (Test-Path (Join-Path $partialDir "libs\dlls\Microsoft.Web.WebView2.Core.dll")) "the WebView2 files that are there are left in place"

# ---------------------------------------------------------------- missing editor files
# The editor ships as plain files in libs\editor, not inside the exe. With
# the page gone the app reports the missing file and stops before opening a note.
$noEditorDir = Join-Path $WorkDir "no-editor"
Prepare-Folder $noEditorDir $false
Remove-Item (Join-Path $noEditorDir "libs\editor\index.html") -Force
New-Item -ItemType Directory -Path (Join-Path $noEditorDir "notes") | Out-Null
[System.IO.File]::WriteAllText((Join-Path $noEditorDir "notes\Alpha.md"),
  "Alpha`r`n`r`nbody alpha`r`n", $utf8)
$p = Start-Process -FilePath (Join-Path $noEditorDir "rNotes.exe") -PassThru
$deadline = (Get-Date).AddSeconds(15)
while ((Get-Date) -lt $deadline) {
  $p.Refresh()
  if ($p.MainWindowHandle -ne 0 -or $p.HasExited) { break }
  Start-Sleep -Milliseconds 150
}
Assert ($p.HasExited -or ($p.MainWindowTitle -eq "rNotes")) ("a missing editor page reports an error ('" + $p.MainWindowTitle + "')")
Assert (-not ($p.MainWindowTitle -like "rNotes - *")) "no note window is shown when the editor page is missing"
if (-not $p.HasExited) {
  [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
}

# ---------------------------------------------------------------- damaged WebView2 file
# A WebView2 file that is present but cannot be loaded (damaged, blocked, wrong
# architecture) is named in the startup error, like a missing one.
$badDir = Join-Path $WorkDir "bad-dll"
Prepare-Folder $badDir $false
[System.IO.File]::WriteAllText((Join-Path $badDir "libs\dlls\Microsoft.Web.WebView2.Core.dll"),
  "not an assembly`r`n", $utf8)
New-Item -ItemType Directory -Path (Join-Path $badDir "notes") | Out-Null
[System.IO.File]::WriteAllText((Join-Path $badDir "notes\Alpha.md"),
  "Alpha`r`n`r`nbody alpha`r`n", $utf8)
$p = Start-Process -FilePath (Join-Path $badDir "rNotes.exe") -PassThru
$deadline = (Get-Date).AddSeconds(15)
while ((Get-Date) -lt $deadline) {
  $p.Refresh()
  if ($p.MainWindowHandle -ne 0 -or $p.HasExited) { break }
  Start-Sleep -Milliseconds 150
}
$badTitle = ""
$badText = ""
if (-not $p.HasExited) {
  Start-Sleep -Milliseconds 400
  $p.Refresh()
  $badTitle = $p.MainWindowTitle
  $badText = WindowTexts $p.MainWindowHandle
}
Assert (-not $p.HasExited) "a damaged WebView2 file reports an error instead of opening a note"
Assert ($badTitle -eq "rNotes") ("the startup error dialog is shown ('" + $badTitle + "')")
Assert ($badText -match "Microsoft\.Web\.WebView2\.Core\.dll") "the error names the WebView2 file that could not be loaded"
Assert ($badText -match "damaged or blocked") "the error says the file may be damaged or blocked"
if (-not $p.HasExited) {
  [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
}

# ---------------------------------------------------------------- external navigation blocked
# The editor page is the only page the WebView2 may show. A page script that asks
# to leave for another site (a dropped link can do this) is cancelled; the zoom
# message it posts first proves the script ran, and the editor keeps working.
$navDir = Join-Path $WorkDir "blocked-nav"
Prepare-Folder $navDir $false
New-Item -ItemType Directory -Path (Join-Path $navDir "notes") | Out-Null
$navNote = Join-Path $navDir "notes\Alpha.md"
[System.IO.File]::WriteAllText($navNote, "Alpha`r`n`r`nbody alpha`r`n", $utf8)
$navPage = Join-Path $navDir "libs\editor\index.html"
$inject = "<script>(function () { var t = setInterval(function () { if (document.querySelector('.monaco-editor')) { clearInterval(t); if (window.chrome && window.chrome.webview) { window.chrome.webview.postMessage({ type: 'zoom', direction: 1 }); } window.location.href = 'https://example.com/'; } }, 250); })();</script>"
$html = [System.IO.File]::ReadAllText($navPage).Replace("</body>", ($inject + "</body>"))
[System.IO.File]::WriteAllText($navPage, $html, $utf8)
Assert ($html.Contains("example.com")) "the navigation test page was prepared"
$p = Start-Process -FilePath (Join-Path $navDir "rNotes.exe") -PassThru
$deadline = (Get-Date).AddSeconds(20)
while ((Get-Date) -lt $deadline) { $p.Refresh(); if ($p.MainWindowHandle -ne 0 -or $p.HasExited) { break }; Start-Sleep -Milliseconds 150 }
Assert ($p.MainWindowHandle -ne 0) "the navigation test app shows its window"
$navCfg = Join-Path $navDir "libs\cfg\rnotes.cfg"
$zoomed = Wait-Cfg $navCfg "size" "12" 9000
Assert $zoomed "the page script ran and its zoom message reached the app"
Start-Sleep -Milliseconds 2500
$p.Refresh()
Assert (-not $p.HasExited) "navigating to another site does not close the app"
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the note window survives a blocked navigation ('" + $p.MainWindowTitle + "')")
$h = $p.MainWindowHandle
[MN]::Activate($h)
[MN]::Click($h, 500, 300)
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait(" still-here")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("^s")
Assert (Wait-ForFileText $navNote "still-here" 6) "the editor still saves after the blocked navigation"
if (-not $p.HasExited) {
  $p.CloseMainWindow() | Out-Null
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
}

Write-Output ("failures=" + $script:fails)
exit $script:fails
