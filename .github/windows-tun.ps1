$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$root = Join-Path $env:RUNNER_TEMP 'tun-probe'
New-Item -ItemType Directory $root | Out-Null
Set-Location $root
$api = 'http://127.0.0.1:19090/configs'
$site = 'github.com'
$ip = (Resolve-DnsName $site -Type A -DnsOnly | Where-Object Type -eq 'A' | Select-Object -First 1).IPAddress
if (!$ip) { throw 'No pre-TUN IPv4 baseline' }
$key = [guid]::NewGuid().ToString('N')
$headers = @{ Authorization = "Bearer $key" }
$profileText = @"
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
  auto-route: true
  auto-detect-interface: true
  route-exclude-address: ['0.0.0.0/8','10.0.0.0/8','127.0.0.0/8','169.254.0.0/16','172.16.0.0/12','192.168.0.0/16','224.0.0.0/4','255.255.255.255/32','fc00::/7','fe80::/10','ff00::/8']
  dns-hijack: ['any:53']
dns:
  enable: true
  enhanced-mode: fake-ip
  nameserver: ['https://doh.pub/dns-query', 'https://dns.alidns.com/dns-query']
rules: ['MATCH,DIRECT']
"@
$profileText | Set-Content config.yaml

function Switch-Tun([bool]$on) {
    $payload = @{ tun = @{ enable = $on; device = 'FlClash'; 'auto-route' = $true } } | ConvertTo-Json
    Invoke-RestMethod $api -Headers $headers -NoProxy -Method Patch -ContentType 'application/json' -Body $payload -TimeoutSec 100 | Out-Null
    Start-Sleep -Seconds 2
}

function Request-Code([string[]]$options) {
    $code = curl.exe -4 -sS --max-time 10 --connect-timeout 7 -o NUL -w '%{http_code}' @options "https://$site/robots.txt"
    if ($LASTEXITCODE) { return "curl:$LASTEXITCODE" }
    return "$code"
}

function Measure-Phase([string]$label, [bool]$expected) {
    $state = (Invoke-RestMethod $api -Headers $headers -NoProxy -TimeoutSec 8).tun
    $adapter = @(Get-NetAdapter -IncludeHidden | Where-Object { $_.Name -like 'FlClash*' -and $_.Status -eq 'Up' })
    $route = (Find-NetRoute -RemoteIPAddress $ip -ErrorAction SilentlyContinue | Select-Object -First 1).InterfaceAlias
    $path = $route -like 'FlClash*'
    Write-Host "$label state=$($state.enable) device=$($state.device) adapter=$($adapter.Count) route=$route"
    if ($adapter.Count) {
        Get-DnsClientServerAddress -InterfaceIndex $adapter[0].ifIndex -AddressFamily IPv4 | Format-List ServerAddresses | Out-Host
        Write-Host "Routes: $(@(Get-NetRoute -InterfaceIndex $adapter[0].ifIndex -AddressFamily IPv4).Count)"
    }
    Clear-DnsClientCache
    $fixed = Request-Code @('--noproxy','*','--resolve',"$($site):443:$ip")
    $dns = 'failed'
    try {
        $answer = Resolve-DnsName $site -Type A -DnsOnly -QuickTimeout | Where-Object Type -eq 'A' | Select-Object -First 1
        if ($answer.IPAddress) { $dns = $answer.IPAddress }
    } catch { Write-Host $_.Exception.Message }
    $normal = Request-Code @('--noproxy','*')
    $proxy = Request-Code @('--proxy','http://127.0.0.1:17890')
    $row = "| $label | $($state.enable) | $($adapter.Count) | $route | $fixed | $dns | $normal | $proxy |"
    Write-Host $row
    $row >> $env:GITHUB_STEP_SUMMARY
    if ($state.enable -ne $expected -or [bool]$adapter.Count -ne $expected -or $path -ne $expected -or
        $dns -eq 'failed' -or @($fixed,$normal,$proxy) -match '^(curl:|000|502|503|504)') {
        $script:failed += $label
    }
}

$failed = @()
$start = Get-Date
Write-Host ([Environment]::OSVersion.VersionString)
Write-Host (Get-FileHash $env:TEST_CORE).Hash
'| Phase | API | Up | Selected route | Pinned HTTPS | DNS A | HTTPS | HTTP proxy |' >> $env:GITHUB_STEP_SUMMARY
'|---|---|---|---|---|---|---|---|' >> $env:GITHUB_STEP_SUMMARY
$core = Start-Process $env:TEST_CORE -ArgumentList 'run','-d','.','-c','config.yaml' -PassThru -NoNewWindow -RedirectStandardOutput out.log -RedirectStandardError err.log
try {
    for ($i = 0; $i -lt 25; $i++) {
        if ($core.HasExited) { throw "Core exit $($core.ExitCode)" }
        try {
            Invoke-RestMethod $api -Headers $headers -NoProxy -TimeoutSec 2 | Out-Null
            break
        } catch { Start-Sleep -Seconds 1 }
    }
    foreach ($scenario in 'release-dns','main-dns','local-socks') {
        if ($scenario -ne 'release-dns') {
            $profileText = $profileText.Replace("  nameserver: ['https://doh.pub/dns-query', 'https://dns.alidns.com/dns-query']", @'
  fake-ip-range: 28.0.0.0/8
  nameserver: [223.5.5.5, 119.29.29.29, 8.8.4.4, 1.0.0.1]
  append-system: true
'@)
            if ($scenario -eq 'local-socks') {
                $profileText = $profileText.Replace("rules: ['MATCH,DIRECT']", @'
listeners:
  - {name: local-exit, type: socks, listen: 127.0.0.1, port: 18888, proxy: DIRECT}
proxies:
  - {name: local-node, type: socks5, server: 127.0.0.1, port: 18888}
rules: ['IN-NAME,local-exit,DIRECT', 'MATCH,local-node']
'@)
            }
            $reload = @{ payload = $profileText } | ConvertTo-Json
            Invoke-RestMethod $api -Headers $headers -NoProxy -Method Put -ContentType 'application/json' -Body $reload -TimeoutSec 50 | Out-Null
        }
        Measure-Phase "$scenario baseline" $false
        Switch-Tun $true
        Measure-Phase "$scenario on" $true
        Switch-Tun $false
        Measure-Phase "$scenario off" $false
    }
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
