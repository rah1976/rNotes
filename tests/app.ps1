param(
  [Parameter(Mandatory=$true)][string]$Exe,
  [Parameter(Mandatory=$true)][string]$WorkDir
)

# Copies the app the way it ships: rNotes.exe plus the WebView2 files in
# rNotes\lib\dlls beside it. The harnesses run against this copy, so the build
# folder and the user's own notes are never touched. The WebView2 files are not
# packed into the exe, so a copy of the exe alone has no editor.
if (-not (Test-Path $WorkDir)) { New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null }
Copy-Item -Path $Exe -Destination (Join-Path $WorkDir "rNotes.exe") -Force

$dlls = Join-Path (Split-Path -Path $Exe -Parent) "rNotes\lib\dlls"
if (Test-Path $dlls) {
  $target = Join-Path $WorkDir "rNotes\lib\dlls"
  New-Item -ItemType Directory -Path $target -Force | Out-Null
  Copy-Item -Path (Join-Path $dlls "*") -Destination $target -Force
}
