[CmdletBinding()]
param(
    [string]$DataRoot=(Join-Path $env:LOCALAPPDATA 'WordFlowSync'),
    [string]$OutputDir
)
$ErrorActionPreference='Stop'
$DataRoot=(Resolve-Path -LiteralPath $DataRoot).Path
if(!$OutputDir){$OutputDir=Join-Path $DataRoot 'backups'}
$state=Get-Content -LiteralPath (Join-Path $DataRoot 'wordflow.json') -Raw | ConvertFrom-Json
$sql=Get-CimInstance Win32_Process -Filter "ProcessId=$([int]$state.mysql)"
if(!$sql -or $sql.Name -ne 'mysqld.exe' -or !$sql.CommandLine.Contains((Join-Path $DataRoot 'mysql'))){
    throw 'Start this dedicated WordFlow instance before backing up.'
}
New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null
$OutputDir=(Resolve-Path -LiteralPath $OutputDir).Path
$path=Join-Path $OutputDir ("wordflow-v1-"+(Get-Date -Format 'yyyyMMdd-HHmmss-fff')+'.sql')
if(Test-Path -LiteralPath $path){throw 'Backup already exists.'}
$temp=$path+'.part'
$saved=$env:MYSQL_PWD
try {
    $env:MYSQL_PWD=[Net.NetworkCredential]::new('',(Get-Content -LiteralPath "$DataRoot\app.dpapi" | ConvertTo-SecureString)).Password
    # Data-only dump. Keep accounts and operations, never copy login tokens or database secrets.
    & mysqldump.exe --no-defaults --protocol=tcp --host=127.0.0.1 "--port=$($state.dbPort)" --user=wf_app --ssl-mode=REQUIRED --single-transaction --quick --compact --complete-insert --default-character-set=utf8mb4 --skip-triggers --no-tablespaces --no-create-info --set-gtid-purged=OFF "--result-file=$temp" wordflow wf_user wf_operation
    if($LASTEXITCODE){throw 'The database dump did not complete.'}
    $stream=[IO.File]::Open($path,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write)
    try {
        $header=[Text.Encoding]::ASCII.GetBytes("SET NAMES utf8mb4;$([char]10)START TRANSACTION;$([char]10)")
        $stream.Write($header,0,$header.Length)
        $body=[IO.File]::OpenRead($temp)
        try { $body.CopyTo($stream) } finally { $body.Dispose() }
        $footer=[Text.Encoding]::ASCII.GetBytes("$([char]10)COMMIT;$([char]10)")
        $stream.Write($footer,0,$footer.Length)
    } finally { $stream.Dispose() }
    (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash | Set-Content -LiteralPath "$path.sha256" -Encoding ascii
    Write-Output $path
} finally {
    $env:MYSQL_PWD=$saved
    if(Test-Path -LiteralPath $temp){Remove-Item -LiteralPath $temp -Force}
}
