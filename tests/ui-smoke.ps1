param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-test",
  [switch]$Keep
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

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms

Add-Type @"
using System;
using System.Runtime.InteropServices;
public class Nat {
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
  [DllImport("user32.dll")] public static extern bool SetFocus(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, int dx, int dy, uint data, IntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cw, int ch, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
  [DllImport("user32.dll", CharSet=CharSet.Auto)] public static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
}
"@

. (Join-Path $PSScriptRoot "waits.ps1")

function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}
$script:fails = 0

function Activate($h) {
  $fg = [Nat]::GetForegroundWindow()
  $fgThread = [Nat]::GetWindowThreadProcessId($fg, [IntPtr]::Zero)
  $myThread = [Nat]::GetCurrentThreadId()
  [Nat]::AttachThreadInput($myThread, $fgThread, $true) | Out-Null
  [Nat]::AltBring($h) | Out-Null
  [Nat]::SetFocus($h) | Out-Null
  [Nat]::AttachThreadInput($myThread, $fgThread, $false) | Out-Null
  $deadline = (Get-Date).AddMilliseconds(400)
  while ((Get-Date) -lt $deadline -and [Nat]::GetForegroundWindow() -ne $h) { Start-Sleep -Milliseconds 15 }
  Start-Sleep -Milliseconds 40
}

function ClientPoint($h, $x, $y) {
  $pt = New-Object Nat+POINT
  $pt.X = $x; $pt.Y = $y
  [Nat]::ClientToScreen($h, [ref]$pt) | Out-Null
  return $pt
}

function ClickClient($h, $x, $y) {
  $p = ClientPoint $h $x $y
  [Nat]::SetCursorPos($p.X, $p.Y) | Out-Null
  Start-Sleep -Milliseconds 80
  [Nat]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)
  Start-Sleep -Milliseconds 60
  [Nat]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)
  Wait-InputIdle $h 400
  Start-Sleep -Milliseconds 60
}

function Shot($h, $name) {
  $r = New-Object Nat+RECT
  [Nat]::GetWindowRect($h, [ref]$r) | Out-Null
  $w = $r.Right - $r.Left; $hh = $r.Bottom - $r.Top
  $bmp = New-Object System.Drawing.Bitmap($w, $hh)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $hdc = $g.GetHdc()
  [Nat]::PrintWindow($h, $hdc, 2) | Out-Null
  $g.ReleaseHdc($hdc)
  $g.Dispose()
  $path = Join-Path $WorkDir ("shots/" + $name + ".png")
  $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  Write-Output ("shot " + $path)
}

function Start-App() {
  $p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
  $deadline = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $deadline) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 3500
  $p
}

