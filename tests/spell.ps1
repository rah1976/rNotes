param(
  [string]$Exe = "rNotes/bin/Release/net481/rNotes.exe",
  [string]$WorkDir = "%TEMP%/rnotes-spell-test"
)

# Spelling harness: proves the editor marks misspelled words, F2 corrects the
# word at the caret (or the next misspelling), the right-click menu replaces a
# word and adds one to the dictionary, the dictionary survives a restart, and
# the settings window's Spelling switch turns the whole thing off and on.
# Code fences are left alone throughout.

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
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Auto)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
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
    System.Threading.Thread.Sleep(150);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(450);
  }
  public static void RightClick(IntPtr h, int x, int y) {
    POINT p = new POINT(); p.X = x; p.Y = y;
    ClientToScreen(h, ref p);
    SetCursorPos(p.X, p.Y);
    System.Threading.Thread.Sleep(150);
    mouse_event(0x0008, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(80);
    mouse_event(0x0010, 0, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(700);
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

function Cfg($path) {
  $values = @{}
  foreach ($line in Get-Content -LiteralPath $path -ErrorAction SilentlyContinue) {
    if ($line -match "^([^#][^=]*)=(.*)$") { $values[$matches[1].Trim()] = $matches[2].Trim() }
  }
  return $values
}

function Shot($win, $path) {
  $r = New-Object MN+RECT
  [MN]::GetWindowRect($win, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $h = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap($w, $h)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.Left, $r.Top, 0, 0, (New-Object System.Drawing.Size($w, $h)))
  $g.Dispose()
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
}

function Title($p) {
  $p.Refresh()
  return $p.MainWindowTitle
}

function Start-App($dir) {
  $p = Start-Process -FilePath (Join-Path $dir "rNotes.exe") -PassThru
  $d = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 4000
  $p
}

function Stop-App($p) {
  $p.Refresh()
  if ($p.HasExited) { return }
  $p.CloseMainWindow() | Out-Null
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
  Start-Sleep -Milliseconds 400
}

function ReadText($path) {
  $deadline = (Get-Date).AddSeconds(3)
  while ($true) {
    try {
      return (Get-Content -LiteralPath $path -Raw -ErrorAction Stop)
    }
    catch {
      if ((Get-Date) -ge $deadline) { return "" }
      Start-Sleep -Milliseconds 50
    }
  }
}

function Wait-ForFileText($path, $needle, $seconds) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    $text = ReadText $path
    if ($text -like ("*" + $needle + "*")) { return $true }
    Start-Sleep -Milliseconds 200
  }
  return $false
}

function Prepare-Folder($dir) {
  if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
  New-Item -ItemType Directory -Path $dir | Out-Null
  New-Item -ItemType Directory -Path (Join-Path $dir "shots") | Out-Null
  Copy-Item -Path $Exe -Destination (Join-Path $dir "rNotes.exe") -Force
  New-Item -ItemType Directory -Path (Join-Path $dir "rNotes\lib\cfg") -Force | Out-Null
  New-Item -ItemType Directory -Path (Join-Path $dir "rNotes\notes") -Force | Out-Null
}

# ---------------------------------------------------------------- main run
Prepare-Folder $WorkDir
$notes = Join-Path $WorkDir "rNotes\notes"
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"
$userDict = Join-Path $WorkDir "rNotes\lib\cfg\userdict.txt"
$spellDir = Join-Path $WorkDir "rNotes\lib\editor\spell"
$utf8 = New-Object System.Text.UTF8Encoding($false)
$spellNote = Join-Path $notes "Spell test.md"
$menuNote = Join-Path $notes "Menu test.md"

$spellBody = @'
Spell test

teh cat sat on teh mat.
recieve this note.

```js
var teh = 1;
```
'@
$spellBody = $spellBody -replace "`r?`n", "`r`n"
[IO.File]::WriteAllText($spellNote, $spellBody, $utf8)
[IO.File]::WriteAllText($menuNote,
  "Menu test`r`n`r`nrecieve this note.`r`nzzqq nonsense.`r`n", $utf8)
[IO.File]::WriteAllText($cfgPath,
  "width=940`r`nheight=720`r`nmaximized=0`r`nsidebar=190`r`nfont=Segoe UI`r`nsize=11.5`r`nlast=" + $spellNote + "`r`n", $utf8)

$p = Start-App $WorkDir
$h = $p.MainWindowHandle
[MN]::Activate($h)
Wait-Until { (Title $p) -eq "rNotes - Spell test" } 12000 | Out-Null
Assert ((Title $p) -eq "rNotes - Spell test") ("the spelling note opens ('" + (Title $p) + "')")
Assert (Test-Path (Join-Path $spellDir "en_US.dic")) "the exe unpacks the spelling dictionary at startup"
Assert (Test-Path (Join-Path $spellDir "spell.js")) "the exe unpacks the spell-check page at startup"
Assert (Test-Path (Join-Path $spellDir "freq.txt")) "the exe unpacks the suggestion word list at startup"
Wait-Cfg $cfgPath "spell" "1" 3000 | Out-Null
Assert ((Cfg $cfgPath)["spell"] -eq "1") "spell checking is on by default"
Shot $h (Join-Path $WorkDir "shots/01-underlines.png")

# ---------------------------------------------------------------- F2
[MN]::Activate($h)
[MN]::Click($h, 500, 300)
[System.Windows.Forms.SendKeys]::SendWait("^{HOME}")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("{F2}")
Wait-Until { (StatusText $h) -match 'Corrected\s+"teh"\s+to\s+"the"' } 5000 | Out-Null
Assert ((StatusText $h) -match 'Corrected\s+"teh"\s+to\s+"the"') ("F2 corrects the first misspelling ('" + (StatusText $h) + "')")
[System.Windows.Forms.SendKeys]::SendWait("^s")
Assert (Wait-ForFileText $spellNote "the cat sat on teh mat." 6000) "the first correction reaches the note file"
[System.Windows.Forms.SendKeys]::SendWait("{F2}")
Start-Sleep -Milliseconds 600
[System.Windows.Forms.SendKeys]::SendWait("^s")
Assert (Wait-ForFileText $spellNote "the cat sat on the mat." 6000) "a second F2 corrects the next word"
[System.Windows.Forms.SendKeys]::SendWait("{F2}")
Start-Sleep -Milliseconds 600
[System.Windows.Forms.SendKeys]::SendWait("^s")
Assert (Wait-ForFileText $spellNote "receive this note." 6000) "F2 keeps correcting further words"
Start-Sleep -Milliseconds 600
$body = ReadText $spellNote
Assert ($body.Contains("var teh = 1;")) "a misspelling inside a fenced code block is left alone"
Assert (-not $body.Contains("var the = 1;")) "the code block is never rewritten"
Shot $h (Join-Path $WorkDir "shots/02-corrected.png")

# ---------------------------------------------------------------- right-click menu
[MN]::Click($h, 60, 85)
Wait-Until { (Title $p) -eq "rNotes - Menu test" } 4000 | Out-Null
Assert ((Title $p) -eq "rNotes - Menu test") ("the menu note opens ('" + (Title $p) + "')")
[MN]::Activate($h)
[MN]::RightClick($h, 290, 113)
Shot $h (Join-Path $WorkDir "shots/03-menu.png")
# The menu opens at the pointer: the first suggestion is one row below it.
[MN]::Click($h, 390, 135)
Start-Sleep -Milliseconds 600
Wait-Until { (StatusText $h) -match 'Corrected\s+"recieve"\s+to\s+"receive"' } 3000 | Out-Null
[System.Windows.Forms.SendKeys]::SendWait("^s")
Wait-Until { (ReadText $menuNote) -match "receive this note\." } 6000 | Out-Null
Assert ((ReadText $menuNote) -match "receive this note\.") "the right-click suggestion replaces the word"

# ---------------------------------------------------------------- add to dictionary
[MN]::Activate($h)
[MN]::RightClick($h, 290, 132)
# zzqq has two suggestions, so "Add to dictionary" is the third row.
[MN]::Click($h, 390, 204)
Wait-Until { (Test-Path $userDict) -and ((ReadText $userDict) -match "zzqq") } 4000 | Out-Null
Assert ((Test-Path $userDict) -and ((ReadText $userDict) -match "zzqq")) "Add to dictionary writes the word to userdict.txt"
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 500
Assert ((ReadText $menuNote).Contains("zzqq nonsense.")) "adding a word leaves the note text alone"

# ---------------------------------------------------------------- restart and the dictionary
Stop-App $p
$p = Start-App $WorkDir
$h = $p.MainWindowHandle
Assert ((Title $p) -eq "rNotes - Menu test") "the last note reopens after the restart"
Assert ((ReadText $userDict) -match "zzqq") "the user dictionary survives a restart"
[MN]::Activate($h)
[MN]::Click($h, 500, 300)
[System.Windows.Forms.SendKeys]::SendWait("^{END}")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("{F2}")
Wait-Until { (StatusText $h) -match "No spelling errors" } 4000 | Out-Null
Assert ((StatusText $h) -match "No spelling errors") ("F2 finds nothing left to fix ('" + (StatusText $h) + "')")
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 600
Assert ((ReadText $menuNote).Contains("zzqq nonsense.")) "the added word is still left alone after a restart"

# ---------------------------------------------------------------- the settings switch
[MN]::Activate($h)
[MN]::Click($h, 60, 113)
Wait-Until { (Title $p) -eq "rNotes - Spell test" } 4000 | Out-Null
Assert ((Title $p) -eq "rNotes - Spell test") "the spelling note opens again"

[MN]::Click($h, 142, 20)
$settings = Wait-Window { [MN]::FindWindow($p.Id, "rNotes settings") } 4000
Assert ($settings -ne [IntPtr]::Zero) "the gear opens the settings window"
if ($settings -ne [IntPtr]::Zero) {
  Shot $settings (Join-Path $WorkDir "shots/04-settings.png")
  [MN]::Activate($settings)
  [MN]::Click($settings, 246, 63)
  Wait-Cfg $cfgPath "spell" "0" 3000 | Out-Null
  Assert ((Cfg $cfgPath)["spell"] -eq "0") ("picking Off for Spelling records spell=0 (" + (Cfg $cfgPath)["spell"] + ")")
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 700
}
[MN]::Activate($h)
[MN]::Click($h, 500, 300)
[System.Windows.Forms.SendKeys]::SendWait("^{END}")
[System.Windows.Forms.SendKeys]::SendWait("{ENTER}teh")
Start-Sleep -Milliseconds 400
[System.Windows.Forms.SendKeys]::SendWait("{F2}")
Start-Sleep -Milliseconds 800
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 800
$offBody = ReadText $spellNote
Assert ($offBody -match "teh\s*$") "F2 does nothing while Spelling is off"

[MN]::Click($h, 142, 20)
$settings = Wait-Window { [MN]::FindWindow($p.Id, "rNotes settings") } 4000
if ($settings -ne [IntPtr]::Zero) {
  [MN]::Activate($settings)
  [MN]::Click($settings, 246, 41)
  Wait-Cfg $cfgPath "spell" "1" 3000 | Out-Null
  Assert ((Cfg $cfgPath)["spell"] -eq "1") ("picking On records spell=1 (" + (Cfg $cfgPath)["spell"] + ")")
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
  Start-Sleep -Milliseconds 700
}
[MN]::Activate($h)
[MN]::Click($h, 500, 300)
[System.Windows.Forms.SendKeys]::SendWait("^{END}")
Start-Sleep -Milliseconds 300
[System.Windows.Forms.SendKeys]::SendWait("{F2}")
Start-Sleep -Milliseconds 700
[System.Windows.Forms.SendKeys]::SendWait("^s")
Wait-Until { (ReadText $spellNote) -match "(?m)^the\s*$" } 4000 | Out-Null
Assert ((ReadText $spellNote) -match "(?m)^the\s*$") "F2 corrects again once Spelling is back on"
Start-Sleep -Milliseconds 400
Assert (-not ((ReadText $spellNote) -match "teh\s*$")) "no misspelling is left at the end"
Shot $h (Join-Path $WorkDir "shots/05-spelling-on.png")

Stop-App $p
Write-Output ("failures=" + $script:fails)
exit $script:fails
