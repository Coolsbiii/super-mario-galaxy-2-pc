# Super Mario Galaxy 2 on PC — one-window setup for Windows.
#
# A small window: drop or pick your dump folder, press Install and play, watch it work. It downloads Galaxy Recomp's
# own installer from Lucas-blip-png/smg2-pc-recomp, runs it on your dump, writes the galaxy.ini defaults below and a
# Play.bat beside the game, then starts it. No admin rights, no registry. Pass -Dump/-Dest to skip the picking.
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
$ink = [System.Drawing.Color]::FromArgb(24, 26, 34)
$paper = [System.Drawing.Color]::FromArgb(240, 242, 248)
$accent = [System.Drawing.Color]::FromArgb(226, 42, 52)

$form = New-Object System.Windows.Forms.Form
$form.Text = "Super Mario Galaxy 2 - Setup"
$form.ClientSize = New-Object System.Drawing.Size(600, 400)
$form.StartPosition = "CenterScreen"
$form.BackColor = $ink
$form.ForeColor = $paper
$form.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false

function Add-Label($text, $y, $size, $color = $paper) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text
    $l.Location = New-Object System.Drawing.Point(24, $y)
    $l.Size = New-Object System.Drawing.Size(552, 24)
    $l.Font = New-Object System.Drawing.Font("Segoe UI", $size)
    $l.ForeColor = $color
    $form.Controls.Add($l)
    return $l
}

Add-Label "Super Mario Galaxy 2 on PC" 16 16
Add-Label "Point at your own dump of the game (update 1.3.1), then press the button." 48 9 ([System.Drawing.Color]::FromArgb(170, 176, 190))

$dumpBox = New-Object System.Windows.Forms.TextBox
$dumpBox.Location = New-Object System.Drawing.Point(24, 88)
$dumpBox.Size = New-Object System.Drawing.Size(450, 28)
$dumpBox.BackColor = [System.Drawing.Color]::FromArgb(36, 40, 52)
$dumpBox.ForeColor = $paper
$dumpBox.BorderStyle = "FixedSingle"
if (-not $Dump) { $Dump = Find-Dump }
$dumpBox.Text = $Dump
$form.Controls.Add($dumpBox)

$browseDump = New-Object System.Windows.Forms.Button
$browseDump.Text = "Browse..."
$browseDump.Location = New-Object System.Drawing.Point(482, 87)
$browseDump.Size = New-Object System.Drawing.Size(94, 30)
$browseDump.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Pick the folder that holds exefs\ and romfs\ (or their parent)"
    if ($dumpBox.Text -and (Test-Path $dumpBox.Text)) { $dlg.SelectedPath = $dumpBox.Text }
    if ($dlg.ShowDialog() -eq "OK") { $dumpBox.Text = $dlg.SelectedPath }
})
$form.Controls.Add($browseDump)

Add-Label "Install folder" 126 9 ([System.Drawing.Color]::FromArgb(170, 176, 190))
$destBox = New-Object System.Windows.Forms.TextBox
$destBox.Location = New-Object System.Drawing.Point(24, 150)
$destBox.Size = New-Object System.Drawing.Size(450, 28)
$destBox.BackColor = [System.Drawing.Color]::FromArgb(36, 40, 52)
$destBox.ForeColor = $paper
$destBox.BorderStyle = "FixedSingle"
if (-not $Dest) { $Dest = Join-Path $here "game" }
$destBox.Text = $Dest
$form.Controls.Add($destBox)

$browseDest = New-Object System.Windows.Forms.Button
$browseDest.Text = "Browse..."
$browseDest.Location = New-Object System.Drawing.Point(482, 149)
$browseDest.Size = New-Object System.Drawing.Size(94, 30)
$browseDest.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Pick where to install the game (about 5 GB free)"
    if ($destBox.Text -and (Test-Path $destBox.Text)) { $dlg.SelectedPath = $destBox.Text }
    if ($dlg.ShowDialog() -eq "OK") { $destBox.Text = $dlg.SelectedPath }
})
$form.Controls.Add($browseDest)

$status = Add-Label "Ready." 196 10 ([System.Drawing.Color]::FromArgb(200, 205, 215))
$bar = New-Object System.Windows.Forms.ProgressBar
$bar.Location = New-Object System.Drawing.Point(24, 224)
$bar.Size = New-Object System.Drawing.Size(552, 16)
$bar.Style = "Continuous"
$form.Controls.Add($bar)

