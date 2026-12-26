param(
  [Parameter(Mandatory=$true)][string]$SourceDir,
  [Parameter(Mandatory=$true)][string]$DestinationDir,
  [Parameter(Mandatory=$true)][string]$Version,
  [string]$FolderName = "rNotes"
)

# Writes the portable folder into a release zip in the project root:
# rNotes-<version>.zip holds one top-level rNotes\ folder with rNotes.exe, its
# config and rNotes\lib beside it. Any older rNotes-*.zip in the root is removed
# first, so the root always holds the zip of the build just made.

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$source = (Resolve-Path -LiteralPath $SourceDir).Path.TrimEnd('\', '/')
$destinationDir = (Resolve-Path -LiteralPath $DestinationDir).Path
$zipPath = Join-Path $destinationDir ("rNotes-" + $Version + ".zip")

foreach ($old in @(Get-ChildItem -LiteralPath $destinationDir -Filter "rNotes-*.zip" -File)) {
  Remove-Item -LiteralPath $old.FullName -Force
}
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }

$files = @(Get-ChildItem -LiteralPath $source -Recurse -File | Sort-Object FullName)
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
  foreach ($file in $files) {
    $relative = $file.FullName.Substring($source.Length + 1).Replace('\', '/')
    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
      $zip, $file.FullName, ($FolderName + "/" + $relative), [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
  }
} finally {
  $zip.Dispose()
}

$size = [math]::Round((Get-Item -LiteralPath $zipPath).Length / 1MB, 1)
Write-Output ("release zip: " + $zipPath + " (" + $files.Count + " files, " + $size + " MB)")
