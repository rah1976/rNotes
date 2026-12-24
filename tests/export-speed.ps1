param(
  [string]$Exe = ""
)
if (-not $Exe) { $Exe = Join-Path (Split-Path -Path $PSScriptRoot -Parent) "bin\Release\net481\rNotes.exe" }

# The PDF exporter wraps a word wider than the line by measuring single characters
# (cached per character). Before, it re-measured every shorter prefix of the rest of
# the word, which went quadratic: an 8 000-character unbroken line took ~6 s and a
# 16 000-character one ~40 s on the UI thread. These timings pin the linear path.

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

if (-not (Test-Path $Exe)) { Write-Output ("rNotes.exe not found at " + $Exe + " - build first."); exit 2 }
$asm = [Reflection.Assembly]::LoadFrom($Exe)
$type = $asm.GetType("rNotes.NoteExporter")
$flags = [Reflection.BindingFlags]"NonPublic,Static"
$buildPdf = $type.GetMethod("BuildPdf", $flags)
if ($buildPdf -eq $null) { Write-Output "FAIL  NoteExporter.BuildPdf not found"; exit 1 }

$fence = ([string][char]96) * 3
function Try-Pdf($name, $markdown, $limitMs) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $bytes = $buildPdf.Invoke($null, @($markdown, $false))
  $sw.Stop()
  $ms = [math]::Round($sw.Elapsed.TotalMilliseconds, 1)
  $head = [System.Text.Encoding]::ASCII.GetString($bytes, 0, [Math]::Min(8, $bytes.Length))
  Assert ($head.StartsWith("%PDF-1.")) ($name + ": writes a PDF header (" + $ms + " ms)")
  Assert ($ms -lt $limitMs) ($name + ": finished in " + $ms + " ms (limit " + $limitMs + " ms)")
}

Try-Pdf "one 8 000-character word" ("x" * 8000) 1500
Try-Pdf "one 16 000-character word" ("x" * 16000) 1500
Try-Pdf "code block with an 8 000-character line" ("Title`r`n=====`r`n`r`n" + $fence + "`r`n" + ("y" * 8000) + "`r`n" + $fence + "`r`n") 1500
Try-Pdf "4 000-word paragraph" (("word " * 4000).Trim()) 1500

Write-Output ("fails=" + $script:fails)
exit $script:fails
