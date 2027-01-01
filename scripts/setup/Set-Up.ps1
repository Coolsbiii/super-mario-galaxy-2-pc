# Super Mario Galaxy 2 on PC - setup and controls launcher.
#
# One window, two tabs.
#   Install   - your dump folder (found for you, or dragged onto Set-Up.bat, or Browse), the install folder, one red
#               button, a checklist that ticks itself, a progress bar and the installer's own output.
#   Controls  - pick the controller (keyboard and mouse, Xbox, PlayStation, Switch Pro, Switch 2 over Bluetooth), see
#               every game button's layout, and change any key by pressing it. Saved to galaxy.ini as bind_* lines,
#               pad_layout and switch2 (runtime/input_map.c, docs/controls.md).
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

# Game buttons (Switch names), their default key, their pad button by position, and what they do.
$buttons = @(
    @{ sw = "A";       key = "e";         pad = "south";     what = "Jump, talk, confirm" },
    @{ sw = "B";       key = "lshift";    pad = "east";      what = "Run, back, cancel" },
    @{ sw = "Y";       key = "mouse_l";   pad = "west";      what = "Spin attack (hold ~1 s for the long spin)" },
    @{ sw = "X";       key = "space";     pad = "north";     what = "Crouch, ground pound" },
    @{ sw = "ZL";      key = "mouse_r";   pad = "zl";        what = "Pointer / aim (hold)" },
    @{ sw = "ZR";      key = "f";         pad = "zr";        what = "Ground pound, spin drill" },
    @{ sw = "L";       key = "q";         pad = "l";         what = "Camera centred on the pointer" },
    @{ sw = "R";       key = "r";         pad = "r";         what = "Show / recentre the star pointer" },
    @{ sw = "PLUS";    key = "tab";       pad = "start";     what = "Pause menu" },
    @{ sw = "MINUS";   key = "m";         pad = "back";      what = "Map" },
    @{ sw = "LEFT";    key = "1";         pad = "dpad_left"; what = "Menus: left" },
    @{ sw = "UP";      key = "2";         pad = "dpad_up";   what = "Menus: up" },
    @{ sw = "RIGHT";   key = "3";         pad = "dpad_right"; what = "Menus: right" },
    @{ sw = "DOWN";    key = "4";         pad = "dpad_down"; what = "Menus: down" },
    @{ sw = "LCLICK";  key = "lctrl";     pad = "lstick";    what = "Left stick click" },
    @{ sw = "RCLICK";  key = "c";         pad = "rstick";    what = "Right stick click" }
)
$moveKeys = @{ "LSTICK_UP" = "w"; "LSTICK_DOWN" = "s"; "LSTICK_LEFT" = "a"; "LSTICK_RIGHT" = "d" }

function Pad-Label($pad, $layout) {
    if ($layout -eq "xbox") {
        switch ($pad) {
            "south" { return "A" } "east" { return "B" } "west" { return "X" } "north" { return "Y" }
            "l" { return "LB" } "r" { return "RB" } "zl" { return "LT" } "zr" { return "RT" }
            "start" { return "Menu" } "back" { return "View" }
        }
    } elseif ($layout -eq "ps") {
        switch ($pad) {
            "south" { return "Cross" } "east" { return "Circle" } "west" { return "Square" } "north" { return "Triangle" }
            "l" { return "L1" } "r" { return "R1" } "zl" { return "L2" } "zr" { return "R2" }
            "start" { return "Options" } "back" { return "Share" }
        }
    } elseif ($layout -eq "switch") {
        switch ($pad) {
            "south" { return "B" } "east" { return "A" } "west" { return "Y" } "north" { return "X" }
            "l" { return "L" } "r" { return "R" } "zl" { return "ZL" } "zr" { return "ZR" }
            "start" { return "+" } "back" { return "-" }
        }
    }
    switch ($pad) {
        "dpad_left" { return "D-pad left" } "dpad_up" { return "D-pad up" }
        "dpad_right" { return "D-pad right" } "dpad_down" { return "D-pad down" }
        "lstick" { return "L3" } "rstick" { return "R3" }
    }
    return $pad
}

