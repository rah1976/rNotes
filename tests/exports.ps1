param(
  [string]$Exe = "",
  [string]$WorkDir = "%TEMP%/rnotes-exports"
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

# The two editor toolbar icons write the open note to the exports folder beside
# the exe: a standalone HTML page and a PDF. The notes folder must be untouched.

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public class EX {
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
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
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
    System.Threading.Thread.Sleep(450);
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
}
"@

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function StatusText($h) {
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $bar = $all | Where-Object { $_.Current.Name -match "note" } | Select-Object -First 1
  if ($bar) { return $bar.Current.Name } else { return "" }
}

function WindowText($h) {
  $root = [System.Windows.Automation.AutomationElement]::FromHandle($h)
  $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
  $names = @()
  foreach ($e in $all) { if ($e.Current.Name) { $names += $e.Current.Name } }
  return ($names -join "`n")
}

function WindowCentre($h) {
  $r = New-Object EX+RECT
  [EX]::GetWindowRect($h, [ref]$r) | Out-Null
  return @((($r.Left + $r.Right) / 2), (($r.Top + $r.Bottom) / 2))
}

function Start-App {
  $p = Start-Process -FilePath (Join-Path $WorkDir "rNotes.exe") -PassThru
  $d = (Get-Date).AddSeconds(20)
  while ((Get-Date) -lt $d) { $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break }; Start-Sleep -Milliseconds 150 }
  if ($p.MainWindowHandle -eq 0) { throw "app did not show a window" }
  Start-Sleep -Milliseconds 3500
  $p
}

if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir | Out-Null }
$notes = Join-Path $WorkDir "rNotes\notes"
$exports = Join-Path $WorkDir "rNotes\exports"
foreach ($dir in @($notes, $exports)) {
  if (Test-Path $dir) { Remove-Item $dir -Recurse -Force }
}
New-Item -ItemType Directory -Path $notes | Out-Null
$cfgPath = Join-Path $WorkDir "rNotes\lib\cfg\rnotes.cfg"
if (Test-Path $cfgPath) { Remove-Item $cfgPath -Force }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$fence = ([string][char]96) * 3
$markdown = "Alpha`r`n=====`r`n`r`nA **bold** word, an *italic* word and ``code``.`r`n`r`n## Section`r`n`r`n- first`r`n- second`r`n`r`n1. one`r`n2. two`r`n`r`n> quoted`r`n`r`n" + $fence + "`r`ncode <tag>`r`n" + $fence + "`r`n`r`n[link](https://example.com)`r`n"
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText((Join-Path $notes "Alpha.md"), $markdown, $utf8)

$p = Start-App
$h = $p.MainWindowHandle
[EX]::Activate($h)