$log = New-Object System.Windows.Forms.TextBox
$log.Location = New-Object System.Drawing.Point(24, 250)
$log.Size = New-Object System.Drawing.Size(552, 80)
$log.Multiline = $true
$log.ReadOnly = $true
$log.ScrollBars = "Vertical"
$log.BackColor = [System.Drawing.Color]::FromArgb(14, 16, 22)
$log.ForeColor = [System.Drawing.Color]::FromArgb(190, 196, 210)
$log.Font = New-Object System.Drawing.Font("Consolas", 8)
$form.Controls.Add($log)

$go = New-Object System.Windows.Forms.Button
$go.Text = "Install and play"
$go.Location = New-Object System.Drawing.Point(24, 346)
$go.Size = New-Object System.Drawing.Size(200, 38)
$go.BackColor = $accent
$go.ForeColor = [System.Drawing.Color]::White
$go.FlatStyle = "Flat"
$go.Font = New-Object System.Drawing.Font("Segoe UI", 11, [System.Drawing.FontStyle]::Bold)
$form.Controls.Add($go)

$quit = New-Object System.Windows.Forms.Button
$quit.Text = "Quit"
$quit.Location = New-Object System.Drawing.Point(476, 346)
$quit.Size = New-Object System.Drawing.Size(100, 38)
$quit.FlatStyle = "Flat"
$quit.Add_Click({ $form.Close() })
$form.Controls.Add($quit)

function Say($text, $percent) {
    $status.Text = $text
    if ($null -ne $percent) { $bar.Value = [Math]::Max(0, [Math]::Min(100, [int]$percent)) }
    $l = $script:log
    $l.AppendText("$text`r`n")
    $l.SelectionStart = $l.Text.Length
    $l.ScrollToCaret()
    $form.Refresh()
}

$go.Add_Click({
    $go.Enabled = $false
    try {
        $dump = $dumpBox.Text.Trim().Trim('"')
        $dest = $destBox.Text.Trim().Trim('"')
        if (-not (Test-Dump $dump)) {
            Say "That folder has no exefs\main.npdm + romfs\ in it: $dump" 0
            $go.Enabled = $true
            return
        }
        Say "Dump: $dump" 2
        Say "Install: $dest" 3
        New-Item -ItemType Directory -Force $tools | Out-Null
        $zip = Join-Path $tools "Galaxy-Setup.zip"
        if (-not (Test-Path (Join-Path $release "installer\__main__.py"))) {
            if (-not (Test-Path $zip)) {
                Say "Downloading the installer (about 120 MB)..." 10
                $ProgressPreference = "SilentlyContinue"
                Invoke-WebRequest -Uri $upstream -OutFile $zip -UseBasicParsing
            }
            Say "Unpacking the installer..." 30
            if (Test-Path $release) { Remove-Item -Recurse -Force $release }
            Expand-Archive -Path $zip -DestinationPath $release -Force
            $inner = Get-ChildItem $release -Directory | Select-Object -First 1
            if ($inner -and -not (Test-Path (Join-Path $release "installer")) -and (Test-Path (Join-Path $inner.FullName "installer"))) {
                Get-ChildItem $inner.FullName | Move-Item -Destination $release
                Remove-Item -Recurse -Force $inner.FullName
            }
        }
        $python = Join-Path $release "python\python.exe"
        if (-not (Test-Path $python)) { throw "The unpacked installer has no python\python.exe - delete the tools folder and try again." }
        $jobs = [Math]::Max(2, [Environment]::ProcessorCount - 2)
        Say "Building the game from your dump (2 to 5 minutes, $jobs jobs)..." 40
        Push-Location $release
        $last = ""
        try {
            & $python -m installer --exefs (Join-Path $dump "exefs") --romfs (Join-Path $dump "romfs") --dest $dest --jobs $jobs --renhdrum on 2>&1 |
                ForEach-Object { $last = "$_"; $log.AppendText("  $last`r`n"); $log.SelectionStart = $log.Text.Length; $log.ScrollToCaret(); $form.Refresh() }
            if ($LASTEXITCODE -ne 0) { throw "The installer stopped (exit code $LASTEXITCODE). A dump of another version than 1.3.1, or under 5 GB free on that disk." }
        } finally {
            Pop-Location
        }
        Say "Writing settings..." 92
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
        Say "Done. Controls: WASD move, mouse camera, E jump, left mouse spin, F ground pound, R pointer, F1 settings." 100
        $go.Text = "Play now"
        $go.Enabled = $true
        $go.Add_Click({ Start-Process (Join-Path $destBox.Text.Trim().Trim('"') "galaxy.exe") })
    } catch {
        Say "Stopped: $($_.Exception.Message)" 0
        $go.Enabled = $true
    }
})

[void]$form.ShowDialog()
