param([string]$DataRoot=(Join-Path $env:LOCALAPPDATA 'WordFlowSync'))
$ErrorActionPreference='Stop'
$DataRoot=(Resolve-Path -LiteralPath $DataRoot).Path
$marker=Join-Path $DataRoot 'wordflow.json'
if(!(Test-Path -LiteralPath $marker)){Write-Output 'WordFlow is not running.';return}
$state=Get-Content -Raw -LiteralPath $marker | ConvertFrom-Json
# Check both executable path and command line before stopping the dedicated instances.
$svc=if($state.java -gt 0){Get-CimInstance Win32_Process -Filter "ProcessId=$([int]$state.java)"}
if($svc){
    if($svc.Name -ne 'java.exe' -or !$svc.CommandLine.Contains($state.jar)){throw 'Unexpected Java process. Refusing to stop.'}
    Stop-Process -Id $svc.ProcessId -ErrorAction Stop
    Wait-Process -Id $svc.ProcessId -Timeout 12 -ErrorAction SilentlyContinue
}
$sql=Get-CimInstance Win32_Process -Filter "ProcessId=$($state.mysql)"
if($sql){
    if($sql.Name -ne 'mysqld.exe' -or !$sql.CommandLine.Contains((Join-Path $DataRoot 'mysql'))){throw 'Unexpected MySQL process. Refusing to stop.'}
    $file=Join-Path $DataRoot 'admin.dpapi'
    $savedPassword=$env:MYSQL_PWD
    $env:MYSQL_PWD=[Net.NetworkCredential]::new('',(Get-Content -LiteralPath $file|ConvertTo-SecureString)).Password
    try{
        & mysqladmin.exe --no-defaults --protocol=tcp --host=127.0.0.1 "--port=$($state.dbPort)" --user=root shutdown
        if($LASTEXITCODE){throw 'MySQL shutdown failed'}
    }finally{$env:MYSQL_PWD=$savedPassword}
}
Remove-Item -LiteralPath $marker
Write-Output 'WordFlow stopped. Data retained.'
