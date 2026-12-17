$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'assets\windows\hotspot.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw '热点脚本语法错误'}
$function=$ast.Find({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Test-ConflictingSharing'},$true)
$guard=$function.Body.GetScriptBlock()
$tun=[pscustomobject]@{InterfaceIndex=29;Forwarding='Enabled'}
$physical=[pscustomobject]@{InterfaceIndex=12;Forwarding='Disabled'}
if(& $guard @($tun,$physical) 29 $false){throw '回归：热点关闭时，把 TUN 自身转发误判成其他热点'}
if(!(& $guard @($tun,$physical) 29 $true)){throw '没有阻止已开启的未受管热点'}
$physical.Forwarding='Enabled'
if(!(& $guard @($tun,$physical) 29 $false)){throw '没有阻止其他接口的已有共享'}
$tun.Forwarding='Disabled';$physical.Forwarding='Disabled'
if(& $guard @($tun,$physical) 29 $false){throw '没有共享时不应拒绝启动'}
$shape=$ast.Find({param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Read-Shape'},$true).Body.GetScriptBlock()
$session=[pscustomobject]@{privateGuid='private'}
$tun=[pscustomobject]@{ifIndex=29;InterfaceGuid='tun';Status='Up'}
$adapters=@($tun,[pscustomobject]@{ifIndex=10;InterfaceGuid='private';Status='Up'},[pscustomobject]@{ifIndex=12;InterfaceGuid='wifi';Status='Up';HardwareInterface=$true})
function Get-NetAdapter { throw 'Unexpected adapter rescan' }
function Get-NetIPInterface {
    [pscustomobject]@{InterfaceIndex=29;Forwarding='Enabled'}
    [pscustomobject]@{InterfaceIndex=10;Forwarding='Enabled'}
    $physical
}
function Get-NetIPAddress { [pscustomobject]@{IPAddress='192.168.137.1';InterfaceIndex=10} }
if(!(& $shape $adapters)){throw 'TUN sharing not recognized'}
$physical.Forwarding='Enabled'
if(& $shape $adapters){throw 'Physical forwarding not detected'}
$session.privateGuid='missing'
if(& $shape $adapters){throw 'Missing hotspot adapter not detected'}
[pscustomobject]@{Cases=7;Passed=$true;ActualFailurePatternCovered=$true}
