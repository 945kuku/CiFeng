#requires -Version 7.0
[CmdletBinding()]
param([switch]$UseVerifiedBuild,[switch]$Offline)
$ErrorActionPreference='Stop'
. "$PSScriptRoot\env.ps1"
Push-Location $WordFlowRoot
try {
if(!$UseVerifiedBuild){ & "$PSScriptRoot\build.ps1" -Offline:$Offline }
$apk='client/build/app/outputs/flutter-apk/app-release.apk'
$jar='server/target/wordflow-server-1.0.0.jar'
$inputs=@('client/build/windows/x64/runner/Release/data/app.so',$apk,$jar)
$expected=Get-Content -LiteralPath .local/production.sha256
for($i=0;$i -lt $inputs.Count;$i++){
    if((Get-FileHash -LiteralPath $inputs[$i]).Hash -ne $expected[$i]){throw 'Unverified binary. Rebuild with scripts/build.ps1.'}
}
$dist=Join-Path $WordFlowRoot 'dist'
$name='词逢-1.0.2'
$win=Join-Path $dist "$name-win-x64"
$msi="$win.msi"
$service=Join-Path $dist 'WordFlow-1.0.0-server'
# 拒绝把旧目录里额外的数据库、密钥或其他文件带入安装包。
if((Test-Path -LiteralPath $win) -or (Test-Path -LiteralPath $service)){
    throw 'Use an empty release destination. Archive the previous dist folder first.'
}
New-Item -ItemType Directory -Path $dist -Force|Out-Null

$ErrorActionPreference='Stop'
$release=Join-Path $WordFlowRoot 'client\build\windows\x64\runner\Release'
$crt=Get-ChildItem -Path "$env:ProgramFiles\Microsoft Visual Studio\*\*\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory |Sort-Object { [version](Get-Item -LiteralPath "$($_.FullName)\vcruntime140.dll").VersionInfo.FileVersion } -Descending|Select-Object -First 1
if(!$crt){throw 'Install Visual Studio C++ x64 Redistributable files'}
New-Item -ItemType Directory -Force -Path $win|Out-Null
Copy-Item -LiteralPath "$release\wordflow.exe" -Destination "$win\词逢.exe"
foreach($item in @('flutter_windows.dll','sqlite3.dll','data')){
    Copy-Item -LiteralPath (Join-Path $release $item) -Destination $win -Recurse -Force
}
Copy-Item -Path "$($crt.FullName)\*.dll" -Destination $win -Force
& "$WordFlowRoot\scripts\msi.ps1" -Source $win -OutFile $msi

Copy-Item -LiteralPath $apk -Destination "$dist\$name-android.apk"
New-Item -ItemType Directory -Path "$service\server\target" -Force|Out-Null
Copy-Item -LiteralPath $jar -Destination "$service\$jar"
foreach($file in (& "$PSScriptRoot/public-files.ps1")){
    if($file -notmatch '^(deploy|docs)/'){continue}
    $dest=Join-Path $service $file
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
    Copy-Item -LiteralPath $file -Destination $dest
}
Copy-Item -LiteralPath deploy/README.md -Destination "$service\README.md"
foreach($path in @($win,$service)){
    if(Get-ChildItem -LiteralPath $path -Recurse -Force -File | Where-Object Name -Match '^\.env$|\.(sqlite.*|dpapi|p12|pem|wfb|key|log|bak|db)$'){throw 'Unexpected private files'}
    [IO.Compression.ZipFile]::CreateFromDirectory($path,"$path.zip",[IO.Compression.CompressionLevel]::Optimal,$true)
}
& "$PSScriptRoot\source.ps1" -Version 1.0.2
}finally{Pop-Location}
