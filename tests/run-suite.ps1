param(
  [string]$Exe = "",
  # One or more harness names (or leading fragments), in order:
  #   -Only find,titles      -Only ui-*      -Only monaco
  [string[]]$Only = @(),
  # Every harness, including the slow ones that are on demand by default.
  [switch]$Full,
  [switch]$List
)
if (-not $Exe) { $Exe = Join-Path (Split-Path -Path $PSScriptRoot -Parent) "bin\Release\net481\rNotes.exe" }

# Runs the UI harnesses one at a time and reports each one's PASS/FAIL count and
# wall time. The harnesses drive the real desktop with mouse and keyboard input,
# so they cannot overlap; they are sequential by design, not by accident.
#
# The default run is the quick tier: the fast, high-signal harnesses that cover the
# ordinary note flows. The rest are on demand: -Full runs every harness, and -Only
# names any harness (or a leading fragment) when a change touches one area.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1 -Full
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1 -Only find,titles
#   powershell -NoProfile -ExecutionPolicy Bypass -File tests/run-suite.ps1 -List
#
# The exit code is the number of failed assertions across everything that ran.

$order = @(
  "ui-smoke", "autosave", "welcome", "hover", "scrollbar", "notes-io", "titles", "restore",
  "layout", "menus", "trim", "close-guard", "zoom-center", "long-name", "exports", "export-speed",
  "find", "replace", "find-many", "monaco", "focus-caret", "switch-race", "font-picker"
)

# The default tier: the harnesses that pay for themselves on any ordinary change.
# Run -Only monaco for editor/handshake changes, -Only exports for the exporters,
# and -Full (all of the above plus welcome, hover, scrollbar, restore, menus, trim,
# zoom-center, long-name, focus-caret and font-picker) before a release.
$quick = @("ui-smoke", "notes-io", "find", "replace", "exports", "close-guard", "titles")

if ($List) {
  Write-Output "quick (default):"
  $quick | ForEach-Object { Write-Output ("  " + $_) }
  Write-Output "on demand (-Full, or -Only <name>):"
  $order | Where-Object { $quick -notcontains $_ } | ForEach-Object { Write-Output ("  " + $_) }
  exit 0
}

$selected = @()
if ($Only.Count -gt 0) {
  foreach ($pattern in $Only) {
    foreach ($name in $pattern -split ",") {
      $name = $name.Trim()
      if (-not $name) { continue }
      $hits = @($order | Where-Object { $_ -like $name -or $_ -like ($name + "*") })
      if ($hits.Count -eq 0) { Write-Output ("no harness matches '" + $name + "'"); exit 2 }
      foreach ($hit in $hits) { if ($selected -notcontains $hit) { $selected += $hit } }
    }
  }
} elseif ($Full) {
  $selected = $order
} else {
  $selected = @($order | Where-Object { $quick -contains $_ })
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
