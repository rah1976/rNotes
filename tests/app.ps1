param(
  [Parameter(Mandatory=$true)][string]$Exe,
  [Parameter(Mandatory=$true)][string]$WorkDir
)

# Copies the app the way it ships: rNotes.exe, the WebView2 files in
# libs\dlls and the editor files in libs\editor beside it. The
# harnesses run against this copy, so the build folder and the user's own notes
# are never touched. All of those files are part of the release folder; the app
# does not unpack anything at startup.
if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$exeDir = Split-Path -Path $Exe -Parent
foreach ($lib in @("dlls", "editor")) {
  $source = Join-Path $exeDir ("libs\" + $lib)
  if (Test-Path $source) {
    $target = Join-Path $WorkDir ("libs\" + $lib)
    New-Item -ItemType Directory -Path $target -Force | Out-Null
    Copy-Item -Path (Join-Path $source "*") -Destination $target -Recurse -Force
  }
}
