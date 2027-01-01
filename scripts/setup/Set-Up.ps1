# Super Mario Galaxy 2 on PC — one-window setup for Windows.
#
# A window: your dump folder (found for you, or dragged onto Set-Up.bat, or picked with Browse), an install folder,
# one red button, a checklist that ticks itself, a progress bar and the installer's own output. It downloads Galaxy
# Recomp's own installer from Lucas-blip-png/smg2-pc-recomp, runs it on your dump, writes the galaxy.ini defaults and
# a Play.bat beside the game, then offers Play now. No admin rights, no registry.
param(
    [string]$Dump = "",
    [string]$Dest = ""
)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$tools = Join-Path $here "tools"
$release = Join-Path $tools "galaxy-release"
$upstream = "https://github.com/Lucas-blip-png/smg2-pc-recomp/releases/latest/download/Galaxy-Setup-0.1.4%2B7c2caa8f-windows-x64.zip"

function Test-Dump($path) {
    if (-not $path) { return $false }
    $p = $path.Trim().Trim('"')
    return (Test-Path (Join-Path $p "exefs\main.npdm")) -and (Test-Path (Join-Path $p "romfs"))
}

function Find-Dump {
    foreach ($root in @($here, (Join-Path $env:USERPROFILE "Downloads"), (Join-Path $env:USERPROFILE "Desktop"), "C:\Games")) {
        if (-not (Test-Path $root)) { continue }
        if (Test-Dump $root) { return (Resolve-Path $root).Path }
        foreach ($dir in Get-ChildItem $root -Directory -ErrorAction SilentlyContinue) {
            if (Test-Dump $dir.FullName) { return $dir.FullName }
            foreach ($sub in Get-ChildItem $dir.FullName -Directory -ErrorAction SilentlyContinue) {
                if (Test-Dump $sub.FullName) { return $sub.FullName }
            }
        }
    }
    return ""
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$ink = [System.Drawing.Color]::FromArgb(18, 20, 28)
$panel = [System.Drawing.Color]::FromArgb(30, 34, 46)
$paper = [System.Drawing.Color]::FromArgb(240, 242, 248)
$muted = [System.Drawing.Color]::FromArgb(160, 168, 184)
$accent = [System.Drawing.Color]::FromArgb(226, 42, 52)
$good = [System.Drawing.Color]::FromArgb(90, 205, 130)

$form = New-Object System.Windows.Forms.Form
$form.Text = "Super Mario Galaxy 2 - Setup"
$form.ClientSize = New-Object System.Drawing.Size(620, 500)
$form.StartPosition = "CenterScreen"
$form.BackColor = $ink
$form.ForeColor = $paper
$form.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false

function Add-Label($text, $x, $y, $w, $h, $size, $color = $paper, $bold = $false) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text
    $l.Location = New-Object System.Drawing.Point($x, $y)
    $l.Size = New-Object System.Drawing.Size($w, $h)
    $style = if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    $l.Font = New-Object System.Drawing.Font("Segoe UI", $size, $style)
    $l.ForeColor = $color
    $form.Controls.Add($l)
    return $l
}

# Header band
$head = New-Object System.Windows.Forms.Panel
$head.Location = New-Object System.Drawing.Point(0, 0)
$head.Size = New-Object System.Drawing.Size(620, 74)
$head.BackColor = $panel
$form.Controls.Add($head)
$title = New-Object System.Windows.Forms.Label
$title.Text = "Super Mario Galaxy 2"
$title.Location = New-Object System.Drawing.Point(24, 12)
$title.Size = New-Object System.Drawing.Size(560, 30)
$title.Font = New-Object System.Drawing.Font("Segoe UI", 18, [System.Drawing.FontStyle]::Bold)
$title.ForeColor = $paper
$head.Controls.Add($title)
$sub = New-Object System.Windows.Forms.Label
$sub.Text = "Set it up on this PC from your own dump of the game (update 1.3.1)"
$sub.Location = New-Object System.Drawing.Point(26, 46)
$sub.Size = New-Object System.Drawing.Size(560, 20)
$sub.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$sub.ForeColor = $muted
$head.Controls.Add($sub)

