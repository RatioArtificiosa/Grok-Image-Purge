# Twice-daily: measure this PC's uplink, cap recaps at 30% of upload.
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$st = Join-Path $here 'speedtest.exe'
$cap = Join-Path $here 'set-grok-gcs-cap.ps1'
$up = 15.0
if (Test-Path -LiteralPath $st) {
    $raw = & $st --accept-license --accept-gdpr --format=json --progress=no 2>$null
    $line = ($raw | Where-Object { $_ -match '^\s*\{' } | Select-Object -Last 1)
    if ($line) {
        $j = $line | ConvertFrom-Json
        $up = [math]::Round(($j.upload.bandwidth * 8) / 1e6, 1)
        if ($up -lt 3) { $up = 3 }
    }
}
& $cap -LinkMbps $up -Percent 30
Write-Host "applied 30% of measured upload ${up} Mbps"
