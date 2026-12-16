#requires -Version 7.0
[CmdletBinding()]
param([switch]$Offline)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\env.ps1"
Push-Location $WordFlowRoot
try {
    New-Item -ItemType Directory -Force .local | Out-Null
    function Invoke-WordFlowBuildStep([string]$Name,[scriptblock]$Run){
        Write-Host "WordFlow / $Name"
        $path=Join-Path $WordFlowRoot ".local\$Name.log"
        & $Run *> $path
        $code=$LASTEXITCODE
        Get-Content $path -Tail 6
        if($code){throw "$Name failed. See $path"}
    }
    $mavenOptions=@('-B','-ntp',"-Dmaven.repo.local=$WordFlowRoot\.tools\maven",'-f','server/pom.xml')
    if($Offline){$mavenOptions+='-o'}
    Invoke-WordFlowBuildStep final-server { mvn.cmd @mavenOptions clean verify }
    Set-Location client
    $pubArgs=@('pub','get','--enforce-lockfile')
    if($Offline){$pubArgs+='--offline'}
    Invoke-WordFlowBuildStep final-pub { flutter.bat @pubArgs }
    Invoke-WordFlowBuildStep final-analyze { flutter.bat analyze --no-pub }
    Invoke-WordFlowBuildStep final-test { flutter.bat test --no-pub --reporter expanded }
    Invoke-WordFlowBuildStep final-extras { flutter.bat test --no-pub --reporter expanded test/performance.dart test/samples_export.dart }
    # 联调入口会占用相同的输出目录，必须显式重新构建正式入口。
    Invoke-WordFlowBuildStep final-win { flutter.bat build windows --release --no-pub --target=lib/main.dart }
    . "$PSScriptRoot\signing.ps1"
    Invoke-WordFlowBuildStep final-apk { flutter.bat build apk --release --no-pub --target=lib/main.dart }
    Invoke-WordFlowBuildStep final-sign { & "$env:ANDROID_HOME\build-tools\36.0.0\apksigner.bat" verify --verbose --print-certs build/app/outputs/flutter-apk/app-release.apk }
    $outputs=@('build/windows/x64/runner/Release/data/app.so','build/app/outputs/flutter-apk/app-release.apk','../server/target/wordflow-server-1.0.0.jar')
    ($outputs|ForEach-Object {(Get-FileHash -LiteralPath $_).Hash})|Set-Content -LiteralPath ../.local/production.sha256 -Encoding ascii
}finally{Pop-Location}
