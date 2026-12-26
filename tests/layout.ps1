param(
  [string]$Exe = "",
  [string]$WorkDir = (Join-Path $env:TEMP "rnotes-layout")
)
if (-not $Exe) { $Exe = Join-Path (Split-Path -Path $PSScriptRoot -Parent) "bin\Release\net481\rNotes.exe" }

# A working folder reused from an older build can still hold the old beside-the-exe
# notes\, exports\ and editor\ folders. Remove them (and the app's own data folder)
# before arranging, so a migration never merges a previous run into this one.
foreach ($junk in @("libs", "rNotes", "notes", "exports", "editor", "webview2", "rnotes.cfg", "fresh", "upgrade", "zip")) {
  $stale = Join-Path $WorkDir $junk
  if (Test-Path $stale) { Remove-Item $stale -Recurse -Force }
}
New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null

# The release folder has every file in place before the app starts: notes\,
# exports\ and libs\ beside the exe, with the WebView2 and Monaco files in
# libs\dlls and libs\editor. Starting the app must not extract anything into
# libs\editor or create a folder under rNotes. A folder from the previous layout
# (exports\ and lib\ under rNotes\) has its exports brought beside the exe, its
# settings, browser profile and libraries moved into libs\, the old rNotes
# folder dropped, and the settings file's last note and caret positions pointed
# at the new places.

$script:fails = 0
function Assert($cond, $msg) {
  if ($cond) { Write-Output ("PASS  " + $msg) } else { Write-Output ("FAIL  " + $msg); $script:fails++ }
}

function Start-App($dir) {
  $p = Start-Process -FilePath (Join-Path $dir "rNotes.exe") -PassThru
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
  Start-Sleep -Milliseconds 400
}

function EditorSignature($dir) {
  $prefix = $dir.Length
  return (@(Get-ChildItem $dir -Recurse -File | Sort-Object FullName |
            ForEach-Object { $_.FullName.Substring($prefix) + "|" + $_.Length + "|" + $_.LastWriteTimeUtc.Ticks }) -join ";")
}

# ---------------------------------------------------------------- release zip
# The Release build also writes rNotes-<version>.zip in the project root: the
# portable folder under one top-level rNotes\ folder, with no runtime state.
$repo = Split-Path -Path $PSScriptRoot -Parent
$zips = @(Get-ChildItem -LiteralPath $repo -Filter "rNotes-*.zip" -File)
Assert ($zips.Count -eq 1) ("the project root holds one release zip (found " + $zips.Count + ")")
if ($zips.Count -eq 1) {
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [System.IO.Compression.ZipFile]::OpenRead($zips[0].FullName)
  try {
    $entries = @($zip.Entries | Where-Object { $_.Name -ne "" } | ForEach-Object { $_.FullName })
  } finally {
    $zip.Dispose()
  }
  Assert ($entries -contains "rNotes/rNotes.exe") "the release zip carries rNotes.exe inside a top-level rNotes folder"
  Assert ($entries -contains "rNotes/rNotes.exe.config") "the release zip carries rNotes.exe.config"
  Assert ($entries -contains "rNotes/libs/dlls/WebView2Loader.dll") "the release zip carries the WebView2 loader"
  Assert ($entries -contains "rNotes/libs/dlls/Microsoft.Web.WebView2.Core.dll") "the release zip carries the WebView2 core assembly"
  Assert ($entries -contains "rNotes/libs/dlls/Microsoft.Web.WebView2.WinForms.dll") "the release zip carries the WebView2 WinForms assembly"
  Assert ($entries -contains "rNotes/libs/editor/index.html") "the release zip carries the Monaco page"
  Assert ($entries -contains "rNotes/libs/editor/vs/editor/editor.main.js") "the release zip carries the Monaco files"
  $junk = @($entries | Where-Object { $_ -match "(^|/)notes/|/libs/(cfg|webview2)/|/exports/|\.pdb$|\.tmp$|rnotes\.cfg$" })
  Assert ($junk.Count -eq 0) ("the release zip carries no notes, settings, browser profile, exports or symbols (" + ($junk -join ", ") + ")")

  $extract = Join-Path $WorkDir "zip"
  if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force }
  [System.IO.Compression.ZipFile]::ExtractToDirectory($zips[0].FullName, $extract)
  $portable = Join-Path $extract "rNotes"
  Assert (Test-Path -LiteralPath (Join-Path $portable "rNotes.exe")) "the release zip extracts to an rNotes folder holding rNotes.exe"

  $p = Start-App $portable
  Assert ($p.MainWindowTitle -like "rNotes - Welcome*") "the app extracted from the release zip starts and seeds its guide"
  Assert (Test-Path -LiteralPath (Join-Path $portable "notes\Welcome to rNotes.md")) "the extracted app keeps its notes inside its own folder"
  Assert (Test-Path -LiteralPath (Join-Path $portable "libs\\cfg\\rnotes.cfg")) "the extracted app keeps its settings inside its own folder"
  Assert (Test-Path -LiteralPath (Join-Path $portable "exports")) "the extracted app creates exports beside the exe"
  Assert (-not (Test-Path -LiteralPath (Join-Path $repo "notes"))) "running the extracted app writes nothing into the project folder"
  Stop-App $p
}

