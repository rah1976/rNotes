# Shared waits for the rNotes harnesses.
#
# A test that sleeps for a guess is either too slow (when the app is quick) or
# flaky (when it is not). Every helper here waits for the exact effect the test
# is about to assert, and never longer than the fixed sleep it replaces, so a
# slow machine still gets the full allowance and a fast one moves on at once.
#
# Dot-source from a harness:
#   . (Join-Path $PSScriptRoot "waits.ps1")

if (-not ("HNat" -as [type])) {
  Add-Type @"
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
public class HNat {
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);

  /// <summary>True once the process that owns the window has drained its input queue.</summary>
  public static bool InputIdle(IntPtr hwnd, int ms) {
    uint pid;
    GetWindowThreadProcessId(hwnd, out pid);
    if (pid == 0) { return false; }
    try {
      using (Process p = Process.GetProcessById((int)pid)) {
        return p.WaitForInputIdle(ms);
      }
    } catch { return false; }
  }
}
"@
}

# Poll a condition until it is true or the allowance runs out. The condition is
# evaluated once more at the deadline, so the result is the final state.
function Wait-Until {
  param([scriptblock]$Condition, [int]$Milliseconds = 1500, [int]$Poll = 25)
  $deadline = (Get-Date).AddMilliseconds($Milliseconds)
  while ($true) {
    if (& $Condition) { return $true }
    if ((Get-Date) -ge $deadline) { return $false }
    Start-Sleep -Milliseconds $Poll
  }
}

# True once the app has handled the input it was just given. Falls back to a
# short sleep if the window has no process yet (a window that is closing).
function Wait-InputIdle {
  param([IntPtr]$Window, [int]$Milliseconds = 400)
  if (-not [HNat]::InputIdle($Window, $Milliseconds)) { Start-Sleep -Milliseconds 60 }
}

# A settings window that is opening: the caller supplies its own window finder.
function Wait-Window {
  param([scriptblock]$Find, [int]$Milliseconds = 3000, [int]$Poll = 25)
  $deadline = (Get-Date).AddMilliseconds($Milliseconds)
  while ($true) {
    $found = & $Find
    if ($found -ne [IntPtr]::Zero) { return $found }
    if ((Get-Date) -ge $deadline) { return [IntPtr]::Zero }
    Start-Sleep -Milliseconds $Poll
  }
}

# A window that is closing hides rather than dying, so ask about visibility.
function Wait-NoWindow {
  param([IntPtr]$Window, [int]$Milliseconds = 3000, [int]$Poll = 20)
  Wait-Until { -not [HNat]::IsWindowVisible($Window) } $Milliseconds $Poll | Out-Null
}

# Wait for one key of a settings file to reach a value (or to leave it).
function Wait-Cfg {
  param([string]$Path, [string]$Key, [string]$Value, [int]$Milliseconds = 1500, [switch]$Not)
  $test = {
    $text = Get-Content -Raw -LiteralPath $Path -ErrorAction SilentlyContinue
    if (-not $text) { return $false }
    $line = ([regex]::Match($text, "(?m)^" + [regex]::Escape($Key) + "=(.*)$")).Groups[1].Value.Trim()
    if ($Not) { return ($line -ne $Value -and $line -ne "") }
    return ($line -eq $Value)
  }
  return (Wait-Until $test $Milliseconds 25)
}

function Get-CfgValue {
  param([string]$Path, [string]$Key)
  $text = Get-Content -Raw -LiteralPath $Path -ErrorAction SilentlyContinue
  if (-not $text) { return "" }
  return ([regex]::Match($text, "(?m)^" + [regex]::Escape($Key) + "=(.*)$")).Groups[1].Value.Trim()
}

# Wait for a save to reach the disk. A save creates, renames or rewrites a file,
# so a notes folder whose signature has stopped changing has finished writing.
function Wait-SaveSettled {
  param([string]$Folder, [int]$Milliseconds = 1500, [int]$Poll = 25)
  $last = ""
  $stable = 0
  $deadline = (Get-Date).AddMilliseconds($Milliseconds)
  while ((Get-Date) -lt $deadline) {
    $sig = (@(Get-ChildItem $Folder -Filter *.md -ErrorAction SilentlyContinue |
              Sort-Object Name |
              ForEach-Object { $_.Name + "|" + $_.Length + "|" + $_.LastWriteTimeUtc.Ticks }) -join ";")
    if ($sig -eq $last) { $stable++ } else { $stable = 0; $last = $sig }
    if ($stable -ge 2) { return $true }
    Start-Sleep -Milliseconds $Poll
  }
  return $false
}

# Ctrl+S, then wait for the folder to settle.
function Save-Note {
  param([string]$Folder, [int]$Milliseconds = 1500)
  [System.Windows.Forms.SendKeys]::SendWait("^s")
  Wait-SaveSettled $Folder $Milliseconds
}
