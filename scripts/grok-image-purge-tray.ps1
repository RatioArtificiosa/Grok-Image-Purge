# Grok session-image tray widget.
# Hours + Purge, optional hourly auto-check, skips live chats unless you say otherwise.

$WinPS = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
$script:TrayLog = Join-Path $PSScriptRoot 'purge-tray.log'
function Write-TrayLog([string]$msg) {
    $line = '{0} {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    Add-Content -LiteralPath $script:TrayLog -Value $line -Encoding UTF8
}

# GIP-03: quit before spawning STA if a tray is already up (watchdog / double-click).
$already = Get-CimInstance Win32_Process -ErrorAction SilentlyContinue |
    Where-Object {
        $_.ProcessId -ne $PID -and
        $_.CommandLine -and
        $_.CommandLine -like '*-File *grok-image-purge-tray.ps1*'
    }
if ($already) { exit }

$probe = New-Object System.Threading.Mutex($false, 'Local\GrokImagePurgeTray')
if (-not $probe.WaitOne(0, $false)) {
    exit
}
$probe.ReleaseMutex()
$probe.Dispose()

if ($PSVersionTable.PSEdition -eq 'Core' -or [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    Start-Process -FilePath $WinPS -ArgumentList @(
        '-STA', '-NoProfile', '-WindowStyle', 'Hidden',
        '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`""
    ) -WindowStyle Hidden
    exit
}

Write-TrayLog 'starting'

$script:SingleInstance = New-Object System.Threading.Mutex($false, 'Local\GrokImagePurgeTray')
if (-not $script:SingleInstance.WaitOne(0, $false)) {
    Write-TrayLog 'already running, exit'
    exit
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$PyScript = Join-Path $ScriptDir 'archive-session-images.py'
$SettingsPath = Join-Path $ScriptDir 'purge-tray-settings.json'
$Sidecar = Join-Path $env:USERPROFILE '.grok\image-sidecar'
$GrokExe = Join-Path $env:USERPROFILE '.grok\bin\grok.exe'
$StartupLnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'Grok Image Purge.lnk'

function Load-Settings {
    $s = [ordered]@{
        hours        = 3
        auto         = $false
        skip_live    = $true
        recap_paused = $false
        last_up_mbps = 0
        last_down_mbps = 0
        last_run     = ''
        last_result  = ''
    }
    if (Test-Path -LiteralPath $SettingsPath) {
        try {
            $j = Get-Content -LiteralPath $SettingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($null -ne $j.hours) { $s.hours = [int]$j.hours }
            if ($null -ne $j.auto) { $s.auto = [bool]$j.auto }
            if ($null -ne $j.skip_live) { $s.skip_live = [bool]$j.skip_live }
            if ($null -ne $j.recap_paused) { $s.recap_paused = [bool]$j.recap_paused }
            if ($null -ne $j.last_up_mbps) { $s.last_up_mbps = [double]$j.last_up_mbps }
            if ($null -ne $j.last_down_mbps) { $s.last_down_mbps = [double]$j.last_down_mbps }
            if ($j.last_run) { $s.last_run = [string]$j.last_run }
            if ($j.last_result) { $s.last_result = [string]$j.last_result }
        } catch {}
    }
    if ($s.hours -lt 0) { $s.hours = 0 }
    if ($s.hours -gt 168) { $s.hours = 168 }
    return $s
}

function Save-Settings {
    $obj = [pscustomobject]@{
        hours       = [int]$hoursBox.Value
        auto        = [bool]$autoBox.Checked
        skip_live    = [bool]$liveBox.Checked
        recap_paused  = [bool]$script:Settings.recap_paused
        last_up_mbps  = [double]$script:Settings.last_up_mbps
        last_down_mbps = [double]$script:Settings.last_down_mbps
        last_run    = [string]$script:Settings.last_run
        last_result = [string]$script:Settings.last_result
    }
    ($obj | ConvertTo-Json) | Set-Content -LiteralPath $SettingsPath -Encoding UTF8
}

function Set-Status([string]$text) {
    $status.Text = $text
}

function Update-RecapButton {
    if ($script:Settings.recap_paused) {
        $recapBtn.Text = 'Resume recap upload'
        $recapBtn.BackColor = [System.Drawing.Color]::FromArgb(180, 90, 30)
        if ($miRecap) { $miRecap.Text = 'Resume recap upload' }
    } else {
        $recapBtn.Text = 'Pause recap upload'
        $recapBtn.BackColor = [System.Drawing.Color]::FromArgb(90, 40, 40)
        if ($miRecap) { $miRecap.Text = 'Pause recap upload' }
    }
}

function Run-SpeedTest {
    $exe = Join-Path $ScriptDir 'speedtest.exe'
    if (-not (Test-Path -LiteralPath $exe)) {
        Set-Status 'speedtest.exe missing in .grok\scripts'
        return
    }
    $speedBtn.Enabled = $false
    Set-Status 'Speed test running (keep other downloads off)...'
    $form.Refresh()
    try {
        $raw = & $exe --accept-license --accept-gdpr --format=json --progress=no 2>$null
        $jsonLine = ($raw | Where-Object { $_ -match '^\s*\{' } | Select-Object -Last 1)
        if (-not $jsonLine) { throw 'No JSON from speedtest' }
        $j = $jsonLine | ConvertFrom-Json
        $down = [math]::Round(($j.download.bandwidth * 8) / 1e6, 1)
        $up = [math]::Round(($j.upload.bandwidth * 8) / 1e6, 1)
        $ping = [math]::Round($j.ping.latency, 0)
        $script:Settings.last_down_mbps = $down
        $script:Settings.last_up_mbps = $up
        Save-Settings
        $capMbps = [math]::Round($up * 0.30, 1)
        if ($capMbps -lt 0.5) { $capMbps = 0.5 }
        Set-Status "This PC: ${down} down / ${up} up Mbps  ping ${ping}ms. Recap cap stays 4.5 Mbps."
        $tray.ShowBalloonTip(6000, 'Speed test', "${down} down / ${up} up. Recap cap left at 4.5 Mbps.", [Windows.Forms.ToolTipIcon]::Info)
    } catch {
        Set-Status "Speed test failed: $($_.Exception.Message)"
    } finally {
        $speedBtn.Enabled = $true
    }
}

function Set-RecapPaused([bool]$pause) {
    $mode = if ($pause) { 'off' } else { 'on' }
    $cap = Join-Path $ScriptDir 'set-grok-gcs-cap.ps1'
    $tog = Join-Path $ScriptDir 'set-grok-trace-upload.ps1'
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
        if ($pause) {
            $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$tog`" -Mode off"
        } else {
            $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$tog`" -Mode on"
        }
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $p = [Diagnostics.Process]::Start($psi)
        if ($p) { $p.WaitForExit(15000) | Out-Null }

        $psi2 = New-Object System.Diagnostics.ProcessStartInfo
        $psi2.FileName = "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
        if ($pause) {
            $psi2.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$cap`" -Pause"
        } else {
            $psi2.Arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$cap`" -LinkMbps 15 -Percent 30"
        }
        $psi2.UseShellExecute = $true
        $psi2.Verb = 'runas'
        $psi2.WindowStyle = 'Hidden'
        try { [Diagnostics.Process]::Start($psi2) | Out-Null } catch { }

        $script:Settings.recap_paused = $pause
        Save-Settings
        Update-RecapButton
        if ($pause) {
            Set-Status 'Recaps paused now (GCS firewall + 0.8 Mbps). Chat stays on Cloudflare. New Grok windows also pick up trace_upload off.'
            $tray.ShowBalloonTip(5000, 'Recaps paused', 'Current upload blocked. Chat is not blocked.', [Windows.Forms.ToolTipIcon]::Info)
        } else {
            Set-Status 'Recap upload resumed (4.5 Mbps cap). Chat unchanged.'
            $tray.ShowBalloonTip(4000, 'Recaps resumed', 'GCS cap back to 4.5 Mbps.', [Windows.Forms.ToolTipIcon]::Info)
        }
    } catch {
        Set-Status "Recap toggle failed: $($_.Exception.Message)"
    }
}

function Get-SelectedChat {
    if ($chatList.SelectedIndex -ge 0 -and $chatList.SelectedIndex -lt $script:OpenChats.Count) {
        return $script:OpenChats[$chatList.SelectedIndex]
    }
    return $null
}

function Update-PurgeHint {
    $pick = Get-SelectedChat
    $age = if ([int]$hoursBox.Value -eq 0) { 'all images' } else { "older than $($hoursBox.Value)h" }
    $ghosts = 0
    if ($null -ne $script:GhostCount) { $ghosts = [int]$script:GhostCount }
    if ($pick) {
        $purgeBtn.Text = 'Purge selected'
        if (-not $script:Busy) {
            $extra = if ($ghosts -gt 0) { "  ($ghosts ghost(s) wait until every open chat is closed.)" } else { '' }
            Set-Status "Purge now will only do: $($pick.Label)$extra"
        }
    } elseif ($script:OpenChats.Count -eq 0) {
        $purgeBtn.Text = 'Clear leftovers'
        if (-not $script:Busy) {
            Set-Status "No open chats. Purge clears leftovers and $ghosts ghost session row(s)."
        }
    } else {
        $purgeBtn.Text = 'Purge now'
        if (-not $script:Busy) {
            $scope = if ($liveBox.Checked) { 'closed chats' } else { 'every chat' }
            $extra = if ($ghosts -gt 0) { " Close all $($script:OpenChats.Count) open chats to clear $ghosts ghost(s)." } else { '' }
            Set-Status "No chat selected. Purge now = $age in $scope.$extra"
        }
    }
}

$script:Busy = $false
$script:Settings = Load-Settings

$script:OpenChats = @()
$script:GhostCount = 0

function Get-OpenChats {
    $activePath = Join-Path $env:USERPROFILE '.grok\active_sessions.json'
    $rows = @()
    if (-not (Test-Path -LiteralPath $activePath)) { return $rows }
    try { $data = Get-Content -LiteralPath $activePath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $rows }
    $sessionsRoot = Join-Path $env:USERPROFILE '.grok\sessions'
    foreach ($s in @($data)) {
        if (-not $s.session_id) { continue }
        $alive = Get-Process -Id $s.pid -ErrorAction SilentlyContinue
        if (-not $alive) { continue }
        $cwd = [string]$s.cwd
        $folder = if ($cwd) { [IO.Path]::GetFileName($cwd.TrimEnd('\', '/')) } else { 'unknown' }
        if ([string]::IsNullOrWhiteSpace($folder)) { $folder = $cwd }
        $title = $null
        $encoded = [Uri]::EscapeDataString($s.cwd)
        $summary = Join-Path $sessionsRoot (Join-Path $encoded (Join-Path $s.session_id 'summary.json'))
        if (Test-Path -LiteralPath $summary) {
            try {
                $meta = Get-Content -LiteralPath $summary -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($meta.generated_title) { $title = [string]$meta.generated_title }
                elseif ($meta.session_summary) { $title = [string]$meta.session_summary }
            } catch {}
        }
        $short = $s.session_id.ToString().Substring(0, 8)
        $label = if ($title) { "$folder - $title" } else { "$folder | $short" }
        $rows += [pscustomobject]@{
            Id    = [string]$s.session_id
            Pid   = [int]$s.pid
            Cwd   = [string]$s.cwd
            Label = $label
        }
    }
    return @($rows)
}

function Get-GhostCount {
    $activePath = Join-Path $env:USERPROFILE '.grok\active_sessions.json'
    if (-not (Test-Path -LiteralPath $activePath)) { return 0 }
    try { $data = @(Get-Content -LiteralPath $activePath -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return 0 }
    $n = 0
    foreach ($s in $data) {
        if (-not $s.pid) { $n++; continue }
        $alive = Get-Process -Id $s.pid -ErrorAction SilentlyContinue
        if (-not $alive -or $alive.ProcessName -notmatch 'grok') { $n++ }
    }
    return $n
}

function Refresh-ChatList {
    $selectedId = $null
    if ($chatList.SelectedIndex -ge 0 -and $chatList.SelectedIndex -lt $script:OpenChats.Count) {
        $selectedId = $script:OpenChats[$chatList.SelectedIndex].Id
    }
    $script:OpenChats = @(Get-OpenChats)
    $chatList.BeginUpdate()
    $chatList.Items.Clear()
    $restore = -1
    for ($i = 0; $i -lt $script:OpenChats.Count; $i++) {
        [void]$chatList.Items.Add($script:OpenChats[$i].Label)
        if ($selectedId -and $script:OpenChats[$i].Id -eq $selectedId) { $restore = $i }
    }
    if ($restore -ge 0) { $chatList.SelectedIndex = $restore }
    $chatList.EndUpdate()
    $script:GhostCount = Get-GhostCount
    $openLbl.Text = "Open chats  ($($script:OpenChats.Count))"
    Update-PurgeHint
}

function Run-Purge {
    param(
        [string]$Reason = 'manual',
        [string]$SessionId = ''
    )
    if ($script:Busy) { return }
    if (-not (Test-Path -LiteralPath $PyScript)) {
        Set-Status "Missing archive-session-images.py"
        $tray.ShowBalloonTip(4000, 'Grok Image Purge', 'Archive script not found.', [System.Windows.Forms.ToolTipIcon]::Error)
        return
    }
    $isAuto = ($Reason -eq 'auto')
    if (-not $SessionId -and -not $isAuto) {
        $script:Busy = $true
        $scope = if ($liveBox.Checked) { 'closed chats only' } else { 'ALL chats, including open ones' }
        $age = if ([int]$hoursBox.Value -eq 0) { 'EVERY image (0 hours)' } else { "images older than $($hoursBox.Value)h" }
        $ok = [System.Windows.Forms.MessageBox]::Show(
            "No chat is selected.`n`nPurge $age`nScope: $scope`n`nSelect a chat in the list to purge only that one.",
            'Confirm all matching chats',
            [System.Windows.Forms.MessageBoxButtons]::OKCancel,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        )
        if ($ok -ne [System.Windows.Forms.DialogResult]::OK) {
            $script:Busy = $false
            Set-Status 'Cancelled. Select a chat, then Purge now.'
            return
        }
    }

    $script:Busy = $true
    $purgeBtn.Enabled = $false
    $testBtn.Enabled = $false
    $hoursBox.Enabled = $false
    if ($SessionId) {
        Set-Status "Purging selected chat (older than $($hoursBox.Value)h)..."
    } else {
        Set-Status "Purging matching chats (older than $($hoursBox.Value)h)..."
    }
    $form.Refresh()

    $pyArgs = @("`"$PyScript`"", '--hours', ([string]$hoursBox.Value), '--skip-updates')
    if ($SessionId) {
        $pyArgs += @('--only', $SessionId)
    } elseif ($isAuto) {
        # Auto never rewrites open chats, even if Skip is unchecked.
    } elseif (-not $liveBox.Checked) {
        $pyArgs += '--include-live'
    }
    # Ghost rows in active_sessions.json are only removed when every listed chat is closed.
    if (-not $SessionId) {
        $openNow = @(Get-OpenChats)
        if ($openNow.Count -eq 0) {
            $pyArgs += '--prune-ghosts'
        }
    }

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'python'
        $psi.Arguments = ($pyArgs -join ' ')
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $psi.WorkingDirectory = $ScriptDir
        $p = [System.Diagnostics.Process]::Start($psi)
        if (-not $p) { throw 'Python did not start.' }
        $out = $p.StandardOutput.ReadToEnd()
        $err = $p.StandardError.ReadToEnd()
        $p.WaitForExit()
        $total = $null
        if ($out) {
            $total = ($out -split "`r?`n" | Where-Object { $_ -like 'TOTAL *' } | Select-Object -Last 1)
        }
        if (-not $total) {
            if ($p.ExitCode -eq 0) { $total = 'Done.' } else { $total = "Exit $($p.ExitCode)" }
        }
        $script:Settings.last_run = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        $script:Settings.last_result = $total
        Save-Settings
        $when = $script:Settings.last_run
        Set-Status "$when  $total"
        $tray.ShowBalloonTip(5000, "Grok Image Purge ($Reason)", $total, [System.Windows.Forms.ToolTipIcon]::Info)
        if ($err -and $p.ExitCode -ne 0) {
            $lastErr = ($err -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -Last 1)
            if ($lastErr) { Set-Status "Error: $lastErr" }
        }
    } catch {
        Set-Status "Failed: $($_.Exception.Message)"
        $tray.ShowBalloonTip(5000, 'Grok Image Purge', $_.Exception.Message, [System.Windows.Forms.ToolTipIcon]::Error)
    } finally {
        $script:Busy = $false
        $purgeBtn.Enabled = $true
        $testBtn.Enabled = $true
        $hoursBox.Enabled = $true
        Refresh-ChatList
    }
}

# --- form ---
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Grok Image Purge'
$form.Size = New-Object System.Drawing.Size(340, 478)
$form.FormBorderStyle = 'FixedToolWindow'
$form.StartPosition = 'Manual'
$form.ShowInTaskbar = $false
$form.TopMost = $true
$form.BackColor = [System.Drawing.Color]::FromArgb(18, 18, 20)
$form.ForeColor = [System.Drawing.Color]::FromArgb(236, 236, 236)
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)

function Place-NearTray {
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.Left = $wa.Right - $form.Width - 12
    $form.Top = $wa.Bottom - $form.Height - 12
}

$title = New-Object System.Windows.Forms.Label
$title.Text = 'Archive session images'
$title.Location = New-Object System.Drawing.Point(16, 12)
$title.AutoSize = $true
$title.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 11)
$form.Controls.Add($title)

$hoursLbl = New-Object System.Windows.Forms.Label
$hoursLbl.Text = 'Older than (hours)'
$hoursLbl.Location = New-Object System.Drawing.Point(16, 46)
$hoursLbl.AutoSize = $true
$form.Controls.Add($hoursLbl)

$hoursBox = New-Object System.Windows.Forms.NumericUpDown
$hoursBox.Location = New-Object System.Drawing.Point(220, 42)
$hoursBox.Size = New-Object System.Drawing.Size(88, 26)
$hoursBox.Minimum = 0
$hoursBox.Maximum = 168
$hoursBox.Value = [decimal]$script:Settings.hours
$hoursBox.BackColor = [System.Drawing.Color]::FromArgb(32, 32, 36)
$hoursBox.ForeColor = [System.Drawing.Color]::White
$form.Controls.Add($hoursBox)

$openLbl = New-Object System.Windows.Forms.Label
$openLbl.Text = 'Open chats'
$openLbl.Location = New-Object System.Drawing.Point(16, 74)
$openLbl.AutoSize = $true
$form.Controls.Add($openLbl)

$chatList = New-Object System.Windows.Forms.ListBox
$chatList.Location = New-Object System.Drawing.Point(16, 94)
$chatList.Size = New-Object System.Drawing.Size(292, 86)
$chatList.BackColor = [System.Drawing.Color]::FromArgb(32, 32, 36)
$chatList.ForeColor = [System.Drawing.Color]::White
$chatList.BorderStyle = 'FixedSingle'
$chatList.IntegralHeight = $false
$form.Controls.Add($chatList)

$autoBox = New-Object System.Windows.Forms.CheckBox
$autoBox.Text = 'Auto every hour'
$autoBox.Location = New-Object System.Drawing.Point(16, 188)
$autoBox.AutoSize = $true
$autoBox.Checked = [bool]$script:Settings.auto
$form.Controls.Add($autoBox)

$liveBox = New-Object System.Windows.Forms.CheckBox
$liveBox.Text = 'Skip open chats'
$liveBox.Location = New-Object System.Drawing.Point(16, 212)
$liveBox.AutoSize = $true
$liveBox.Checked = [bool]$script:Settings.skip_live
$form.Controls.Add($liveBox)

$purgeBtn = New-Object System.Windows.Forms.Button
$purgeBtn.Text = 'Purge now'
$purgeBtn.Location = New-Object System.Drawing.Point(16, 242)
$purgeBtn.Size = New-Object System.Drawing.Size(140, 32)
$purgeBtn.FlatStyle = 'Flat'
$purgeBtn.BackColor = [System.Drawing.Color]::FromArgb(48, 120, 255)
$purgeBtn.ForeColor = [System.Drawing.Color]::White
$purgeBtn.FlatAppearance.BorderSize = 0
$form.Controls.Add($purgeBtn)

$testBtn = New-Object System.Windows.Forms.Button
$testBtn.Text = 'Clear selection'
$testBtn.Location = New-Object System.Drawing.Point(168, 242)
$testBtn.Size = New-Object System.Drawing.Size(140, 32)
$testBtn.FlatStyle = 'Flat'
$testBtn.BackColor = [System.Drawing.Color]::FromArgb(40, 40, 46)
$testBtn.ForeColor = [System.Drawing.Color]::White
$testBtn.FlatAppearance.BorderSize = 0
$form.Controls.Add($testBtn)

$openBtn = New-Object System.Windows.Forms.Button
$openBtn.Text = 'Open folder'
$openBtn.Location = New-Object System.Drawing.Point(16, 282)
$openBtn.Size = New-Object System.Drawing.Size(140, 28)
$openBtn.FlatStyle = 'Flat'
$openBtn.BackColor = [System.Drawing.Color]::FromArgb(40, 40, 46)
$openBtn.ForeColor = [System.Drawing.Color]::White
$openBtn.FlatAppearance.BorderSize = 0
$form.Controls.Add($openBtn)

$speedBtn = New-Object System.Windows.Forms.Button
$speedBtn.Text = 'Speed test'
$speedBtn.Location = New-Object System.Drawing.Point(168, 282)
$speedBtn.Size = New-Object System.Drawing.Size(140, 28)
$speedBtn.FlatStyle = 'Flat'
$speedBtn.BackColor = [System.Drawing.Color]::FromArgb(40, 40, 46)
$speedBtn.ForeColor = [System.Drawing.Color]::White
$speedBtn.FlatAppearance.BorderSize = 0
$form.Controls.Add($speedBtn)

$recapBtn = New-Object System.Windows.Forms.Button
$recapBtn.Location = New-Object System.Drawing.Point(16, 316)
$recapBtn.Size = New-Object System.Drawing.Size(292, 32)
$recapBtn.FlatStyle = 'Flat'
$recapBtn.ForeColor = [System.Drawing.Color]::White
$recapBtn.FlatAppearance.BorderSize = 0
$form.Controls.Add($recapBtn)

$status = New-Object System.Windows.Forms.Label
$status.Location = New-Object System.Drawing.Point(16, 356)
$status.Size = New-Object System.Drawing.Size(292, 72)
$status.ForeColor = [System.Drawing.Color]::FromArgb(170, 170, 176)
if ($script:Settings.last_run) {
    $status.Text = "$($script:Settings.last_run)  $($script:Settings.last_result)"
} else {
    $status.Text = 'Idle. Pictures go to .grok\image-sidecar'
}
$form.Controls.Add($status)

# --- tray ---
$tray = New-Object System.Windows.Forms.NotifyIcon
if (Test-Path -LiteralPath $GrokExe) {
    $tray.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($GrokExe)
} else {
    $tray.Icon = [System.Drawing.SystemIcons]::Application
}
$tray.Text = 'Grok Image Purge'
$tray.Visible = $true
Write-TrayLog 'notify icon visible'

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miOpen = $menu.Items.Add('Open')
$miPurge = $menu.Items.Add('Purge now')
$miAuto = New-Object System.Windows.Forms.ToolStripMenuItem 'Auto every hour'
$miAuto.CheckOnClick = $true
$miAuto.Checked = $autoBox.Checked
[void]$menu.Items.Add($miAuto)
$miFolder = $menu.Items.Add('Open sidecar folder')
$miRecap = $menu.Items.Add('Pause recap upload')
$miStartup = New-Object System.Windows.Forms.ToolStripMenuItem 'Start with Windows'
$miStartup.CheckOnClick = $true
$miStartup.Checked = (Test-Path -LiteralPath $StartupLnk)
[void]$menu.Items.Add($miStartup)
[void]$menu.Items.Add('-')
$miExit = $menu.Items.Add('Exit')
$tray.ContextMenuStrip = $menu

function Show-Widget {
    Refresh-ChatList
    Place-NearTray
    $form.Show()
    $form.WindowState = 'Normal'
    $form.Activate()
}

function Set-AutoState([bool]$on) {
    $autoBox.Checked = $on
    $miAuto.Checked = $on
    $timer.Enabled = $on
    Save-Settings
    if ($on) {
        Set-Status "Auto on. Every hour: closed chats only, older than $($hoursBox.Value)h. Open chats are never touched by Auto."
        $tray.Text = "Grok Image Purge  |  auto $($hoursBox.Value)h"
    } else {
        $tray.Text = 'Grok Image Purge'
        if (-not $script:Busy) { Set-Status 'Auto off.' }
    }
}

function Run-RecapJanitor {
    if ($script:Busy) { return }
    if (-not (Test-Path -LiteralPath $PyScript)) { return }
    $script:Busy = $true
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = 'python'
        $psi.Arguments = "`"$PyScript`" --recap-janitor-only --recap-max-gb 1 --recap-hours 3 --skip-updates"
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $psi.WorkingDirectory = $ScriptDir
        $p = [System.Diagnostics.Process]::Start($psi)
        if (-not $p) { return }
        $out = $p.StandardOutput.ReadToEnd()
        $p.WaitForExit()
        $line = ($out -split "`r?`n" | Where-Object { $_ -like 'RECAP_JANITOR *' } | Select-Object -Last 1)
        if ($line) { Write-TrayLog $line }
        if ($line -match 'triggered=1' -and $line -match 'files=([1-9]\d*)') {
            Set-Status $line
            $tray.ShowBalloonTip(5000, 'Recap cleanup', $line, [Windows.Forms.ToolTipIcon]::Info)
        }
    } catch {
        Write-TrayLog "recap janitor failed: $($_.Exception.Message)"
    } finally {
        $script:Busy = $false
    }
}

function Set-Startup([bool]$on) {
    if ($on) {
        $ensure = Join-Path $ScriptDir 'ensure-grok-image-purge-tray.vbs'
        $w = New-Object -ComObject WScript.Shell
        $sc = $w.CreateShortcut($StartupLnk)
        $sc.TargetPath = "$env:WINDIR\System32\wscript.exe"
        $sc.Arguments = "//nologo `"$ensure`""
        $sc.WorkingDirectory = $ScriptDir
        $sc.WindowStyle = 7
        $sc.Save()
    } elseif (Test-Path -LiteralPath $StartupLnk) {
        Remove-Item -LiteralPath $StartupLnk -Force
    }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 60 * 60 * 1000
$timer.Enabled = [bool]$autoBox.Checked
$timer.Add_Tick({ Run-Purge -Reason 'auto' })

$listTimer = New-Object System.Windows.Forms.Timer
$listTimer.Interval = 15000
$listTimer.Enabled = $true
$listTimer.Add_Tick({ if ($form.Visible) { Refresh-ChatList } })

# Behind the scenes: if recap snapshots pass 1 GB, drop old ones even when Auto is off.
$recapTimer = New-Object System.Windows.Forms.Timer
$recapTimer.Interval = 60 * 60 * 1000
$recapTimer.Enabled = $true
$recapTimer.Add_Tick({ Run-RecapJanitor })

$recapOnce = New-Object System.Windows.Forms.Timer
$recapOnce.Interval = 12000
$recapOnce.Enabled = $true
$recapOnce.Add_Tick({ $recapOnce.Stop(); Run-RecapJanitor })

$purgeBtn.Add_Click({
    $pick = Get-SelectedChat
    if ($pick) {
        Run-Purge -Reason 'selected' -SessionId $pick.Id
    } else {
        Run-Purge -Reason 'manual'
    }
})
$testBtn.Add_Click({
    $chatList.ClearSelected()
    Update-PurgeHint
})
$chatList.Add_SelectedIndexChanged({ Update-PurgeHint })
$openBtn.Add_Click({
    New-Item -ItemType Directory -Force -Path $Sidecar | Out-Null
    Start-Process explorer.exe $Sidecar
})
$speedBtn.Add_Click({ Run-SpeedTest })
$recapBtn.Add_Click({ Set-RecapPaused (-not [bool]$script:Settings.recap_paused) })
$hoursBox.Add_ValueChanged({
    Save-Settings
    if ($autoBox.Checked) { $tray.Text = "Grok Image Purge  |  auto $($hoursBox.Value)h" }
    Update-PurgeHint
})
$autoBox.Add_CheckedChanged({ Set-AutoState $autoBox.Checked })
$liveBox.Add_CheckedChanged({ Save-Settings; Update-PurgeHint })
$miOpen.Add_Click({ Show-Widget })
$miPurge.Add_Click({
    $pick = Get-SelectedChat
    if ($pick) { Run-Purge -Reason 'selected' -SessionId $pick.Id }
    else { Run-Purge -Reason 'manual' }
})
$miAuto.Add_CheckedChanged({ if ($autoBox.Checked -ne $miAuto.Checked) { Set-AutoState $miAuto.Checked } })
$miFolder.Add_Click({
    New-Item -ItemType Directory -Force -Path $Sidecar | Out-Null
    Start-Process explorer.exe $Sidecar
})
$miRecap.Add_Click({ Set-RecapPaused (-not [bool]$script:Settings.recap_paused) })
$miStartup.Add_CheckedChanged({ Set-Startup $miStartup.Checked })
$miExit.Add_Click({
    $timer.Stop()
    $listTimer.Stop()
    $recapTimer.Stop()
    $recapOnce.Stop()
    $tray.Visible = $false
    $tray.Dispose()
    [System.Windows.Forms.Application]::Exit()
})
$tray.Add_MouseUp({
    param($src, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Show-Widget }
})
$form.Add_FormClosing({
    param($src, $e)
    if ($e.CloseReason -eq [System.Windows.Forms.CloseReason]::UserClosing) {
        $e.Cancel = $true
        $form.Hide()
        Save-Settings
    }
})

if ($autoBox.Checked) {
    $tray.Text = "Grok Image Purge  |  auto $($hoursBox.Value)h"
}
Update-RecapButton

Show-Widget
[System.Windows.Forms.Application]::Run($form)
