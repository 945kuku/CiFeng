[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Backup,
    [Parameter(Mandatory=$true)][string]$NewRoot,
    [string]$Jar,
    [int]$Port=8444,
    [int]$DbPort=33861
)
$ErrorActionPreference='Stop'
$Backup=(Resolve-Path -LiteralPath $Backup).Path
if(!(Test-Path -LiteralPath "$Backup.sha256") -or
    (Get-Content -LiteralPath "$Backup.sha256" -Raw).Trim() -ne (Get-FileHash -LiteralPath $Backup -Algorithm SHA256).Hash){
    throw 'Backup hash mismatch. Use a trusted WordFlow v1 dump and matching .sha256.'
}
if(Test-Path -LiteralPath $NewRoot){throw 'Recovery requires a NEW directory. Existing databases are never overwritten.'}
if(!(Get-Command mysql.exe -ErrorAction SilentlyContinue)){throw 'mysql.exe must be on PATH'}
$options=@{DataRoot=$NewRoot;Port=$Port;DbPort=$DbPort;CloseRegistration=$true}
if($Jar){$options.Jar=$Jar}
# Create an empty schema via Flyway in an isolated, registration-disabled loopback instance.
& (Join-Path $PSScriptRoot 'Start-WordFlow.ps1') @options
$NewRoot=(Resolve-Path -LiteralPath $NewRoot).Path
$saved=$env:MYSQL_PWD
try {
    $env:MYSQL_PWD=[Net.NetworkCredential]::new('',(Get-Content -LiteralPath "$NewRoot\app.dpapi" | ConvertTo-SecureString)).Password
    $client=(Get-Command mysql.exe).Source
    $flags=@('--no-defaults','--binary-mode=1','--local-infile=0','--protocol=tcp','--host=127.0.0.1',"--port=$DbPort",'--user=wf_app','--ssl-mode=REQUIRED','--default-character-set=utf8mb4','--database=wordflow')
    $proc=Start-Process -FilePath $client -WindowStyle Hidden -ArgumentList $flags -RedirectStandardInput $Backup -RedirectStandardError "$NewRoot\restore-error.log" -Wait -PassThru
    if($proc.ExitCode){throw "Restore failed. Check $NewRoot\restore-error.log"}
    $counts=& $client @flags --batch --skip-column-names -e "SELECT COUNT(*),(SELECT COUNT(*) FROM wf_operation),(SELECT COUNT(*) FROM wf_token),COALESCE(SUM(high_seq),0) FROM wf_user"
    if($LASTEXITCODE){throw 'Unable to verify restore.'}
    $n=$counts -split '\s+'
    if($n.Count -ne 4 -or $n[1] -ne $n[3] -or $n[2] -ne '0'){throw 'Restored counters do not match.'}
    Write-Output "Verified $($n[0]) users, $($n[1]) operations. Login tokens were not restored."
} finally {
    $env:MYSQL_PWD=$saved
    & (Join-Path $PSScriptRoot 'Stop-WordFlow.ps1') -DataRoot $NewRoot
}
Write-Output "Restore complete in $NewRoot. Start it explicitly with Start-WordFlow.ps1 -DataRoot and sign in again."
