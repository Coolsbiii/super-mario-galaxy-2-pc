# Super Mario Galaxy 2 on PC — one-step setup for Windows.
#
# Takes your own dump folder (a folder holding exefs/ and romfs/ of update 1.3.1, or the two folders themselves),
# downloads Galaxy Recomp's own installer from Lucas-blip-png/smg2-pc-recomp (the upstream project this fork follows,
# built by its author), runs it on your folder, writes the galaxy.ini defaults below and a Play.bat beside the game.
#
# Usage:  Set-Up.bat [dump folder] [install folder]
#         Late-bound so Windows PowerShell 5.1 and PowerShell 7 both run it; no admin rights; no registry writes.
param(
    [string]$Dump = "",
    [string]$Dest = ""
)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$tools = Join-Path $here "tools"
$release = Join-Path $tools "galaxy-release"
# Pinned upstream release; the release's manifest name is what the repo publishes (tools/make_release.py).
$upstream = "https://github.com/Lucas-blip-png/smg2-pc-recomp/releases/latest/download/Galaxy-Setup-0.1.4%2B7c2caa8f-windows-x64.zip"

function Ask($prompt, $default) {
    $answer = Read-Host "$prompt [$default]"
    if ([string]::IsNullOrWhiteSpace($answer)) { return $default }
    return $answer.Trim('"')
}

if (-not $Dump) { $Dump = Ask "Dump folder (holding exefs\ and romfs\)" "C:\Games\Galaxy2\dump" }
if (-not $Dest) { $Dest = Ask "Install folder" (Join-Path $here "game") }

# The dump can be the folder holding exefs/ and romfs/, or the two folders in their own parent.
$exefs = Join-Path $Dump "exefs"
$romfs = Join-Path $Dump "romfs"
if (-not (Test-Path (Join-Path $exefs "main.npdm"))) { throw "No exefs\main.npdm under $Dump - point at the folder holding exefs\ and romfs\." }
if (-not (Test-Path $romfs)) { throw "No romfs\ under $Dump." }

New-Item -ItemType Directory -Force $tools | Out-Null
if (-not (Test-Path (Join-Path $release "installer\__main__.py"))) {
    $zip = Join-Path $tools "Galaxy-Setup.zip"
    if (-not (Test-Path $zip)) {
        Write-Host "Downloading Galaxy Recomp's installer (about 120 MB)..."
        $ProgressPreference = "SilentlyContinue"
        Invoke-WebRequest -Uri $upstream -OutFile $zip -UseBasicParsing
    }
    Write-Host "Unpacking..."
    if (Test-Path $release) { Remove-Item -Recurse -Force $release }
    Expand-Archive -Path $zip -DestinationPath $release -Force
    # The zip's one top folder, if it has one, is the release folder itself.
    $inner = Get-ChildItem $release -Directory | Select-Object -First 1
    if ($inner -and -not (Test-Path (Join-Path $release "installer")) -and (Test-Path (Join-Path $inner.FullName "installer"))) {
        Get-ChildItem $inner.FullName | Move-Item -Destination $release
        Remove-Item -Recurse -Force $inner.FullName
    }
}
$python = Join-Path $release "python\python.exe"
if (-not (Test-Path $python)) { throw "The unpacked installer has no python\python.exe under $release." }

$jobs = [Math]::Max(2, [Environment]::ProcessorCount - 2)
Write-Host "Building the game from $Dump into $Dest (about two minutes, $jobs jobs)..."
Push-Location $release
try {
    & $python -m installer --exefs $exefs --romfs $romfs --dest $Dest --jobs $jobs --renhdrum on
    if ($LASTEXITCODE -ne 0) { throw "The installer stopped with exit code $LASTEXITCODE." }
} finally {
    Pop-Location
}

# galaxy.ini defaults for this card (RX 7900 GRE): only keys the file lacks are added, so a re-run keeps your edits.
$ini = Join-Path $Dest "galaxy.ini"
$lines = @(
    "# --- Galaxy 2 PC (this setup): the keys below are the ones worth setting on a desktop AMD card.",
    "window_mode = borderless",
    "window_size = 1920x1080",
    "assume_focus = 1",
    "pad_layout = auto",
    "mouse_sens = 1.0",
    "stick_deadzone = 8",
    "trigger_threshold = 50",
    "renhdrum = auto"
)
$have = if (Test-Path $ini) { Get-Content $ini -Raw } else { "" }
$add = @()
foreach ($line in $lines) {
    if ($line.StartsWith("#")) { continue }
    $key = ($line -split "=")[0].Trim()
    if ($have -notmatch "(?m)^\s*$([regex]::Escape($key))\s*=") { $add += $line }
}
if ($add.Count -gt 0) {
    $text = $have.TrimEnd() + "`r`n`r`n" + $lines[0] + "`r`n" + ($add -join "`r`n") + "`r`n"
    Set-Content -Path $ini -Value $text -Encoding ASCII
    Write-Host "galaxy.ini: added $($add.Count) setting(s)"
}

$play = Join-Path $Dest "Play.bat"
Set-Content -Path $play -Encoding ASCII -Value @"
@echo off
cd /d "%~dp0"
start "" "galaxy.exe"
"@
Write-Host ""
Write-Host "Done. Play with $play (or run galaxy.exe in $Dest)."
Write-Host "F1 opens the settings menu; the log is in $Dest\logs\galaxy.log."