function Stop-App($p) {
  $p.Refresh()
  if ($p.HasExited) { return }
  $p.CloseMainWindow() | Out-Null
  if (-not $p.WaitForExit(5000)) { $p.Kill() }
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
New-Item -ItemType Directory -Path (Join-Path $WorkDir "shots") -Force | Out-Null
$notesDir = Join-Path $WorkDir "rNotes\notes"
if (Test-Path $notesDir) { Remove-Item $notesDir -Recurse -Force }
if (Test-Path (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg")) { Remove-Item (Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg") -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"

# ---------------------------------------------------------------- launch
$proc = Start-App
$h = $proc.MainWindowHandle
Activate $h
Shot $h "01-start"

$welcome = Join-Path $notesDir "Welcome to rNotes.md"
Assert (Test-Path $welcome) "first run seeds notes\Welcome to rNotes.md"
Assert ($proc.MainWindowTitle -like "rNotes - Welcome*") "title names the open note: '$($proc.MainWindowTitle)'"
Assert (Test-Path $cfgPath) "settings file is created under rNotes\\lib\\cfg"

# ---------------------------------------------------------------- new note
ClickClient $h 22 20
Start-Sleep -Milliseconds 700
$proc.Refresh()
$created = @(Get-ChildItem $notesDir -Filter "New Note - *.md" | Sort-Object Name)
Assert ($created.Count -eq 1) ("new-note button creates one New Note - {guid}.md file (" + $created.Count + ")")
$untitled = if ($created.Count -gt 0) { $created[0].FullName } else { "" }
$noteTitle = if ($created.Count -gt 0) { $created[0].BaseName } else { "" }
Assert ($proc.MainWindowTitle -eq ("rNotes - " + $noteTitle)) ("new note is open: '$($proc.MainWindowTitle)'")

# ---------------------------------------------------------------- typing + autosave
ClickClient $h 600 320
Start-Sleep -Milliseconds 200
[System.Windows.Forms.SendKeys]::SendWait("Hello autosave")
Start-Sleep -Milliseconds 600
$before = if (Test-Path $untitled) { Get-Content -Raw -LiteralPath $untitled } else { "" }
Assert ($before -notmatch "Hello autosave") "not written before the 10 s idle delay"
# The delay is real; wait for the write rather than sleeping past it.
Wait-Until { (Get-Content -Raw -LiteralPath $untitled -ErrorAction SilentlyContinue) -match "Hello autosave" } 12000 100 | Out-Null
$after = Get-Content -Raw -LiteralPath $untitled
Assert ($after -match "Hello autosave") "autosaved after 10 s idle"
Shot $h "02-typed"

# ---------------------------------------------------------------- search filter
Activate $h
[System.Windows.Forms.SendKeys]::SendWait("^f")
Start-Sleep -Milliseconds 200
[System.Windows.Forms.SendKeys]::SendWait("Wel")
Start-Sleep -Milliseconds 600
ClickClient $h 90 92
Start-Sleep -Milliseconds 700
$proc.Refresh()
Assert ($proc.MainWindowTitle -like "rNotes - Welcome*") "search 'Wel' narrows the list to Welcome: '$($proc.MainWindowTitle)'"
Shot $h "03-search"
Activate $h
[System.Windows.Forms.SendKeys]::SendWait("^f")
[System.Windows.Forms.SendKeys]::SendWait("{ESC}{ESC}")
Start-Sleep -Milliseconds 400

# ---------------------------------------------------------------- delete
Activate $h
ClickClient $h 90 104
Start-Sleep -Milliseconds 500
$proc.Refresh()
Assert ($proc.MainWindowTitle -like "rNotes - Welcome*") "list row click selects Welcome: '$($proc.MainWindowTitle)'"
ClickClient $h 82 20
Start-Sleep -Milliseconds 900
Shot $h "04-delete-confirm"
[System.Windows.Forms.SendKeys]::SendWait("%y")
Start-Sleep -Milliseconds 900
Assert (-not (Test-Path $welcome)) "delete removes notes\Welcome to rNotes.md"
Shot $h "05-after-delete"

# ---------------------------------------------------------------- resize + remember
$r = New-Object Nat+RECT
[Nat]::GetWindowRect($h, [ref]$r) | Out-Null
$newW = 780; $newH = 560
[Nat]::SetWindowPos($h, [IntPtr]::Zero, $r.Left, $r.Top, $newW, $newH, 0x0004) | Out-Null
Start-Sleep -Milliseconds 800
Shot $h "06-resized"
Stop-App $proc
Start-Sleep -Milliseconds 500

$cfg = @{}
foreach ($line in Get-Content $cfgPath) {
  if ($line -match "^([^#][^=]*)=(.*)$") { $cfg[$matches[1].Trim()] = $matches[2].Trim() }
}
Assert ($cfg.ContainsKey("width") -and [int]$cfg["width"] -gt 700) "settings recorded the new width ($($cfg['width']))"
Assert ($cfg.ContainsKey("height") -and [int]$cfg["height"] -gt 480) "settings recorded the new height ($($cfg['height']))"

$proc2 = Start-App
$h2 = $proc2.MainWindowHandle
Activate $h2
$r2 = New-Object Nat+RECT
[Nat]::GetWindowRect($h2, [ref]$r2) | Out-Null
Shot $h2 "07-reopened"
Assert ((($r2.Right - $r2.Left) -eq $newW) -and (($r2.Bottom - $r2.Top) -eq $newH)) ("window size restored: " + ($r2.Right-$r2.Left) + "x" + ($r2.Bottom-$r2.Top) + " vs stored " + $newW + "x" + $newH)

# ---------------------------------------------------------------- word wrap + Ctrl+S
$beforeNames = @(Get-ChildItem $notesDir -Filter "*.md" | ForEach-Object { $_.Name })
Activate $h2
[System.Windows.Forms.SendKeys]::SendWait("^n")
Start-Sleep -Milliseconds 700
$proc2.Refresh()
$typed = "The quick brown fox jumps over the lazy dog while the editor keeps every long line inside the window instead of scrolling sideways, which is the whole point of word wrap and of keeping notes readable at any window width."
ClickClient $h2 600 340
Start-Sleep -Milliseconds 200
[System.Windows.Forms.SendKeys]::SendWait($typed)
Start-Sleep -Milliseconds 600
[System.Windows.Forms.SendKeys]::SendWait("^s")
Start-Sleep -Milliseconds 600
$wrapped = Get-ChildItem $notesDir -Filter "*.md" | Where-Object { $beforeNames -notcontains $_.Name } | Select-Object -First 1
Assert ($wrapped -ne $null -and ((Get-Content -Raw -LiteralPath $wrapped.FullName) -match "word wrap")) "Ctrl+S writes the note immediately"
Shot $h2 "08-wordwrap"

# ---------------------------------------------------------------- search creates a note
[System.Windows.Forms.SendKeys]::SendWait("^f")
Start-Sleep -Milliseconds 200
[System.Windows.Forms.SendKeys]::SendWait("Quokka{ENTER}")
Start-Sleep -Milliseconds 900
$quokka = Join-Path $notesDir "Quokka.md"
Assert (Test-Path $quokka) "Enter in an empty search creates notes\Quokka.md"
$proc2.Refresh()
Assert ($proc2.MainWindowTitle -eq "rNotes - Quokka") "the new note opens: '$($proc2.MainWindowTitle)'"
Shot $h2 "09-created"

# ---------------------------------------------------------------- empty state
$guard = 0
while (@(Get-ChildItem $notesDir -Filter "*.md").Count -gt 0 -and $guard -lt 20) {
  $guard++
  $left = @(Get-ChildItem $notesDir -Filter "*.md").Count
  Activate $h2
  ClickClient $h2 90 92
  Start-Sleep -Milliseconds 300
  ClickClient $h2 82 20
  [System.Windows.Forms.SendKeys]::SendWait("%y")
  # Confirm the delete landed instead of sleeping 700 ms for every note.
  Wait-Until { @(Get-ChildItem $notesDir -Filter "*.md").Count -lt $left } 4000 50 | Out-Null
}
Assert (@(Get-ChildItem $notesDir -Filter "*.md").Count -eq 0) "every note can be deleted"
Start-Sleep -Seconds 1
Shot $h2 "10-empty"
Add-Type -AssemblyName System.Drawing
$img = [System.Drawing.Bitmap]::FromFile((Join-Path $WorkDir "shots/10-empty.png"))
$bright = 0
for ($x = [int]($img.Width * 0.3); $x -lt [int]($img.Width * 0.75); $x += 2) {
  for ($y = [int]($img.Height * 0.35); $y -lt [int]($img.Height * 0.65); $y += 2) {
    $c = $img.GetPixel($x, $y)
    if (($c.R + $c.G + $c.B) -gt 200) { $bright++ }
  }
}
$img.Dispose()
Assert ($bright -gt 40) ("empty state paints its message (" + $bright + " lit pixels)")
Stop-App $proc2
Remove-Item $notesDir -Recurse -Force
New-Item -ItemType Directory -Path $notesDir | Out-Null

Write-Output ("fails=" + $script:fails)
exit $script:fails