# ---------------------------------------------------------------- HTML
[EX]::Click($h, 215, 20)
Start-Sleep -Milliseconds 600
$dialog = [EX]::Find($p.Id, "Export note")
Assert ($dialog -ne [IntPtr]::Zero) "the HTML export opens the theme dialog"
if ($dialog -ne [IntPtr]::Zero) {
  $mr = New-Object EX+RECT
  $dr = New-Object EX+RECT
  [EX]::GetWindowRect($h, [ref]$mr) | Out-Null
  [EX]::GetWindowRect($dialog, [ref]$dr) | Out-Null
  $mcx = ($mr.Left + $mr.Right) / 2
  $mcy = ($mr.Top + $mr.Bottom) / 2
  $dcx = ($dr.Left + $dr.Right) / 2
  $dcy = ($dr.Top + $dr.Bottom) / 2
  Assert (([Math]::Abs($mcx - $dcx) -le 2) -and ([Math]::Abs($mcy - $dcy) -le 2)) ("the theme dialog is centred on the main window (" + $mcx + "," + $mcy + " vs " + $dcx + "," + $dcy + ")")
  [EX]::Activate($dialog)
  [System.Windows.Forms.SendKeys]::SendWait("l")
}
Start-Sleep -Milliseconds 900
$htmlPath = Join-Path $exports "Alpha.html"
Assert (Test-Path $exports) "the exports folder is created under rNotes"
Assert (Test-Path $htmlPath) "the HTML icon writes exports\\Alpha.html"
if (Test-Path $htmlPath) {
  $html = [System.IO.File]::ReadAllText($htmlPath)
  Assert ($html -match "background:#fff") "the light HTML export uses the light background"
  Assert ($html -match "color:#222") "the light HTML export uses dark text"
  Assert ($html -match "<h1>Alpha</h1>") "HTML renders the setext title as h1"
  Assert ($html -match "<strong>bold</strong>") "HTML renders bold"
  Assert ($html -match "<em>italic</em>") "HTML renders italic"
  Assert ($html -match "<code>code</code>") "HTML renders inline code"
  Assert ($html -match "<h2>Section</h2>") "HTML renders the hash heading"
  Assert ($html -match "<ul>" -and $html -match "<li>first</li>") "HTML renders a bullet list"
  Assert ($html -match "<ol>" -and $html -match "<li>one</li>") "HTML renders a numbered list"
  Assert ($html -match "<blockquote>") "HTML renders a quote"
  Assert ($html -match "<pre><code>code &lt;tag&gt;</code></pre>") "HTML escapes code and keeps the fenced block"
  Assert ($html -match '<a href="https://example.com">link</a>') "HTML renders links"
  Assert ($html -match "<meta charset=`"utf-8`">") "HTML declares UTF-8"
}

# Re-exporting the HTML must ask before replacing the file. Choose Overwrite,
# then the dark theme, and check that only the original file changed.
[EX]::Click($h, 215, 20)
Start-Sleep -Milliseconds 700
$conflict = [EX]::Find($p.Id, "Export already exists")
Assert ($conflict -ne [IntPtr]::Zero) "a second HTML export asks before overwriting"
if ($conflict -ne [IntPtr]::Zero) {
  $mc = WindowCentre $h
  $dc = WindowCentre $conflict
  Assert (([Math]::Abs($mc[0] - $dc[0]) -le 2) -and ([Math]::Abs($mc[1] - $dc[1]) -le 2)) ("the conflict dialog is centred on the main window (" + $mc[0] + "," + $mc[1] + " vs " + $dc[0] + "," + $dc[1] + ")")
  $text = WindowText $conflict
  Assert ($text -match "Alpha\.html") "the conflict dialog names the existing file"
  Assert ($text -match "Alpha 2\.html") "the conflict dialog offers the numbered name"
  [EX]::Activate($conflict)
  [System.Windows.Forms.SendKeys]::SendWait("o")
}
Start-Sleep -Milliseconds 600
$dialog = [EX]::Find($p.Id, "Export note")
Assert ($dialog -ne [IntPtr]::Zero) "overwriting still opens the theme dialog"
if ($dialog -ne [IntPtr]::Zero) {
  [EX]::Activate($dialog)
  [System.Windows.Forms.SendKeys]::SendWait("d")
}
Start-Sleep -Milliseconds 900
Assert (-not (Test-Path (Join-Path $exports "Alpha 2.html"))) "overwriting does not leave a numbered copy"
Assert (@(Get-ChildItem $exports -Filter "*.html").Count -eq 1) "overwriting keeps one HTML export"
if (Test-Path $htmlPath) {
  $htmlDark = [System.IO.File]::ReadAllText($htmlPath)
  Assert ($htmlDark -match "background:#201f1f") "the dark HTML export uses the dark background"
  Assert ($htmlDark -match "color:#d4d4d4") "the dark HTML export uses light text"
  Assert ($htmlDark -match "color:#9eb6ff") "the dark HTML export uses light headings"
}

# ---------------------------------------------------------------- PDF
[EX]::Click($h, 245, 20)
Start-Sleep -Milliseconds 600
$dialog = [EX]::Find($p.Id, "Export note")
Assert ($dialog -ne [IntPtr]::Zero) "the PDF export opens the theme dialog"
if ($dialog -ne [IntPtr]::Zero) {
  [EX]::Activate($dialog)
  [System.Windows.Forms.SendKeys]::SendWait("d")
}
Start-Sleep -Milliseconds 1000
$pdfPath = Join-Path $exports "Alpha.pdf"
Assert (Test-Path $pdfPath) "the PDF icon writes exports\\Alpha.pdf"
if (Test-Path $pdfPath) {
  $bytes = [System.IO.File]::ReadAllBytes($pdfPath)
  $pdf = [System.Text.Encoding]::ASCII.GetString($bytes)
  Assert ($bytes.Length -gt 1000) ("the PDF has content (" + $bytes.Length + " bytes)")
  Assert ($pdf.StartsWith("%PDF-1.4")) "the PDF has a PDF header"
  Assert ($pdf.EndsWith("%%EOF`n")) "the PDF ends with %%EOF"
  Assert ($pdf -match "/Type /Page") "the PDF has a page object"
  Assert ($pdf -match "/BaseFont /Helvetica") "the PDF uses a built-in Helvetica font"
  Assert ($pdf -match "/BaseFont /Courier") "the PDF uses a built-in Courier font"
  Assert ($pdf -match "0.125 0.122 0.122 rg") "the dark PDF paints the dark page background"
  Assert ($pdf -match "0 0 612 792 re f") "the dark background covers the page"
  Assert ($pdf -match "0.831 0.831 0.831 rg") "the dark PDF uses light body text"
  $marker = "startxref`n"
  $start = $pdf.LastIndexOf($marker)
  Assert ($start -gt 0) "the PDF has a startxref"
  if ($start -gt 0) {
    $tail = $pdf.Substring($start + $marker.Length)
    $offset = 0
    $line = ($tail -split "`n")[0]
    Assert ([int]::TryParse($line, [ref]$offset)) "the startxref offset is a number"
    Assert ($offset -gt 0 -and $offset -lt $bytes.Length) "the startxref offset points inside the file"
    if ($offset -gt 0 -and $offset -lt $bytes.Length) {
      $at = [System.Text.Encoding]::ASCII.GetString($bytes, $offset, [Math]::Min(4, $bytes.Length - $offset))
      Assert ($at -eq "xref") "the startxref offset lands on the xref table"
    }
  }
}

# Keeping both: a second PDF export offers Alpha 2.pdf and must leave the
# first PDF exactly as it was.
$pdfBefore = [System.IO.File]::ReadAllBytes($pdfPath)
[EX]::Click($h, 245, 20)
Start-Sleep -Milliseconds 700
$conflict = [EX]::Find($p.Id, "Export already exists")
Assert ($conflict -ne [IntPtr]::Zero) "a second PDF export asks before overwriting"
if ($conflict -ne [IntPtr]::Zero) {
  $text = WindowText $conflict
  Assert ($text -match "Alpha\.pdf") "the PDF conflict dialog names the existing file"
  Assert ($text -match "Alpha 2\.pdf") "the PDF conflict dialog offers Alpha 2.pdf"
  [EX]::Activate($conflict)
  [System.Windows.Forms.SendKeys]::SendWait("k")
}
Start-Sleep -Milliseconds 600
$dialog = [EX]::Find($p.Id, "Export note")
Assert ($dialog -ne [IntPtr]::Zero) "keeping both still opens the theme dialog"
if ($dialog -ne [IntPtr]::Zero) {
  [EX]::Activate($dialog)
  [System.Windows.Forms.SendKeys]::SendWait("l")
}
Start-Sleep -Milliseconds 1000
$pdf2Path = Join-Path $exports "Alpha 2.pdf"
Assert (Test-Path $pdf2Path) "keeping both writes exports\\Alpha 2.pdf"
if (Test-Path $pdf2Path) {
  $pdf2 = [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes($pdf2Path))
  Assert ($pdf2.StartsWith("%PDF-1.4")) "the numbered PDF is a PDF"
  Assert (-not ($pdf2 -match "0.125 0.122 0.122 rg")) "the numbered PDF uses the light theme"
}
Assert ([Convert]::ToBase64String([System.IO.File]::ReadAllBytes($pdfPath)) -eq [Convert]::ToBase64String($pdfBefore)) "keeping both leaves the first PDF unchanged"

# Keeping both for HTML: the next free number after Alpha.html is Alpha 2.html.
$htmlBefore = [System.IO.File]::ReadAllText($htmlPath)
[EX]::Click($h, 215, 20)
Start-Sleep -Milliseconds 700
$conflict = [EX]::Find($p.Id, "Export already exists")
Assert ($conflict -ne [IntPtr]::Zero) "a third HTML export asks again"
if ($conflict -ne [IntPtr]::Zero) {
  $text = WindowText $conflict
  Assert ($text -match "Alpha 2\.html") "the conflict dialog offers Alpha 2.html"
  [EX]::Activate($conflict)
  [System.Windows.Forms.SendKeys]::SendWait("k")
}
Start-Sleep -Milliseconds 600
$dialog = [EX]::Find($p.Id, "Export note")
Assert ($dialog -ne [IntPtr]::Zero) "the third HTML export opens the theme dialog"
if ($dialog -ne [IntPtr]::Zero) {
  [EX]::Activate($dialog)
  [System.Windows.Forms.SendKeys]::SendWait("l")
}
Start-Sleep -Milliseconds 900
$html2Path = Join-Path $exports "Alpha 2.html"
Assert (Test-Path $html2Path) "keeping both writes exports\\Alpha 2.html"
if (Test-Path $html2Path) {
  $html2 = [System.IO.File]::ReadAllText($html2Path)
  Assert ($html2 -match "background:#fff") "the numbered HTML export uses the light background"
}
Assert ([System.IO.File]::ReadAllText($htmlPath) -eq $htmlBefore) "the numbered HTML export leaves the first HTML alone"

# With Alpha.html and Alpha 2.html taken, the next prompt must skip to Alpha 3.html.
$htmlCount = @(Get-ChildItem $exports -Filter "*.html").Count
[EX]::Click($h, 215, 20)
Start-Sleep -Milliseconds 700
$conflict = [EX]::Find($p.Id, "Export already exists")
Assert ($conflict -ne [IntPtr]::Zero) "a taken numbered name makes the next export ask"
if ($conflict -ne [IntPtr]::Zero) {
  $text = WindowText $conflict
  Assert ($text -match "Alpha 3\.html") "the conflict dialog skips taken names and offers Alpha 3.html"
  [EX]::Activate($conflict)
  [System.Windows.Forms.SendKeys]::SendWait("{ESC}")
}
Start-Sleep -Milliseconds 700
Assert (@(Get-ChildItem $exports -Filter "*.html").Count -eq $htmlCount) "Escape cancels without writing an export"
Assert ([EX]::Find($p.Id, "Export note") -eq [IntPtr]::Zero) "Escape closes before the theme dialog"
Assert ([EX]::Find($p.Id, "Export already exists") -eq [IntPtr]::Zero) "Escape closes the conflict dialog"

# Tab to Cancel and press Enter: the focused button wins. Enter on Cancel used to
# choose Keep both and write a numbered copy.
$htmlCount = @(Get-ChildItem $exports -Filter "*.html").Count
[EX]::Click($h, 215, 20)
Start-Sleep -Milliseconds 700
$conflict = [EX]::Find($p.Id, "Export already exists")
Assert ($conflict -ne [IntPtr]::Zero) "the conflict dialog opens for the Enter-on-Cancel check"
if ($conflict -ne [IntPtr]::Zero) {
  [EX]::Activate($conflict)
  [System.Windows.Forms.SendKeys]::SendWait("{TAB}")
  Start-Sleep -Milliseconds 250
  [System.Windows.Forms.SendKeys]::SendWait("{ENTER}")
}
Start-Sleep -Milliseconds 800
Assert ([EX]::Find($p.Id, "Export already exists") -eq [IntPtr]::Zero) "Enter on Cancel closes the conflict dialog"
Assert ([EX]::Find($p.Id, "Export note") -eq [IntPtr]::Zero) "Enter on Cancel does not continue to the theme dialog"
Assert (@(Get-ChildItem $exports -Filter "*.html").Count -eq $htmlCount) "Enter on Cancel writes no export"

# The source note must not be changed by exporting.
$noteText = [System.IO.File]::ReadAllText((Join-Path $notes "Alpha.md"))
Assert ($noteText -eq $markdown) "exporting leaves the note file alone"
Assert (@(Get-ChildItem $notes -Filter "*.md").Count -eq 1) "no extra note files were created"

$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(5000)) { $p.Kill() }

Write-Output ("fails=" + $script:fails)
exit $script:fails
