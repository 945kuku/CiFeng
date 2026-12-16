# Integration-only binaries. Use scripts/release.ps1 to return to the production entry point.
[CmdletBinding()]
param([string]$Serial='emulator-5574')
$ErrorActionPreference='Stop'
. "$PSScriptRoot\env.ps1"
. "$PSScriptRoot\signing.ps1"
if($Serial -notmatch '^emulator-\d+$' -or (& adb.exe -s $Serial emu avd name) -notcontains 'WordFlow_API36'){throw 'Start the dedicated WordFlow_API36 AVD.'}
$service=Join-Path $WordFlowRoot '.local\relay-service'
$server=Join-Path $WordFlowRoot 'deploy\windows'
$configuration=Join-Path $WordFlowRoot '.local\relay.json'
& "$server\Start-WordFlow.ps1" -DataRoot $service -Emulator -Port 18447 -DbPort 33871
try {
    $data=@{
        RELAY_USER="test_$([Guid]::NewGuid().ToString('N').Substring(0,12))"
        RELAY_PASS=[Guid]::NewGuid().ToString('N')
        RELAY_PEM=[Convert]::ToBase64String([IO.File]::ReadAllBytes("$service\public-127.0.0.1-avd.pem"))
        RELAY_URL='https://127.0.0.1:18447'
    }
    [IO.File]::WriteAllText($configuration,($data|ConvertTo-Json))
    Push-Location "$WordFlowRoot\client"
    try {
        & dart.bat format test/relay.dart
        & flutter.bat build windows --release --no-pub --target=test/relay.dart --dart-define-from-file=../.local/relay.json
        if($LASTEXITCODE){throw 'Windows relay build failed'}
        & flutter.bat build apk --release --no-pub --target-platform android-x64 --target=test/relay.dart --dart-define-from-file=../.local/relay.json
        if($LASTEXITCODE){throw 'Android relay build failed'}
    } finally {Pop-Location}
    & "$PSScriptRoot\run-relay.ps1" -Serial $Serial
} finally {
    & "$server\Stop-WordFlow.ps1" -DataRoot $service
}