function Key-Name($keyCode) {
    $k = $keyCode.ToString()
    if ($k -match '^[A-Z]$') { return $k.ToLower() }
    if ($k -match '^D([0-9])$') { return $Matches[1] }
    switch ($k) {
        "Space" { return "space" } "Tab" { return "tab" } "Enter" { return "enter" } "Back" { return "backspace" }
        "LShiftKey" { return "lshift" } "RShiftKey" { return "rshift" } "ShiftKey" { return "lshift" }
        "LControlKey" { return "lctrl" } "RControlKey" { return "rctrl" } "ControlKey" { return "lctrl" }
        "LMenu" { return "lalt" } "RMenu" { return "ralt" } "Menu" { return "lalt" }
        "Up" { return "up" } "Down" { return "down" } "Left" { return "left" } "Right" { return "right" }
        "OemMinus" { return "minus" } "Oemplus" { return "equals" } "OemOpenBrackets" { return "lbracket" }
        "Oem6" { return "rbracket" } "Oem1" { return "semicolon" } "OemQuotes" { return "apostrophe" }
        "Oemcomma" { return "comma" } "OemPeriod" { return "period" } "OemQuestion" { return "slash" }
        "Oem5" { return "backslash" } "Oemtilde" { return "grave" } "Insert" { return "insert" }
        "Delete" { return "delete" } "Home" { return "home" } "End" { return "end" }
        "PageUp" { return "pageup" } "PageDown" { return "pagedown" } "CapsLock" { return "capslock" }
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
$form.Text = "Super Mario Galaxy 2 - Setup and controls"
$form.ClientSize = New-Object System.Drawing.Size(660, 620)
$form.StartPosition = "CenterScreen"
$form.BackColor = $ink
$form.ForeColor = $paper
$form.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$form.FormBorderStyle = "FixedDialog"
$form.MaximizeBox = $false

$head = New-Object System.Windows.Forms.Panel
$head.Location = New-Object System.Drawing.Point(0, 0)
$head.Size = New-Object System.Drawing.Size(660, 130)
$head.BackColor = $panel
$form.Controls.Add($head)
$title = New-Object System.Windows.Forms.Label
$title.Text = "Super Mario Galaxy 2"
$title.Location = New-Object System.Drawing.Point(24, 84)
$title.Size = New-Object System.Drawing.Size(600, 28)
$title.Font = New-Object System.Drawing.Font("Segoe UI", 16, [System.Drawing.FontStyle]::Bold)
$title.BackColor = [System.Drawing.Color]::Transparent
$head.Controls.Add($title)
$title.Size = New-Object System.Drawing.Size(400, 30)
$title.Font = New-Object System.Drawing.Font("Segoe UI", 18, [System.Drawing.FontStyle]::Bold)
$title.ForeColor = $paper
$head.Controls.Add($title)
$sub = New-Object System.Windows.Forms.Label
$sub.Text = "Install it from your own dump, then set your controller, keyboard and buttons"
$sub.Location = New-Object System.Drawing.Point(26, 110)
$sub.BackColor = [System.Drawing.Color]::Transparent
$sub.Size = New-Object System.Drawing.Size(400, 20)
$sub.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$sub.ForeColor = $muted
$head.Controls.Add($sub)

# Official art: Nintendo's own eShop banner for the game (title 0100FD8022DAA000), fetched once into art\ beside this
# script and shown in the header; without it the window is simply the plain one.
$art = Join-Path $here "art\smg2-banner.jpg"
if (-not (Test-Path $art)) {
    try {
        New-Item -ItemType Directory -Force (Split-Path $art -Parent) | Out-Null
        $ProgressPreference = "SilentlyContinue"
        Invoke-WebRequest -UseBasicParsing -TimeoutSec 20 -OutFile $art `
            -Uri "https://img-eshop.cdn.nintendo.net/i/8bbdbdd29d7f552054aa65c07fcd3a9b3c3dafdb590ccbec28e97a582c69d4ad.jpg"
    } catch { }
}
if (Test-Path $art) {
    try {
        $head.BackgroundImage = [System.Drawing.Image]::FromFile($art)
        $head.BackgroundImageLayout = "Zoom"
    } catch { }
}

$tabs = New-Object System.Windows.Forms.TabControl
$tabs.Location = New-Object System.Drawing.Point(16, 140)
$tabs.Size = New-Object System.Drawing.Size(628, 464)
$form.Controls.Add($tabs)
$tabInstall = New-Object System.Windows.Forms.TabPage
$tabInstall.Text = "  Install  "
$tabInstall.BackColor = $ink
$tabs.TabPages.Add($tabInstall)
$tabPad = New-Object System.Windows.Forms.TabPage
$tabPad.Text = "  Controls  "
$tabPad.BackColor = $ink
$tabs.TabPages.Add($tabPad)

function Add-Label($parent, $text, $x, $y, $w, $h, $size, $color = $paper, $bold = $false) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $text
    $l.Location = New-Object System.Drawing.Point($x, $y)
    $l.Size = New-Object System.Drawing.Size($w, $h)
    $style = if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    $l.Font = New-Object System.Drawing.Font("Segoe UI", $size, $style)
    $l.ForeColor = $color
    $parent.Controls.Add($l)
    return $l
}
function Add-Field($parent, $caption, $y, $value, $browseText) {
    [void](Add-Label $parent $caption 24 $y 380 18 9 $muted)
    $box = New-Object System.Windows.Forms.TextBox
    $box.Location = New-Object System.Drawing.Point(24, ($y + 20))
    $box.Size = New-Object System.Drawing.Size(462, 28)
    $box.BackColor = [System.Drawing.Color]::FromArgb(36, 40, 52)
    $box.ForeColor = $paper
    $box.BorderStyle = "FixedSingle"
    $box.Text = $value
    $parent.Controls.Add($box)
    return @{ box = $box; y = ($y + 19) }
}

# ---- Install tab
if (-not $Dump) { $Dump = Find-Dump }
$fDump = Add-Field $tabInstall "Your dump folder (holds exefs\ and romfs\)" 12 $Dump ""
$bDump = New-Object System.Windows.Forms.Button
$bDump.Text = "Browse..."
$bDump.Location = New-Object System.Drawing.Point(494, $fDump.y)
$bDump.Size = New-Object System.Drawing.Size(90, 30)
$bDump.FlatStyle = "Flat"
$bDump.BackColor = $panel
$bDump.ForeColor = $paper
$tabInstall.Controls.Add($bDump)
$bDump.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Pick the folder that holds exefs\ and romfs\ (or their parent)"
    if ($fDump.box.Text -and (Test-Path $fDump.box.Text)) { $dlg.SelectedPath = $fDump.box.Text }
    if ($dlg.ShowDialog() -eq "OK") { $fDump.box.Text = $dlg.SelectedPath }
})
if (-not $Dest) { $Dest = Join-Path $here "game" }
$fDest = Add-Field $tabInstall "Where to install the game (about 5 GB free)" 74 $Dest ""
$bDest = New-Object System.Windows.Forms.Button
$bDest.Text = "Browse..."
$bDest.Location = New-Object System.Drawing.Point(494, $fDest.y)
$bDest.Size = New-Object System.Drawing.Size(90, 30)
$bDest.FlatStyle = "Flat"
$bDest.BackColor = $panel
$bDest.ForeColor = $paper
$tabInstall.Controls.Add($bDest)
$bDest.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Pick where to install the game"
    if ($fDest.box.Text -and (Test-Path $fDest.box.Text)) { $dlg.SelectedPath = $fDest.box.Text }
    if ($dlg.ShowDialog() -eq "OK") { $fDest.box.Text = $dlg.SelectedPath }
})
$dumpState = Add-Label $tabInstall "" 24 128 580 18 8 $muted
function Update-DumpState {
    if (Test-Dump $fDump.box.Text) {
        $dumpState.Text = "Dump looks right (exefs\main.npdm and romfs\ found)."
        $dumpState.ForeColor = $good
    } else {
        $dumpState.Text = "Pick the folder that holds exefs\ and romfs\ (or drag it onto Set-Up.bat)."
        $dumpState.ForeColor = $muted
    }
}
$fDump.box.Add_TextChanged({ Update-DumpState })
Update-DumpState
$step1 = Add-Label $tabInstall "[ ]  1  Download the installer" 40 152 560 20 10 $muted
$step2 = Add-Label $tabInstall "[ ]  2  Unpack it" 40 174 560 20 10 $muted
$step3 = Add-Label $tabInstall "[ ]  3  Build the game from your dump (2 to 5 minutes)" 40 196 560 20 10 $muted
$step4 = Add-Label $tabInstall "[ ]  4  Write settings and Play.bat" 40 218 560 20 10 $muted
$bar = New-Object System.Windows.Forms.ProgressBar
$bar.Location = New-Object System.Drawing.Point(24, 246)
$bar.Size = New-Object System.Drawing.Size(578, 16)
$tabInstall.Controls.Add($bar)
$log = New-Object System.Windows.Forms.TextBox
$log.Location = New-Object System.Drawing.Point(24, 268)
$log.Size = New-Object System.Drawing.Size(578, 82)
$log.Multiline = $true
$log.ReadOnly = $true
$log.ScrollBars = "Vertical"
$log.BackColor = [System.Drawing.Color]::FromArgb(12, 14, 20)
$log.ForeColor = [System.Drawing.Color]::FromArgb(190, 196, 210)
$log.Font = New-Object System.Drawing.Font("Consolas", 8)
$tabInstall.Controls.Add($log)
$go = New-Object System.Windows.Forms.Button
$go.Text = "Install and play"
$go.Location = New-Object System.Drawing.Point(24, 364)
$go.Size = New-Object System.Drawing.Size(220, 40)
$go.BackColor = $accent
$go.ForeColor = [System.Drawing.Color]::White
$go.FlatStyle = "Flat"
$go.Font = New-Object System.Drawing.Font("Segoe UI", 12, [System.Drawing.FontStyle]::Bold)
$tabInstall.Controls.Add($go)
$open = New-Object System.Windows.Forms.Button
$open.Text = "Open install folder"
$open.Location = New-Object System.Drawing.Point(256, 364)
$open.Size = New-Object System.Drawing.Size(160, 40)
$open.FlatStyle = "Flat"
$open.BackColor = $panel
$open.ForeColor = $paper
$open.Enabled = $false
$open.Add_Click({ Start-Process $fDest.box.Text.Trim().Trim('"') })
$tabInstall.Controls.Add($open)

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

# ---- Controls tab
[void](Add-Label $tabPad "Controller" 20 12 120 20 10 $muted)
$padBox = New-Object System.Windows.Forms.ComboBox
$padBox.Location = New-Object System.Drawing.Point(20, 34)
$padBox.Size = New-Object System.Drawing.Size(280, 28)
$padBox.DropDownStyle = "DropDownList"
[void]$padBox.Items.Add("Keyboard + mouse (no pad)")
[void]$padBox.Items.Add("Xbox controller")
[void]$padBox.Items.Add("PlayStation controller")
[void]$padBox.Items.Add("Switch Pro / Joy-Con")
[void]$padBox.Items.Add("Switch 2 controller (Bluetooth)")
$padBox.SelectedIndex = 0
$tabPad.Controls.Add($padBox)
$padHint = Add-Label $tabPad "Pick what you play with. The right column shows that pad's buttons." 316 28 300 40 9 $muted

$grid = New-Object System.Windows.Forms.DataGridView
$grid.Location = New-Object System.Drawing.Point(20, 76)
$grid.Size = New-Object System.Drawing.Size(586, 300)
$grid.BackgroundColor = [System.Drawing.Color]::FromArgb(24, 27, 36)
$grid.GridColor = [System.Drawing.Color]::FromArgb(52, 58, 74)
$grid.EnableHeadersVisualStyles = $false
$grid.ColumnHeadersDefaultCellStyle.BackColor = $panel
$grid.ColumnHeadersDefaultCellStyle.ForeColor = $paper
$grid.DefaultCellStyle.BackColor = [System.Drawing.Color]::FromArgb(28, 32, 42)
$grid.DefaultCellStyle.ForeColor = $paper
$grid.DefaultCellStyle.SelectionBackColor = $accent
$grid.RowHeadersVisible = $false
$grid.AllowUserToAddRows = $false
$grid.AllowUserToDeleteRows = $false
$grid.ReadOnly = $true
$grid.SelectionMode = "FullRowSelect"
$grid.MultiSelect = $false
[void]$grid.Columns.Add("sw", "Game button")
[void]$grid.Columns.Add("key", "Keyboard / mouse")
[void]$grid.Columns.Add("pad", "Controller")
[void]$grid.Columns.Add("what", "Does")
$grid.Columns[0].Width = 100
$grid.Columns[1].Width = 130
$grid.Columns[2].Width = 120
$grid.Columns[3].Width = 220
$tabPad.Controls.Add($grid)

function Fill-Grid {
    $script:layout = "keyboard"
    if ($padBox.SelectedIndex -eq 1) { $script:layout = "xbox" }
    if ($padBox.SelectedIndex -eq 2) { $script:layout = "ps" }
    if ($padBox.SelectedIndex -eq 3 -or $padBox.SelectedIndex -eq 4) { $script:layout = "switch" }
    $grid.Rows.Clear()
    foreach ($b in $buttons) {
        $k = $script:keys[$b.sw]
        if (-not $k) { $k = $b.key }
        [void]$grid.Rows.Add($b.sw, $k, (Pad-Label $b.pad $script:layout), $b.what)
    }
    foreach ($n in @("LSTICK_UP", "LSTICK_LEFT", "LSTICK_DOWN", "LSTICK_RIGHT")) {
        $k = $moveKeys[$n]
        if ($script:keys[$n]) { $k = $script:keys[$n] }
        [void]$grid.Rows.Add($n, $k, "Left stick", "Move Mario")
    }
    $padHint.Text = switch ($padBox.SelectedIndex) {
        0 { "No pad: keyboard and mouse only." }
        1 { "Xbox pad: A/B/X/Y by position, triggers ZL/ZR." }
        2 { "PlayStation pad: Cross, Circle, Square, Triangle." }
        3 { "Switch Pro / Joy-Con: Nintendo positions, its own letters." }
        4 { "Switch 2 controller over Bluetooth: set switch2 = 1." }
    }
}
$padBox.Add_SelectedIndexChanged({ Fill-Grid })

$script:keys = @{}
$script:layout = "keyboard"
Fill-Grid

function Change-Key($row) {
    if ($row -lt 0) { return }
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = "Press the key you want"
    $dlg.ClientSize = New-Object System.Drawing.Size(340, 120)
    $dlg.StartPosition = "CenterParent"
    $dlg.BackColor = $ink
    $dlg.ForeColor = $paper
    $dlg.KeyPreview = $true
    $dlg.TopMost = $true
    $lbl = Add-Label $dlg "Press a key for $($grid.Rows[$row].Cells[0].Value)  (Esc cancels)" 16 40 310 30 10 $paper
    $script:captured = ""
    $dlg.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $dlg.Close(); return }
        $name = Key-Name $e.KeyCode
        if ($name) { $script:captured = $name; $dlg.Close() }
        else { $lbl.Text = "That key is not usable in the game. Try another (Esc cancels)." }
    })
    [void]$dlg.ShowDialog()
    if ($script:captured) {
        $sw = [string]$grid.Rows[$row].Cells[0].Value
        $script:keys[$sw] = $script:captured
        $grid.Rows[$row].Cells[1].Value = $script:captured
    }
}
$grid.Add_CellDoubleClick({ param($s, $e) Change-Key $e.RowIndex })
$grid.Add_KeyDown({ param($s, $e) if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { Change-Key $grid.CurrentRow.Index } })

$editKey = New-Object System.Windows.Forms.Button
$editKey.Text = "Change key..."
$editKey.Location = New-Object System.Drawing.Point(20, 386)
$editKey.Size = New-Object System.Drawing.Size(130, 36)
$editKey.FlatStyle = "Flat"
$editKey.BackColor = $panel
$editKey.ForeColor = $paper
$editKey.Add_Click({ if ($grid.CurrentRow) { Change-Key $grid.CurrentRow.Index } })
$tabPad.Controls.Add($editKey)
$resetKey = New-Object System.Windows.Forms.Button
$resetKey.Text = "Reset keys"
$resetKey.Location = New-Object System.Drawing.Point(158, 386)
$resetKey.Size = New-Object System.Drawing.Size(110, 36)
$resetKey.FlatStyle = "Flat"
$resetKey.BackColor = $panel
$resetKey.ForeColor = $paper
$resetKey.Add_Click({ $script:keys = @{}; Fill-Grid })
$tabPad.Controls.Add($resetKey)
$saveKey = New-Object System.Windows.Forms.Button
$saveKey.Text = "Save controls"
$saveKey.Location = New-Object System.Drawing.Point(276, 386)
$saveKey.Size = New-Object System.Drawing.Size(150, 36)
$saveKey.FlatStyle = "Flat"
$saveKey.BackColor = $accent
$saveKey.ForeColor = [System.Drawing.Color]::White
$saveKey.Font = New-Object System.Drawing.Font("Segoe UI", 10, [System.Drawing.FontStyle]::Bold)
$tabPad.Controls.Add($saveKey)
$padSaved = Add-Label $tabPad "" 20 428 580 20 9 $good

function Set-Ini($ini, $key, $value) {
    $text = if (Test-Path $ini) { Get-Content $ini -Raw } else { "" }
    $line = "$key = $value"
    if ($text -match "(?m)^\s*$([regex]::Escape($key))\s*=.*$") {
        $text = [regex]::Replace($text, "(?m)^\s*$([regex]::Escape($key))\s*=.*$", $line)
    } else {
        $text = $text.TrimEnd() + "`r`n" + $line + "`r`n"
    }
    Set-Content -Path $ini -Value $text -Encoding ASCII
}
$saveKey.Add_Click({
    $ini = Join-Path $fDest.box.Text.Trim().Trim('"') "galaxy.ini"
    if (-not (Test-Path (Split-Path $ini -Parent))) { $padSaved.Text = "Install the game first (Install tab)."; $padSaved.ForeColor = $accent; return }
    if ($padBox.SelectedIndex -eq 0) { Set-Ini $ini "pad_layout" "auto" }
    elseif ($padBox.SelectedIndex -eq 1) { Set-Ini $ini "pad_layout" "xbox" }
    elseif ($padBox.SelectedIndex -eq 2) { Set-Ini $ini "pad_layout" "xbox" }
    else { Set-Ini $ini "pad_layout" "nintendo" }
    if ($padBox.SelectedIndex -eq 4) { Set-Ini $ini "switch2" "1" } else { Set-Ini $ini "switch2" "0" }
    foreach ($b in $buttons) {
        $k = $script:keys[$b.sw]
        if (-not $k) { $k = $b.key }
        Set-Ini $ini "bind_$($b.sw)" "pad:default, key:$k"
    }
    foreach ($n in @("LSTICK_UP", "LSTICK_LEFT", "LSTICK_DOWN", "LSTICK_RIGHT")) {
        $k = $moveKeys[$n]
        if ($script:keys[$n]) { $k = $script:keys[$n] }
        Set-Ini $ini "bind_$n" "key:$k"
    }
    $padSaved.Text = "Saved to $ini - the game reads it at the next start."
    $padSaved.ForeColor = $good
})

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
        if (-not (Test-Path $ini)) { Set-Content -Path $ini -Value "" -Encoding ASCII }
        foreach ($pair in @(@("window_mode", "borderless"), @("window_size", "1920x1080"), @("assume_focus", "1"),
                             @("pad_layout", "auto"), @("mouse_sens", "1.0"), @("stick_deadzone", "8"),
                             @("trigger_threshold", "50"), @("renhdrum", "auto"))) {
            $have = Get-Content $ini -Raw
            if ($have -notmatch "(?m)^\s*$([regex]::Escape($pair[0]))\s*=") { Set-Ini $ini $pair[0] $pair[1] }
        }
        Set-Content -Path (Join-Path $dest "Play.bat") -Encoding ASCII -Value "@echo off`r`ncd /d `"%~dp0`"`r`nstart `"`" `"galaxy.exe`"`r`n"
        Tick $step4 "4  Write settings and Play.bat" 100
        Say "Ready. WASD move, mouse camera, E jump, left mouse spin, F ground pound, R pointer, F1 settings." 100
        Say "Open the Controls tab to pick a controller or change any key." 100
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