# ---------------------------------------------------------------- fresh folder
$fresh = Join-Path $WorkDir "fresh"
& (Join-Path $PSScriptRoot "app.ps1") -Exe $Exe -WorkDir $fresh
$editorDir = Join-Path $fresh "libs\editor"
Assert (Test-Path (Join-Path $editorDir "index.html")) "the release copy carries the Monaco page in libs\editor"
Assert (Test-Path (Join-Path $fresh "libs\dlls\WebView2Loader.dll")) "the release copy carries the WebView2 files in libs\dlls"
$before = EditorSignature $editorDir

$p = Start-App $fresh
Assert ($p.MainWindowTitle -like "rNotes - Welcome*") "first run opens the seeded guide ('" + $p.MainWindowTitle + "')"
Assert (Test-Path (Join-Path $fresh "notes\Welcome to rNotes.md")) "first run seeds notes\Welcome to rNotes.md beside the exe"
Assert (-not (Test-Path (Join-Path $fresh "rNotes"))) "no rNotes folder is created beside the exe"
Assert (Test-Path (Join-Path $fresh "exports")) "the exports folder is created beside the exe"
Assert (Test-Path (Join-Path $fresh "libs\webview2")) "the browser profile is created under libs\webview2"
Assert (Test-Path (Join-Path $fresh "libs\\cfg\\rnotes.cfg")) "the settings file is created under libs\cfg"
Assert (-not (Test-Path (Join-Path $editorDir ".version"))) "no extraction marker is written into libs\editor"
$after = EditorSignature $editorDir
Assert ($before -eq $after) "starting the app does not extract or rewrite anything in libs\editor"
Stop-App $p

# ---------------------------------------------------------------- previous layout
# The layout up to v1.1.134: exports\ and lib\ (cfg, dlls, editor, webview2)
# under rNotes\, notes both beside the exe and under rNotes\notes, old editor
# caches beside the exe and under rNotes. The new build moves exports beside the
# exe, moves the settings, libraries and browser profile into libs\, drops the
# old rNotes folder, and points the settings' note paths at the moved notes.
$up = Join-Path $WorkDir "upgrade"
& (Join-Path $PSScriptRoot "app.ps1") -Exe $Exe -WorkDir $up
New-Item -ItemType Directory -Path (Join-Path $up "rNotes\lib\cfg") -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $up "notes") -Force | Out-Null
Set-Content -LiteralPath (Join-Path $up "notes\Old.md") -Value "Old`r`n`r`nold beside the exe`r`n" -Encoding UTF8
New-Item -ItemType Directory -Path (Join-Path $up "exports") -Force | Out-Null
Set-Content -LiteralPath (Join-Path $up "exports\Beside.html") -Value "<html>beside</html>" -Encoding ASCII
New-Item -ItemType Directory -Path (Join-Path $up "rNotes\notes") -Force | Out-Null
Set-Content -LiteralPath (Join-Path $up "rNotes\notes\Alpha.md") -Value "Alpha`r`n=====`r`n`r`nalpha body text`r`n" -Encoding UTF8
Set-Content -LiteralPath (Join-Path $up "rNotes\notes\Beta.md") -Value "Beta`r`n====`r`n`r`nbeta body`r`n" -Encoding UTF8
New-Item -ItemType Directory -Path (Join-Path $up "rNotes\exports") -Force | Out-Null
Set-Content -LiteralPath (Join-Path $up "rNotes\exports\Old.html") -Value "<html>old</html>" -Encoding ASCII
New-Item -ItemType Directory -Path (Join-Path $up "rNotes\lib\webview2") -Force | Out-Null
Set-Content -LiteralPath (Join-Path $up "rNotes\lib\webview2\old-profile.txt") -Value "old profile" -Encoding ASCII
New-Item -ItemType Directory -Path (Join-Path $up "rNotes\lib\dlls") -Force | Out-Null
Set-Content -LiteralPath (Join-Path $up "rNotes\lib\dlls\old-marker.txt") -Value "old dlls" -Encoding ASCII
New-Item -ItemType Directory -Path (Join-Path $up "editor") -Force | Out-Null
Set-Content -LiteralPath (Join-Path $up "editor\stale.txt") -Value "old cache" -Encoding ASCII
New-Item -ItemType Directory -Path (Join-Path $up "rNotes\editor") -Force | Out-Null
Set-Content -LiteralPath (Join-Path $up "rNotes\editor\stale.txt") -Value "old cache" -Encoding ASCII
Set-Content -LiteralPath (Join-Path $up "rNotes\lib\editor\index.html") -Value "old editor" -Encoding ASCII
Set-Content -LiteralPath (Join-Path $up "rNotes\lib\editor\.version") -Value "monaco-0.58.0-7" -Encoding ASCII
$oldAlpha = Join-Path $up "rNotes\notes\Alpha.md"
$oldBeta = Join-Path $up "rNotes\notes\Beta.md"
$newAlpha = Join-Path $up "notes\Alpha.md"
$newBeta = Join-Path $up "notes\Beta.md"
$oldCfgPath = Join-Path $up "rNotes\lib\cfg\rnotes.cfg"
$cfgPath = Join-Path $up "libs\cfg\rnotes.cfg"
$cfgText = "width=940`r`nheight=720`r`nmaximized=0`r`nsidebar=190`r`nlinenumbers=1`r`nfont=Segoe UI`r`nsize=11.5`r`nlast=" +
  $oldAlpha + "`r`ncaret=5|" + $oldAlpha + "`r`ncaret=6|" + $oldBeta + "`r`n"
