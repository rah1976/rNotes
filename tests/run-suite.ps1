param(
  [string]$Exe = "rNotes/bin/Release/net481/rNotes.exe",
  # One or more harness names (or leading fragments) to run, in order:
  #   -Only find,titles      -Only ui-*      (omit for the whole suite)
  [string[]]$Only = @(),
  [switch]$List
)

# Runs the UI harnesses one at a time and reports each one's PASS/FAIL count and
# wall time. The harnesses drive the real desktop with mouse and keyboard input,
# so they cannot overlap; they are sequential by design, not by accident.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1 -Only find,titles
#
# The exit code is the number of failed assertions across everything that ran.

$order = @(
  "ui-smoke", "welcome", "hover", "scrollbar", "notes-io", "titles", "restore",
  "menus", "trim", "close-guard", "zoom-center", "long-name", "exports", "find",
  "monaco", "spell", "focus-caret", "font-picker"
)

if ($List) {
  $order | ForEach-Object { Write-Output $_ }
  exit 0
}

$selected = @()
if ($Only.Count -eq 0) {
  $selected = $order
} else {
  foreach ($pattern in $Only) {
    foreach ($name in $pattern -split ",") {
      $name = $name.Trim()
      if (-not $name) { continue }
      $hits = @($order | Where-Object { $_ -like $name -or $_ -like ($name + "*") })
      if ($hits.Count -eq 0) { Write-Output ("no harness matches '" + $name + "'"); exit 2 }
      foreach ($hit in $hits) { if ($selected -notcontains $hit) { $selected += $hit } }
    }
  }
}

if (-not (Test-Path $Exe)) { Write-Output ("rNotes.exe not found at " + $Exe + " - build first."); exit 2 }

$logDir = Join-Path $PSScriptRoot "logs"
New-Item -ItemType Directory -Path $logDir -Force | Out-Null

$results = @()
$started = Get-Date

foreach ($name in $selected) {
  $script = Join-Path $PSScriptRoot ($name + ".ps1")
  if (-not (Test-Path $script)) { Write-Output ("missing harness " + $script); continue }

  $log = Join-Path $logDir ($name + ".log")
  $sw = [Diagnostics.Stopwatch]::StartNew()
  & powershell -NoProfile -ExecutionPolicy Bypass -File $script -Exe $Exe 2>&1 | Tee-Object -FilePath $log | Out-Null
  $code = $LASTEXITCODE
  $sw.Stop()

  $text = if (Test-Path $log) { Get-Content -Raw -LiteralPath $log } else { "" }
  $pass = ([regex]::Matches($text, "(?m)^PASS ")).Count
  $fail = ([regex]::Matches($text, "(?m)^FAIL ")).Count
  if ($fail -eq 0 -and $code -ne 0) { $fail = $code }   # a harness that died before asserting

  $results += [pscustomobject]@{
    name = $name; pass = $pass; fail = $fail; seconds = [math]::Round($sw.Elapsed.TotalSeconds, 1)
  }
  Write-Output ("{0,-12} {1,3} pass {2,3} fail  {3,6:N1}s{4}" -f $name, $pass, $fail, $sw.Elapsed.TotalSeconds,
    $(if ($fail -gt 0) { "   <- " + $log } else { "" }))
}

$totalPass = ($results | Measure-Object -Property pass -Sum).Sum
$totalFail = ($results | Measure-Object -Property fail -Sum).Sum
$elapsed = ((Get-Date) - $started).TotalSeconds

Write-Output ""
Write-Output ("{0} harnesses  {1} passed  {2} failed  {3:N0}s in the harnesses  {4:N0}s wall" -f `
  $results.Count, $totalPass, $totalFail, (($results | Measure-Object -Property seconds -Sum).Sum), $elapsed)
if ($totalFail -gt 0) {
  Write-Output ""
  Write-Output "Failures:"
  foreach ($r in $results) {
    if ($r.fail -gt 0) {
      $log = Join-Path $logDir ($r.name + ".log")
      Get-Content -LiteralPath $log | Where-Object { $_ -match "^FAIL " } | ForEach-Object { Write-Output ("  " + $r.name + ": " + $_) }
    }
  }
}

exit ([int]$totalFail)
