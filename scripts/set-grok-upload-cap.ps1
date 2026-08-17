# Cap grok.exe outbound traffic. Chat and recap share this process,
# so this is a ceiling on the whole app, not recaps alone.
# Default: 30% of 150 Mbps Starlink = 45 Mbps.
param(
    [double]$LinkMbps = 150,
    [double]$Percent = 30
)
$bits = [int64](($LinkMbps * 1000000) * ($Percent / 100.0))
if ($bits -lt 1000000) { throw 'Cap would be under 1 Mbps; aborting.' }
$existing = Get-NetQosPolicy -Name 'GrokUploadCap' -ErrorAction SilentlyContinue
if ($existing) { Remove-NetQosPolicy -Name 'GrokUploadCap' -Confirm:$false }
New-NetQosPolicy -Name 'GrokUploadCap' `
    -AppPathNameMatchCondition 'grok.exe' `
    -IPProtocolMatchCondition Both `
    -NetworkProfile All `
    -ThrottleRateActionBitsPerSecond $bits | Out-Null
Write-Host ("GrokUploadCap  grok.exe <= {0:N0} Mbps  ({1}% of {2} Mbps)" -f ($bits/1e6), $Percent, $LinkMbps)
Write-Host 'Remove with:  Remove-NetQosPolicy -Name GrokUploadCap -Confirm:$false'
