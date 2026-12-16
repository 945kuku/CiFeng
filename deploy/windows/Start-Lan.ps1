[CmdletBinding()]
param([switch]$CloseRegistration)
$ErrorActionPreference='Stop'
$choices=@(Get-NetIPAddress -AddressFamily IPv4 -AddressState Preferred |
   Where-Object { $_.IPAddress -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)' })
if(!$choices.Count){throw 'Connect the PC to a private home network first.'}
Write-Host 'Choose the private Wi-Fi or Ethernet adapter shared by your phone.'
for($i=0;$i -lt $choices.Count;$i++){
    Write-Host " [$($i+1)] $($choices[$i].InterfaceAlias)  $($choices[$i].IPAddress)"
}
$choice=Read-Host 'Adapter number (Enter cancels)'
if(!$choice){return}
if($choice -notmatch '^\d+$' -or [int]$choice -lt 1 -or [int]$choice -gt $choices.Count){throw 'Invalid adapter number'}
$address=$choices[[int]$choice-1].IPAddress
& (Join-Path $PSScriptRoot 'Start-WordFlow.ps1') -Address $address -CloseRegistration:$CloseRegistration
