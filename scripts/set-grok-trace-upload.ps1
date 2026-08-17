# Toggle [telemetry] trace_upload in ~/.grok/config.toml and user env.
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('off', 'on')]
    [string]$Mode
)
$cfg = Join-Path $env:USERPROFILE '.grok\config.toml'
if (-not (Test-Path -LiteralPath $cfg)) { throw "Missing $cfg" }
$want = ($Mode -eq 'on')
$text = [IO.File]::ReadAllText($cfg)
if ($text -match '(?m)^\[telemetry\]') {
    if ($text -match '(?m)^trace_upload\s*=') {
        $text = [regex]::Replace($text, '(?m)^trace_upload\s*=\s*(true|false)', "trace_upload = $($want.ToString().ToLower())")
    } else {
        $text = [regex]::Replace($text, '(?m)^\[telemetry\]\s*', "[telemetry]`r`ntrace_upload = $($want.ToString().ToLower())`r`n")
    }
} else {
    if (-not $text.EndsWith("`n")) { $text += "`r`n" }
    $text += "`r`n[telemetry]`r`ntrace_upload = $($want.ToString().ToLower())`r`n"
}
$utf8 = New-Object System.Text.UTF8Encoding $false
[IO.File]::WriteAllText($cfg, $text, $utf8)
$envVal = $(if ($want) { '1' } else { '0' })
[Environment]::SetEnvironmentVariable('GROK_TELEMETRY_TRACE_UPLOAD', $envVal, 'User')
Write-Host "trace_upload=$($want.ToString().ToLower())  env=GROK_TELEMETRY_TRACE_UPLOAD=$envVal"