function Add-Field($caption, $y, $value, $browseText) {
    [void](Add-Label $caption 24 $y 300 18 9 $muted)
    $box = New-Object System.Windows.Forms.TextBox
    $box.Location = New-Object System.Drawing.Point(24, ($y + 20))
    $box.Size = New-Object System.Drawing.Size(462, 28)
    $box.BackColor = [System.Drawing.Color]::FromArgb(36, 40, 52)
    $box.ForeColor = $paper
    $box.BorderStyle = "FixedSingle"
    $box.Text = $value
    $form.Controls.Add($box)
    $btn = New-Object System.Windows.Forms.Button
    $btn.Text = $browseText
    $btn.Location = New-Object System.Drawing.Point(494, ($y + 19))
    $btn.Size = New-Object System.Drawing.Size(102, 30)
    $btn.FlatStyle = "Flat"
    $btn.BackColor = $panel
    $btn.ForeColor = $paper
    $form.Controls.Add($btn)
    return @{ box = $box; btn = $btn }
}

if (-not $Dump) { $Dump = Find-Dump }
$fDump = Add-Field "Your dump folder (holds exefs\ and romfs\)" 88 $Dump "Browse..."
$fDest = Add-Field "Where to install the game (about 5 GB free)" 152 ""
if (-not $Dest) { $Dest = Join-Path $here "game" }
$fDest.box.Text = $Dest

$dumpState = Add-Label "Pick the folder that holds exefs\ and romfs\." 24 206 570 18 8 $muted

$fDump.btn.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Pick the folder that holds exefs\ and romfs\ (or their parent)"
    if ($fDump.box.Text -and (Test-Path $fDump.box.Text)) { $dlg.SelectedPath = $fDump.box.Text }
    if ($dlg.ShowDialog() -eq "OK") { $fDump.box.Text = $dlg.SelectedPath }
})
$fDest.btn.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Pick where to install the game"
    if ($fDest.box.Text -and (Test-Path $fDest.box.Text)) { $dlg.SelectedPath = $fDest.box.Text }
    if ($dlg.ShowDialog() -eq "OK") { $fDest.box.Text = $dlg.SelectedPath }
})

function Update-DumpState {
    if (Test-Dump $fDump.box.Text) {
        $dumpState.Text = "Dump looks right (exefs\main.npdm and romfs\ found)."
        $dumpState.ForeColor = $good
    } else {
        $dumpState.Text = "Pick the folder that holds exefs\ and romfs\ (or drag that folder onto Set-Up.bat)."
        $dumpState.ForeColor = $muted
    }
}
$fDump.box.Add_TextChanged({ Update-DumpState })
Update-DumpState

# Checklist, progress bar, log
$step1 = Add-Label "[ ]  1  Download the installer" 40 236 540 20 10 $muted
$step2 = Add-Label "[ ]  2  Unpack it" 40 258 540 20 10 $muted
$step3 = Add-Label "[ ]  3  Build the game from your dump (2 to 5 minutes)" 40 280 540 20 10 $muted
$step4 = Add-Label "[ ]  4  Write settings and Play.bat" 40 302 540 20 10 $muted
$bar = New-Object System.Windows.Forms.ProgressBar
$bar.Location = New-Object System.Drawing.Point(24, 332)
$bar.Size = New-Object System.Drawing.Size(572, 16)
$bar.Style = "Continuous"
$form.Controls.Add($bar)
$log = New-Object System.Windows.Forms.TextBox
$log.Location = New-Object System.Drawing.Point(24, 356)
$log.Size = New-Object System.Drawing.Size(572, 78)
$log.Multiline = $true
$log.ReadOnly = $true
$log.ScrollBars = "Vertical"
$log.BackColor = [System.Drawing.Color]::FromArgb(12, 14, 20)
$log.ForeColor = [System.Drawing.Color]::FromArgb(190, 196, 210)
$log.Font = New-Object System.Drawing.Font("Consolas", 8)
$form.Controls.Add($log)

$go = New-Object System.Windows.Forms.Button
$go.Text = "Install and play"
$go.Location = New-Object System.Drawing.Point(24, 446)
$go.Size = New-Object System.Drawing.Size(240, 40)
$go.BackColor = $accent
$go.ForeColor = [System.Drawing.Color]::White
$go.FlatStyle = "Flat"
$go.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($go)
$open = New-Object System.Windows.Forms.Button
$open.Text = "Open install folder"
$open.Location = New-Object System.Drawing.Point(276, 446)
$open.Size = New-Object System.Drawing.Size(160, 40)
$open.FlatStyle = "Flat"
$open.BackColor = $panel
$open.ForeColor = $paper
$open.Enabled = $false
$open.Add_Click({ Start-Process $fDest.box.Text.Trim().Trim('"') })
$form.Controls.Add($open)
$quit = New-Object System.Windows.Forms.Button
$quit.Text = "Quit"
$quit.Location = New-Object System.Drawing.Point(498, 446)
$quit.Size = New-Object System.Drawing.Size(98, 40)
$quit.FlatStyle = "Flat"
$quit.BackColor = $panel
$quit.ForeColor = $paper
$quit.Add_Click({ $form.Close() })
$form.Controls.Add($quit)

