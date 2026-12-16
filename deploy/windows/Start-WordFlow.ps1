[CmdletBinding()]
param(
    [string]$DataRoot=(Join-Path $env:LOCALAPPDATA 'WordFlowSync'),
    [string]$Jar,
    [ValidateRange(1024,65535)][int]$DbPort=33860,
    [ValidateRange(1024,65535)][int]$Port=8443,
    [string]$Address='127.0.0.1',
    [switch]$CloseRegistration,
    [switch]$Emulator
)
$ErrorActionPreference='Stop'
if(!$PSBoundParameters.ContainsKey('Jar')){
    $Jar=Join-Path $PSScriptRoot 'wordflow-server-1.0.0.jar'
    if(!(Test-Path -LiteralPath $Jar)){
        $Jar=Join-Path $PSScriptRoot '..\..\server\target\wordflow-server-1.0.0.jar'
    }
}
$Jar=(Resolve-Path -LiteralPath $Jar).Path
if($Port -eq $DbPort){throw 'Use different service and database ports.'}
if($Address -notmatch '^(127\.0\.0\.1|10\.\d+\.\d+\.\d+|192\.168\.\d+\.\d+|172\.(1[6-9]|2\d|3[01])\.\d+\.\d+)$'){
    throw 'Choose 127.0.0.1 or a private IPv4 address on this computer.'
}
$ip=[Net.IPAddress]::Parse($Address)
if($ip.ToString() -ne $Address){throw 'Check IPv4 address'}
$javaBin=if($env:JAVA_HOME){Join-Path $env:JAVA_HOME 'bin'}elseif(Test-Path 'C:\Program Files\Java\jdk-25.0.2\bin'){'C:\Program Files\Java\jdk-25.0.2\bin'}else{Split-Path (Get-Command java.exe).Source}
$mysql=(Get-Command mysqld.exe).Source
$mysqlRoot=Split-Path (Split-Path $mysql)
if(!((Get-Item -LiteralPath $mysql).VersionInfo.ProductVersion -match '^8\.')){
    throw 'Use MySQL 8.x on PATH. This script is tested with MySQL 8.4.'
}
foreach($tool in @('mysql.exe','mysqladmin.exe','curl.exe')){
    if(!(Get-Command $tool -ErrorAction SilentlyContinue)){throw "Missing $tool on PATH"}
}
$java=Join-Path $javaBin 'java.exe'
$keytool=Join-Path $javaBin 'keytool.exe'
if(!(Test-Path $keytool)){throw 'Set JAVA_HOME to a JDK 21 or 25 installation'}
New-Item -ItemType Directory -Path $DataRoot -Force | Out-Null
$DataRoot=(Resolve-Path -LiteralPath $DataRoot).Path
$database=Join-Path $DataRoot 'mysql'
$marker=Join-Path $DataRoot 'wordflow.json'
$owner=Join-Path $DataRoot '.wordflow-data'
$ready=Join-Path $DataRoot 'initialized'
# Never initialize or change credentials in an unrelated data directory.
if((Get-Item -Force -LiteralPath $DataRoot).Attributes -band [IO.FileAttributes]::ReparsePoint){
    throw 'Choose a local directory, not a junction or symlink.'
}
if(!(Test-Path -LiteralPath $owner)){
    $legacy=(Test-Path -LiteralPath $ready) -and ((Get-Content -LiteralPath $ready -Raw).Trim() -eq 'wordflow') -and
            (Test-Path -LiteralPath "$DataRoot\admin.dpapi") -and (Test-Path -LiteralPath "$DataRoot\app.dpapi")
    if(!$legacy -and (Get-ChildItem -LiteralPath $DataRoot -Force | Select-Object -First 1)){
        throw 'Choose an empty data directory or an existing WordFlow Sync directory.'
    }
    Set-Content -LiteralPath $owner -Value 'WordFlowSync-v1' -Encoding ascii
}
if((Get-Content -LiteralPath $owner -Raw).Trim() -ne 'WordFlowSync-v1'){throw 'Invalid data directory.'}
if(Test-Path -LiteralPath $database){
    if((Get-Item -Force -LiteralPath $database).Attributes -band [IO.FileAttributes]::ReparsePoint){
        throw 'Refusing to start MySQL from a junction or symlink.'
    }
    foreach($secret in @('admin','app','tls')){
        if(!(Test-Path -LiteralPath "$DataRoot\$secret.dpapi")){throw "Missing $secret.dpapi. Restore the original data directory."}
    }
}elseif(Test-Path -LiteralPath $ready){throw 'Missing database. Restore the original directory.'}
if(Test-Path $marker){
    $running=Get-Content -LiteralPath $marker -Raw | ConvertFrom-Json
    if(($running.java -gt 0 -and (Get-Process -Id $running.java -ErrorAction SilentlyContinue)) -or ($running.mysql -gt 0 -and (Get-Process -Id $running.mysql -ErrorAction SilentlyContinue))){
        throw 'WordFlow is already running. Stop it with Stop-WordFlow.ps1 first.'
    }
}
function New-WordFlowSecret([string]$Name) {
    $file=Join-Path $DataRoot "$Name.dpapi"
    if(!(Test-Path -LiteralPath $file)){
        $bytes=New-Object byte[] 32
        [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
        $plain=([BitConverter]::ToString($bytes)).Replace('-','')+'a1!'
        ConvertTo-SecureString $plain -AsPlainText -Force | ConvertFrom-SecureString | Set-Content -LiteralPath $file -Encoding ascii
    }
    return [Net.NetworkCredential]::new('',(Get-Content -LiteralPath $file | ConvertTo-SecureString)).Password
}
function Wait-WordFlowDatabase([int]$Number,[Diagnostics.Process]$Process){
    # A TCP socket may be listening before mysqld consumes --init-file.
    # Readiness requires an authenticated TLS query with the application's credentials.
    $previous=$env:MYSQL_PWD
    try {
        $env:MYSQL_PWD=$env:WF_DB_PASSWORD
        for($i=0;$i -lt 90;$i++){
            if($Process.HasExited){throw "MySQL stopped. See $DataRoot\mysql-error.log"}
            $validation=$null
            try { $validation=& mysql.exe --no-defaults --protocol=tcp --host=127.0.0.1 "--port=$Number" --ssl-mode=REQUIRED --connect-timeout=2 --user=wf_app --database=wordflow --batch --skip-column-names --execute="SELECT 1" 2>$null } catch { $validation=$null }
            if($LASTEXITCODE -eq 0 -and $validation -eq '1'){return}
            Start-Sleep -Milliseconds 450
        }
        throw "MySQL did not accept a WordFlow login. Check $DataRoot\mysql-error.log."
    } finally {$env:MYSQL_PWD=$previous}
}
foreach($pair in @(@('127.0.0.1',$DbPort),@($Address,$Port))){
    $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Parse($pair[0]),$pair[1])
    try{$listener.Start()}finally{$listener.Stop()}
}
$prior=@{}
foreach($key in @('WF_DB_USER','WF_DB_PASSWORD','WF_DB_URL','WF_BIND','WF_PORT','WF_REGISTRATION','SERVER_SSL_ENABLED','SERVER_SSL_KEY_STORE_PASSWORD','SERVER_SSL_KEY_STORE_TYPE','SERVER_SSL_KEY_STORE')){
    $prior[$key]=[Environment]::GetEnvironmentVariable($key,'Process')
}
$setup=$null
$started=$false
try {
$env:WF_DB_USER='wf_app'
$env:WF_DB_PASSWORD=New-WordFlowSecret 'app'
$rootPass=New-WordFlowSecret 'admin'
$env:WF_DB_URL="jdbc:mysql://127.0.0.1:$DbPort/wordflow?connectionTimeZone=UTC&characterEncoding=utf8&sslMode=REQUIRED"
$env:WF_BIND=$Address
$env:WF_PORT="$Port"
$env:WF_REGISTRATION=if($CloseRegistration){'false'}else{'true'}
$env:SERVER_SSL_ENABLED='true'
$env:SERVER_SSL_KEY_STORE_PASSWORD=New-WordFlowSecret 'tls'
$env:SERVER_SSL_KEY_STORE_TYPE='PKCS12'
$hostTag=if($Emulator){"$Address-avd"}else{$Address}
$cert=Join-Path $DataRoot "public-$hostTag.pem"
$private=Join-Path $DataRoot "https-$hostTag.p12"
$env:SERVER_SSL_KEY_STORE=([System.Uri]::new($private)).AbsoluteUri
if(!(Test-Path -LiteralPath $private)){
    $san='SAN=dns:localhost,ip:127.0.0.1'
    if($Address -ne '127.0.0.1'){$san+=",ip:$Address"}
    if($Emulator){$san+=',ip:10.0.2.2'}
    & $keytool -genkeypair -alias wordflow -keyalg RSA -keysize 3072 -validity 730 -storetype PKCS12 -keystore $private -storepass:env SERVER_SSL_KEY_STORE_PASSWORD -dname "CN=WordFlow Local" -ext $san
    if($LASTEXITCODE){throw 'Certificate creation failed'}
}
& $keytool -exportcert -alias wordflow -rfc -file $cert -keystore $private -storepass:env SERVER_SSL_KEY_STORE_PASSWORD
if($LASTEXITCODE){throw 'Certificate export failed'}
$public=[System.Security.Cryptography.X509Certificates.X509Certificate2]::new($cert)
try {
    $hash=[System.Security.Cryptography.SHA256]::Create()
    try { $fingerprint=([BitConverter]::ToString($hash.ComputeHash($public.RawData))).Replace('-','') }
    finally { $hash.Dispose() }
} finally { $public.Dispose() }
$mysqlArgs=@('--no-defaults',"--basedir=`"$mysqlRoot`"","--datadir=`"$database`"","--log-error=`"$DataRoot\mysql-error.log`"")
if(!(Test-Path -LiteralPath $database)){
    New-Item -ItemType Directory -Path $database | Out-Null
    $init=Start-Process -FilePath $mysql -WindowStyle Hidden -ArgumentList ($mysqlArgs+@('--initialize-insecure')) -Wait -PassThru
    if($init.ExitCode){throw "MySQL initialization failed: $DataRoot\mysql-error.log"}
}
$mysqlArgs+=@('--bind-address=127.0.0.1',"--port=$DbPort",'--mysqlx=OFF','--character-set-server=utf8mb4','--innodb-buffer-pool-size=64M','--max-connections=40')
$setup=Join-Path $DataRoot 'first-start.sql'
if(!(Test-Path -LiteralPath $ready)){
    @(
      "ALTER USER 'root'@'localhost' IDENTIFIED BY '$rootPass';",
      'CREATE DATABASE IF NOT EXISTS wordflow CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;',
      "CREATE USER IF NOT EXISTS 'wf_app'@'127.0.0.1' IDENTIFIED BY '$env:WF_DB_PASSWORD';",
      "GRANT SELECT,INSERT,UPDATE,DELETE,CREATE,ALTER,INDEX,REFERENCES ON wordflow.* TO 'wf_app'@'127.0.0.1';"
    ) | Set-Content -LiteralPath $setup -Encoding ascii
    $mysqlArgs+="--init-file=`"$setup`""
}
    $sql=Start-Process -FilePath $mysql -WindowStyle Hidden -ArgumentList $mysqlArgs -PassThru
    @{mysql=$sql.Id;java=-1;port=$Port;dbPort=$DbPort;jar=$Jar} | ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding utf8
    $started=$true
    Wait-WordFlowDatabase $DbPort $sql
    if(Test-Path -LiteralPath $setup){Remove-Item -LiteralPath $setup -Force}
    $svc=Start-Process -FilePath $java -WindowStyle Hidden -ArgumentList @('-Xms64m','-Xmx384m','-jar',"`"$Jar`"") -PassThru -WorkingDirectory $DataRoot -RedirectStandardOutput "$DataRoot\service.log" -RedirectStandardError "$DataRoot\service-error.log"
    @{mysql=$sql.Id;java=$svc.Id;port=$Port;dbPort=$DbPort;jar=$Jar} | ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding utf8
    $ok=$false
    for($i=0;$i -lt 100;$i++){
        if($svc.HasExited){break}
        $body=& curl.exe -s --noproxy '*' --max-time 2 --cacert $cert "https://${Address}:$Port/api/health"
        if(!$LASTEXITCODE -and $body -match '"protocol":1'){$ok=$true;break}
        Start-Sleep -Milliseconds 600
    }
    if(!$ok){throw "HTTPS health check failed. See $DataRoot\service.log and mysql-error.log"}
    Set-Content -LiteralPath $ready -Encoding ascii -Value 'wordflow'
    Write-Output "Ready https://${Address}:$Port   Public certificate: $cert"
    Write-Output "Certificate SHA-256: $fingerprint"
    Write-Output "Data and logs: $DataRoot"
    Write-Output "Registration: $env:WF_REGISTRATION. Run Stop-WordFlow.ps1 before moving or upgrading."
} catch {
    if($started){
        try { & (Join-Path $PSScriptRoot 'Stop-WordFlow.ps1') -DataRoot $DataRoot }
        catch { Write-Warning "Automatic stop failed. Check $marker and the logs." }
    }
    throw
} finally {
    if($setup -and (Test-Path -LiteralPath $setup)){Remove-Item -LiteralPath $setup -Force}
    foreach($key in $prior.Keys){[Environment]::SetEnvironmentVariable($key,$prior[$key],'Process')}
}
