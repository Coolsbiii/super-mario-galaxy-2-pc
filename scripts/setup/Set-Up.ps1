# Super Mario Galaxy 2 on PC — one-step setup for Windows.
#
# Drag your dump folder onto Set-Up.bat (or just double-click it: the setup looks for the dump next to itself, in
# Downloads and on the Desktop). It downloads Galaxy Recomp's own installer from Lucas-blip-png/smg2-pc-recomp, runs
# it on your dump, writes the galaxy.ini defaults below and a Play.bat beside the game. No admin rights, no registry.
param(
    [string]$Dump = "",
    [string]$Dest = ""
)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$tools = Join-Path $here "tools"
$release = Join-Path $tools "galaxy-release"
# Pinned upstream release (tools/make_release.py names it).
$upstream = "https://github.com/Lucas-blip-png/smg2-pc-recomp/releases/latest/download/Galaxy-Setup-0.1.4%2B7c2caa8f-windows-x64.zip"

function Say($text, $color = "Gray") { Write-Host $text -ForegroundColor $color }
function Ask($prompt, $default) {
    $answer = Read-Host "$prompt [$default]"
    if ([string]::IsNullOrWhiteSpace($answer)) { return $default }
    return $answer.Trim().Trim('"').Trim("'")
}

# A dump folder is anything that holds exefs\main.npdm and a romfs folder (or the exefs/romfs folders themselves).
function Test-Dump($path) {
    if (-not $path) { return $false }
    $p = $path.Trim().Trim('"')
    return (Test-Path (Join-Path $p "exefs\main.npdm")) -and (Test-Path (Join-Path $p "romfs"))
}

function Find-Dump {
    # Nearest places first, each one level deep: the script's folder, Downloads, Desktop, C:\Games.
    foreach ($root in @($here, (Join-Path $env:USERPROFILE "Downloads"), (Join-Path $env:USERPROFILE "Desktop"), "C:\Games")) {
        if (-not (Test-Path $root)) { continue }
        if (Test-Dump $root) { return (Resolve-Path $root).Path }
        foreach ($dir in Get-ChildItem $root -Directory -ErrorAction SilentlyContinue) {
            if (Test-Dump $dir.FullName) { return $dir.FullName }
        }
        foreach ($dir in Get-ChildItem $root -Directory -ErrorAction SilentlyContinue) {
            foreach ($sub in Get-ChildItem $dir.FullName -Directory -ErrorAction SilentlyContinue) {
                if (Test-Dump $sub.FullName) { return $sub.FullName }
            }
        }
    }
    return ""
}

Say ""
Say "  Super Mario Galaxy 2 on PC - setup" "Cyan"
Say "  -----------------------------------" "Cyan"
Say ""

if (-not $Dump) {
    $found = Find-Dump
    if ($found) {
        Say "  Found your dump: $found" "Green"
        $answer = Ask "  Use this dump folder? (Enter = yes, or paste another folder)" $found
        $Dump = $answer
    } else {
        Say "  Point me at your dump: the folder that holds exefs\ and romfs\ (update 1.3.1)." "Yellow"
        Say "  Tip: you can also drag that folder onto Set-Up.bat." "Yellow"
        $Dump = Ask "  Dump folder" "C:\Games\Galaxy2\dump"
    }
}
if (-not $Dest) {
    $Dest = Ask "  Where to install the game" (Join-Path $here "game")
}

if (-not (Test-Dump $Dump)) {
    Say ""
    Say "  That folder has no exefs\main.npdm + romfs\ in it:" "Red"
    Say "    $Dump" "Red"
    Say "  Point at the folder that holds them (or at their parent)." "Red"
    Read-Host "  Press Enter to close"
    exit 1
}
$exefs = Join-Path $Dump "exefs"
$romfs = Join-Path $Dump "romfs"
Say ""
Say "  Dump:    $Dump" "Green"
Say "  Install: $Dest" "Green"
Say ""

New-Item -ItemType Directory -Force $tools | Out-Null
if (-not (Test-Path (Join-Path $release "installer\__main__.py"))) {
    $zip = Join-Path $tools "Galaxy-Setup.zip"
    if (-not (Test-Path $zip)) {
        Say "  Step 1/3  Downloading Galaxy Recomp's installer (about 120 MB)..." "Cyan"
        $ProgressPreference = "SilentlyContinue"
        try {
            Invoke-WebRequest -Uri $upstream -OutFile $zip -UseBasicParsing
        } catch {
            Say "  The download failed: $($_.Exception.Message)" "Red"
            Say "  Check the internet connection and run Set-Up.bat again." "Red"
            Read-Host "  Press Enter to close"
            exit 1
        }
    }
    Say "  Step 2/3  Unpacking the installer..." "Cyan"
    if (Test-Path $release) { Remove-Item -Recurse -Force $release }
    Expand-Archive -Path $zip -DestinationPath $release -Force
    $inner = Get-ChildItem $release -Directory | Select-Object -First 1
    if ($inner -and -not (Test-Path (Join-Path $release "installer")) -and (Test-Path (Join-Path $inner.FullName "installer"))) {
        Get-ChildItem $inner.FullName | Move-Item -Destination $release
        Remove-Item -Recurse -Force $inner.FullName
    }
}
$python = Join-Path $release "python\python.exe"
if (-not (Test-Path $python)) {
    Say "  The unpacked installer is incomplete (no python\python.exe). Delete the tools folder and run Set-Up.bat again." "Red"
    Read-Host "  Press Enter to close"
    exit 1
}

$jobs = [Math]::Max(2, [Environment]::ProcessorCount - 2)
Say "  Step 3/3  Building the game from your dump (about two to five minutes, $jobs jobs)..." "Cyan"
Say "            The list below is the installer's own progress." "DarkGray"
Push-Location $release
try {
    & $python -m installer --exefs $exefs --romfs $romfs --dest $Dest --jobs $jobs --renhdrum on
    if ($LASTEXITCODE -ne 0) {
        Say ""
        Say "  The installer stopped (exit code $LASTEXITCODE). Usually a dump of another version than 1.3.1, or the" "Red"
        Say "  folder ran out of space (about 5 GB free is needed)." "Red"
        Read-Host "  Press Enter to close"
        exit $LASTEXITCODE
    }
} finally {
    Pop-Location
}

# galaxy.ini defaults for a desktop AMD card: only the keys the file lacks are added, so a re-run keeps your edits.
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
}

$play = Join-Path $Dest "Play.bat"
Set-Content -Path $play -Encoding ASCII -Value "@echo off`r`ncd /d `"%~dp0`"`r`nstart `"`" `"galaxy.exe`"`r`n"

Say ""
Say "  Done. Play with Play.bat in $Dest" "Green"
Say "  Controls: WASD move, mouse camera, E jump, left mouse spin, F ground pound, R pointer, F1 settings." "Gray"
Say "  The log is $Dest\logs\galaxy.log if anything looks wrong." "Gray"
Say ""
