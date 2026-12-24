$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$root = Join-Path $env:RUNNER_TEMP 'tun-probe'
New-Item -ItemType Directory $root | Out-Null
Set-Location $root
$api = 'http://127.0.0.1:19090/configs'
$site = 'example.com'
$ip = (Resolve-DnsName $site -Type A -DnsOnly | Where-Object Type -eq 'A' | Select-Object -First 1).IPAddress
if (!$ip) { throw 'No pre-TUN IPv4 baseline' }
$key = [guid]::NewGuid().ToString('N')
$headers = @{ Authorization = "Bearer $key" }
@"
mixed-port: 17890
allow-lan: false
external-controller: 127.0.0.1:19090
secret: '$key'
log-level: info
ipv6: false
mode: rule
tun:
  enable: false
  device: FlClash
  mtu: 9000
  route-address: ["$ip/32"]
  auto-route: true
  auto-detect-interface: true
  dns-hijack: ['any:53']
dns:
  enable: true
  enhanced-mode: redir-host
  nameserver: [223.5.5.5, 119.29.29.29, 8.8.4.4, 1.0.0.1]
  append-system: true
rules: ['MATCH,DIRECT']
"@ | Set-Content config.yaml

function Switch-Tun([bool]$on) {
    $payload = @{ tun = @{ enable = $on; device = 'FlClash'; 'auto-route' = $true } } | ConvertTo-Json
    Invoke-RestMethod $api -Headers $headers -NoProxy -Method Patch -ContentType 'application/json' -Body $payload -TimeoutSec 100 | Out-Null
    Start-Sleep -Seconds 2
}

function Probe([string]$phase) {
    $route = (Find-NetRoute -RemoteIPAddress $ip | Select-Object -First 1).InterfaceAlias
    $tun = (Invoke-RestMethod $api -Headers $headers -NoProxy -TimeoutSec 8).tun.enable
    $forward = (Get-NetIPInterface -AddressFamily IPv4 -InterfaceIndex $index).Forwarding
    $status = curl.exe -4 -sS --noproxy '*' --connect-timeout 4 --max-time 6 -o NUL -w '%{http_code}' --resolve "$($site):443:$ip" "https://$site/"
    $row = "| $phase | $forward | $tun | $route | $status | $LASTEXITCODE |"
    Write-Host $row
    $row >> $env:GITHUB_STEP_SUMMARY
    if ($LASTEXITCODE -or $status -ne '200' -or $tun -ne ($route -like 'FlClash*') -or $tun -ne $phase.EndsWith('-on')) {
        $script:failed += $phase
    }
}

if ($env:PROBE_ENVIRONMENT -ne 'github-hosted') { throw 'Requires a disposable VM' }
$index = (Find-NetRoute -RemoteIPAddress $ip | Select-Object -First 1).InterfaceIndex
$nic = Get-NetIPInterface -AddressFamily IPv4 -InterfaceIndex $index -PolicyStore ActiveStore
if ($nic.Forwarding -ne 'Disabled') { throw 'Need forwarding off for the baseline' }
$failed = @()
$start = Get-Date
Write-Host ([Environment]::OSVersion.VersionString)
Write-Host (Get-FileHash $env:TEST_CORE).Hash
'| Phase | Forwarding | TUN | Selected route | Pinned HTTPS | curl |' >> $env:GITHUB_STEP_SUMMARY
'|---|---|---|---|---|---|' >> $env:GITHUB_STEP_SUMMARY
$core = Start-Process $env:TEST_CORE -ArgumentList 'run','-d','.','-c','config.yaml' -PassThru -NoNewWindow -RedirectStandardOutput out.log -RedirectStandardError err.log
try {
    for ($i = 0; $i -lt 25; $i++) {
        if ($core.HasExited) { throw "Core exit $($core.ExitCode)" }
        try {
            Invoke-RestMethod $api -Headers $headers -NoProxy -TimeoutSec 2 | Out-Null
            break
        } catch { Start-Sleep -Seconds 1 }
    }
    Probe 'baseline'
    Switch-Tun $true
    Probe 'control-on'
    Switch-Tun $false
    try {
        Set-NetIPInterface -AddressFamily IPv4 -InterfaceIndex $index -PolicyStore ActiveStore -Forwarding Enabled
        Probe 'forward-off'
        Switch-Tun $true
        Probe 'forward-on'
    } finally {
        Set-NetIPInterface -AddressFamily IPv4 -InterfaceIndex $index -PolicyStore ActiveStore -Forwarding Disabled
    }
    Probe 'restored-on'
    Switch-Tun $false
    Probe 'restored-off'
} finally {
    if (!$core.HasExited) {
        try { Switch-Tun $false } catch { Write-Warning $_.Exception.Message }
        if (!$core.HasExited) { Stop-Process -Id $core.Id -Force }
    }
    Get-Content out.log,err.log -Tail 60 | ForEach-Object { Write-Host ($_.Replace($key,'[redacted]')) }
    Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Kernel-PnP/Configuration'; StartTime=$start; Id=410,411,420} -ErrorAction SilentlyContinue |
        Where-Object Message -Match 'wintun' | Select-Object TimeCreated,Id,Message | Format-List
}
if ($failed.Count) { throw "Failed phases: $failed" }