[System.IO.File]::WriteAllText($oldCfgPath, $cfgText, (New-Object System.Text.UTF8Encoding($false)))

$p = Start-App $up
Assert ($p.MainWindowTitle -eq "rNotes - Alpha") ("the last note reopens after the layout moves ('" + $p.MainWindowTitle + "')")
Assert (Test-Path $newAlpha) "notes move out of rNotes\notes to notes beside the exe"
Assert (Test-Path $newBeta) "every note is moved out of rNotes\notes"
Assert (Test-Path (Join-Path $up "notes\Old.md")) "notes already beside the exe are kept and merged with"
Assert ((Test-Path (Join-Path $up "exports\Old.html")) -and (Test-Path (Join-Path $up "exports\Beside.html"))) "rNotes\exports moves beside the exe and merges with what is there"
Assert (Test-Path (Join-Path $up "libs\webview2\old-profile.txt")) "the old browser profile moves into libs\webview2"
Assert (Test-Path (Join-Path $up "libs\editor\index.html")) "the shipped editor stays in libs\editor"
Assert (-not ((Get-Content -Raw -LiteralPath (Join-Path $up "libs\editor\index.html")).Contains("old editor"))) "the old editor copy is dropped, not kept over the shipped files"
Assert (-not (Test-Path (Join-Path $up "libs\editor\.version"))) "the old extraction marker is dropped"
Assert (-not (Test-Path (Join-Path $up "libs\dlls\old-marker.txt"))) "the old rNotes\lib\dlls copy is dropped, not merged"
Assert (-not (Test-Path (Join-Path $up "editor"))) "an old editor cache beside the exe is dropped"
Assert (-not (Test-Path (Join-Path $up "rNotes"))) "the old rNotes folder is gone after the migration"
Assert (Test-Path $cfgPath) "the settings file moves to libs\cfg\rnotes.cfg"
$cfg = Get-Content -Raw -LiteralPath $cfgPath
Assert ($cfg -match ("(?m)^last=" + [regex]::Escape($newAlpha) + "\r?$")) "last= follows the notes folder to notes\Alpha.md"
Assert ($cfg -match ("(?m)^caret=5\|" + [regex]::Escape($newAlpha) + "\r?$")) "the open note's caret follows the notes folder"
Assert ($cfg -match ("(?m)^caret=6\|" + [regex]::Escape($newBeta) + "\r?$")) "another note's caret follows the notes folder"
Assert ($cfg -notmatch [regex]::Escape((Join-Path $up "rNotes\notes"))) "no settings path is left pointing into rNotes\notes"
Stop-App $p

Write-Output ("fails=" + $script:fails)
exit $script:fails
