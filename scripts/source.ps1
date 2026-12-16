#requires -Version 7.0
param([ValidatePattern('^\d+\.\d+\.\d+$')][string]$Version='1.0.2',[switch]$Separate)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
Push-Location $root
try{
    $list=& "$PSScriptRoot/public-files.ps1"
    $out=if($Separate){'dist/public'}else{'dist'}
    New-Item -ItemType Directory -Force -Path '.local',$out | Out-Null
    $temp=Join-Path $root ('.local\source-'+[guid]::NewGuid().ToString('N')+'.zip')
    $zip=[IO.Compression.ZipFile]::Open($temp,[IO.Compression.ZipArchiveMode]::Create)
    try{
        foreach($file in ($list|Sort-Object -Unique)){
            if($file -notmatch '^(client/|server/|deploy/|docs/|scripts/|samples/|tests/|\.gitignore$|[^/]+\.md$)'){continue}
            if($file -match '(^|/)(\.local|\.tools|build|target|\.env|\.git|\.gradle|\.dart_tool)(/|$)|\.(p12|key|pem|dpapi|wfb|db|sqlite.*|bak|log|exe|msi|apk|sql\.part)$' -or ($file -match '\.xlsx$' -and $file -ne 'samples/WordFlow-template.xlsx')){throw "Unexpected file $file"}
            if($file -match '\.jar$' -and $file -ne 'client/android/gradle/wrapper/gradle-wrapper.jar'){throw "Unexpected JAR $file"}
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,(Resolve-Path -LiteralPath $file).Path,"WordFlow/$file")|Out-Null
        }
    }finally{$zip.Dispose()}
    Copy-Item -LiteralPath $temp -Destination "$root/$out/WordFlow-$Version-source.zip" -Force
    Get-ChildItem -LiteralPath $out -File |Where-Object Extension -In '.zip','.msi','.apk'|Sort-Object Name|ForEach-Object {"$((Get-FileHash -LiteralPath $_.FullName).Hash.ToLower())  $($_.Name)"}|Set-Content -LiteralPath "$out/SHA256SUMS.txt" -Encoding utf8
}finally{Pop-Location}