function Say($text, $percent) {
    if ($null -ne $percent) { $bar.Value = [Math]::Max(0, [Math]::Min(100, [int]$percent)) }
    $log.AppendText("$text`r`n")
    $log.SelectionStart = $log.Text.Length
    $log.ScrollToCaret()
    $form.Refresh()
}
function Tick($label, $text, $percent) {
    $label.Text = "[x]  $text"
    $label.ForeColor = $good
    $bar.Value = $percent
    $form.Refresh()
}

$go.Add_Click({
    $go.Enabled = $false
    try {
        $dump = $fDump.box.Text.Trim().Trim('"')
        $dest = $fDest.box.Text.Trim().Trim('"')
        if (-not (Test-Dump $dump)) { throw "That folder has no exefs\main.npdm + romfs\ in it: $dump" }
        Say "Dump: $dump" 2
        Say "Install: $dest" 3
        New-Item -ItemType Directory -Force $tools | Out-Null
        $zip = Join-Path $tools "Galaxy-Setup.zip"
        if (-not (Test-Path (Join-Path $release "installer\__main__.py"))) {
            if (-not (Test-Path $zip)) {
                Say "Downloading the installer (about 120 MB)..." 6
                $ProgressPreference = "SilentlyContinue"
                Invoke-WebRequest -Uri $upstream -OutFile $zip -UseBasicParsing
            }
            Tick $step1 "1  Download the installer" 24
            Say "Unpacking the installer..." 30
            if (Test-Path $release) { Remove-Item -Recurse -Force $release }
            Expand-Archive -Path $zip -DestinationPath $release -Force
            $inner = Get-ChildItem $release -Directory | Select-Object -First 1
            if ($inner -and -not (Test-Path (Join-Path $release "installer")) -and (Test-Path (Join-Path $inner.FullName "installer"))) {
                Get-ChildItem $inner.FullName | Move-Item -Destination $release
                Remove-Item -Recurse -Force $inner.FullName
            }
            Tick $step2 "2  Unpack it" 36
        } else {
            Tick $step1 "1  Download the installer" 24
            Tick $step2 "2  Unpack it" 36
        }
        $python = Join-Path $release "python\python.exe"
        if (-not (Test-Path $python)) { throw "The unpacked installer has no python\python.exe - delete the tools folder and press the button again." }
        $jobs = [Math]::Max(2, [Environment]::ProcessorCount - 2)
        Say "Building the game from your dump ($jobs jobs)..." 42
        Push-Location $release
        try {
            & $python -m installer --exefs (Join-Path $dump "exefs") --romfs (Join-Path $dump "romfs") --dest $dest --jobs $jobs --renhdrum on 2>&1 |
                ForEach-Object { $log.AppendText("  $_`r`n"); $log.SelectionStart = $log.Text.Length; $log.ScrollToCaret(); $form.Refresh() }
            if ($LASTEXITCODE -ne 0) { throw "The installer stopped (exit code $LASTEXITCODE). A dump of another version than 1.3.1, or under 5 GB free on that disk." }
        } finally {
            Pop-Location
        }
        Tick $step3 "3  Build the game from your dump" 90
        $ini = Join-Path $dest "galaxy.ini"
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
            Set-Content -Path $ini -Value ($have.TrimEnd() + "`r`n`r`n" + $lines[0] + "`r`n" + ($add -join "`r`n") + "`r`n") -Encoding ASCII
        }
        Set-Content -Path (Join-Path $dest "Play.bat") -Encoding ASCII -Value "@echo off`r`ncd /d `"%~dp0`"`r`nstart `"`" `"galaxy.exe`"`r`n"
        Tick $step4 "4  Write settings and Play.bat" 100
        Say "Ready. WASD move, mouse camera, E jump, left mouse spin, F ground pound, R pointer, F1 settings." 100
        $go.Text = "Play now"
        $go.Enabled = $true
        $open.Enabled = $true
        $go.Add_Click({ Start-Process (Join-Path $fDest.box.Text.Trim().Trim('"') "galaxy.exe") })
    } catch {
        Say "Stopped: $($_.Exception.Message)" $null
        $go.Enabled = $true
    }
})

[void]$form.ShowDialog()
