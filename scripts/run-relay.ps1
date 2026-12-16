# 仅操作指定的本地测试模拟器和独立测试入口。先按 tests/README.md 编译两个 relay 目标。
param([string]$Serial='emulator-5574')
$ErrorActionPreference='Stop'
. "$PSScriptRoot\env.ps1"
if($Serial -notmatch '^emulator-\d+$'){throw 'Only a local test emulator can run this harness'}
$testDir=Join-Path $WordFlowRoot '.local'
$service=Join-Path $testDir 'relay-service'
$server=Join-Path $WordFlowRoot 'deploy\windows'
$stopped=$false
$restarted=$false
$desktop=Join-Path $WordFlowRoot 'client\build\windows\x64\runner\Release\wordflow.exe'
$android=Join-Path $WordFlowRoot 'client\build\app\outputs\flutter-apk\app-release.apk'
if(!(Test-Path -LiteralPath "$testDir\relay.json")){throw 'Missing relay configuration'}
$avd=& adb.exe -s $Serial emu avd name
if($avd -notcontains 'WordFlow_API36'){throw 'Unexpected AVD'}
& adb.exe -s $Serial install -r $android
if($LASTEXITCODE){throw 'Install failed'}
$start=(& adb.exe -s $Serial shell 'date "+%m-%d %H:%M:%S.000"').Trim()
& adb.exe -s $Serial shell am start -W -n cn.wordflow.wordflow/.MainActivity
Set-Content -LiteralPath "$testDir\relay.log" -Value '' -Encoding ascii
$process=Start-Process -FilePath $desktop -WorkingDirectory $testDir -WindowStyle Hidden -PassThru
for($n=0;$n -lt 120;$n++){
    Start-Sleep -Seconds 2
    $mobile=(& adb.exe -s $Serial logcat -d -T $start -s flutter:I AndroidRuntime:E | Select-String 'WFRelay|FATAL EXCEPTION' | ForEach-Object Line)
    $mobile | Set-Content -LiteralPath "$testDir\mobile-relay.log" -Encoding utf8
    $pc=Get-Content -LiteralPath "$testDir\relay.log"
    if(!$stopped -and ($pc -match 'READY_FOR_OUTAGE') -and ($mobile -match 'READY_FOR_OUTAGE')){
        & "$server\Stop-WordFlow.ps1" -DataRoot $service
        $stopped=$true
        Write-Output 'Both clients ready. Dedicated HTTPS endpoint is down.'
    }
    if($stopped -and !$restarted -and ($pc -match 'OFFLINE_PERSISTED') -and ($mobile -match 'OFFLINE_PERSISTED')){
        & "$server\Start-WordFlow.ps1" -DataRoot $service -Emulator -Port 18447 -DbPort 33871
        $restarted=$true
        Write-Output 'Both clients wrote offline and reopened SQLite. Endpoint is back.'
    }
    if($mobile -match 'WFRelay FAIL' -or $pc -match '^FAIL'){break}
    if($process.HasExited -and (($mobile -match 'WFRelay (PASS|FAIL)') -or $process.ExitCode -ne 0)){break}
}
$pc=Get-Content -LiteralPath "$testDir\relay.log"
$pc
$mobile
$left=($pc | Where-Object { $_ -match '^CONVERGED' } | Select-Object -Last 1)
$right=($mobile | Where-Object { $_ -match 'CONVERGED' }|Select-Object -Last 1) -replace '^.*WFRelay ',''
if(!$restarted -or !$left -or $left -ne $right -or !($mobile -match 'WFRelay PASS') -or !($pc -match '^PASS')){throw 'Relay did not converge'}
Write-Output 'PASS Android <-> Windows (equal schedules, counters and conflict resolution)'
