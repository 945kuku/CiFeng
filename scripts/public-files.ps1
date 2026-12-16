#requires -Version 7.0
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
# 仅允许已审核的相对路径，逐级拒绝链接，防止归档读取目录外的文件。
$files=Get-Content -LiteralPath "$PSScriptRoot/public-files.txt" -Encoding utf8
if(!$files -or $files -notcontains 'scripts/public-files.txt'){throw 'Invalid public manifest'}
foreach($file in $files){
    if($file -match '(^|/)\.{1,2}(/|$)|[:\\]|^/|//|^PROGRESS\.md$|/private_|(^|/)\.(local|tools|git)(/|$)|\.env(?!\.example$)|\.(jks|keystore|pfx|dpapi|wfvoice|wfb|p12|pem|key|sqlite.*|db.*|bak|log)$'){
        throw "Private or invalid path: $file"
    }
    $path=$root
    foreach($part in $file.Split('/')){
        $path=Join-Path $path $part
        $item=Get-Item -LiteralPath $path -Force
        if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){throw "Link rejected: $file"}
    }
    if($item.PSIsContainer){throw "Expected a file: $file"}
    $file
}
