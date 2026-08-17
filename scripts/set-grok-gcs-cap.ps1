# Throttle ONLY the recap/GCS pipeline (storage.googleapis.com),
# not chat (cli-chat-proxy.grok.com / api.x.ai on Cloudflare 104.18.x).
param(
    [double]$LinkMbps = 15,
    [double]$Percent = 30,
    [switch]$Pause
)
# Starlink download can be ~150 Mbps; USB/home uplink here is ~15 Mbps.
# This cap is a fixed ceiling, not a live % of whatever the stick has right now.
if ($Pause) {
    $bits = 800000
} else {
    $bits = [int64](($LinkMbps * 1000000) * ($Percent / 100.0))
    if ($bits -lt 500000) { $bits = 500000 }
}

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$cachePath = Join-Path $here 'gcs-ip-cache.txt'

# Storage-ish ranges. Never 104.18.0.0/16 or 2606:4700::/32 (Cloudflare chat).
# 192.178/16 is where storage.googleapis.com resolves today (2026-08).
# 142.250/15 also answers storage.googleapis.com. 172.217 is general Google web
# and is QoS-only so Chrome is not hard-blocked on Pause.
$staticQos = @(
    '34.3.0.0/16',
    '34.144.0.0/16',
    '34.149.0.0/16',
    '34.153.0.0/16',
    '35.186.0.0/16',
    '35.190.0.0/16',
    '104.154.0.0/16',
    '142.250.0.0/15',
    '172.217.0.0/16',
    '192.178.0.0/16',
    '2607:f8b0::/32'
)

# Pause firewall: storage-ish only. Do not block 142.250 or 172.217 (Chrome Google).
$staticBlock = @(
    '34.3.0.0/16',
    '34.144.0.0/16',
    '34.149.0.0/16',
    '34.153.0.0/16',
    '35.186.0.0/16',
    '35.190.0.0/16',
    '104.154.0.0/16',
    '192.178.0.0/16'
)

function Get-CachedPrefixes {
    if (-not (Test-Path -LiteralPath $cachePath)) { return @() }
    try {
        return @(
            Get-Content -LiteralPath $cachePath -Encoding UTF8 |
                Where-Object { $_ -match '^\d|^[0-9a-fA-F:]+/' }
        )
    } catch { return @() }
}

function Get-LiveStoragePrefixes {
    $found = New-Object System.Collections.Generic.List[string]
    foreach ($hostName in @('storage.googleapis.com', 'storage.l.googleusercontent.com')) {
        try {
            Resolve-DnsName $hostName -ErrorAction Stop | ForEach-Object {
                if ($_.Type -eq 'A' -and $_.IPAddress) {
                    [void]$found.Add("$($_.IPAddress)/32")
                } elseif ($_.Type -eq 'AAAA' -and $_.IPAddress) {
                    [void]$found.Add("$($_.IPAddress)/128")
                }
            }
        } catch {}
    }
    return @($found)
}

$live = @(Get-LiveStoragePrefixes)
if ($live.Count -gt 0) {
    ($live | Select-Object -Unique) | Set-Content -LiteralPath $cachePath -Encoding UTF8
} else {
    $live = @(Get-CachedPrefixes)
}

$prefixes = @($staticQos + $live | Select-Object -Unique)

Get-NetQosPolicy -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -eq 'GrokUploadCap' -or $_.Name -like 'GrokGcsCap_*' } |
    ForEach-Object { Remove-NetQosPolicy -Name $_.Name -Confirm:$false }

Get-NetFirewallRule -ErrorAction SilentlyContinue |
    Where-Object { $_.DisplayName -like 'GrokGcsBlock*' } |
    ForEach-Object { Remove-NetFirewallRule -Name $_.Name -Confirm:$false }

$i = 0
foreach ($pfx in $prefixes) {
    $i++
    $name = 'GrokGcsCap_{0:D2}' -f $i
    New-NetQosPolicy -Name $name `
        -IPDstPrefixMatchCondition $pfx `
        -IPProtocolMatchCondition Both `
        -NetworkProfile All `
        -ThrottleRateActionBitsPerSecond $bits | Out-Null
}

# GIP-01: Pause also blocks today's storage IPs (not Cloudflare, not general Google web).
if ($Pause) {
    $block = @($staticBlock + $live | Select-Object -Unique)
    $j = 0
    foreach ($pfx in $block) {
        $j++
        New-NetFirewallRule -DisplayName "GrokGcsBlock_$j" `
            -Direction Outbound -Action Block -RemoteAddress $pfx `
            -Protocol Any -Profile Any -ErrorAction SilentlyContinue | Out-Null
    }
}

if ($Pause) {
    Write-Host 'Grok GCS/recap PAUSED  firewall + ~0.8 Mbps QoS  (chat on Cloudflare is not capped)'
} else {
    Write-Host ("Grok GCS/recap cap  {0:N1} Mbps  (fixed {1}% of {2} Mbps uplink)" -f ($bits/1e6), $Percent, $LinkMbps)
}
Write-Host ("QoS prefixes {0}  live DNS {1}  cached={2}" -f $prefixes.Count, $live.Count, (Test-Path -LiteralPath $cachePath))
Write-Host 'Chat (grok.com / api.x.ai / Cloudflare) is not in this list.'
Write-Host 'Remove with:  Get-NetQosPolicy | ? Name -like GrokGcsCap_* | % { Remove-NetQosPolicy $_.Name -Confirm:$false }'
