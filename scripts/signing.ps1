# 在本机首次打包生成独立的个人发行证书。签名密码仅由本用户 DPAPI 或外部环境提供。
$ErrorActionPreference='Stop'
. "$PSScriptRoot\env.ps1"
if (!$env:WF_STORE_FILE) {
  $privateDir = Join-Path $WordFlowRoot '.local\signing'
  New-Item -Path $privateDir -ItemType Directory -Force | Out-Null
  $env:WF_STORE_FILE = Join-Path $privateDir 'wordflow.p12'
  $passwordPath = Join-Path $privateDir 'password.dpapi'
  if (!(Test-Path $passwordPath)) {
    if(Test-Path $env:WF_STORE_FILE){ throw '发现签名证书但未找到原密码，禁止重新生成。' }
    $random = New-Object byte[] 32
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($random)
    $secret = ConvertTo-SecureString ([Convert]::ToBase64String($random)) -AsPlainText -Force
    $secret | ConvertFrom-SecureString | Set-Content -LiteralPath $passwordPath -Encoding ascii
  }
  $secret = Get-Content -LiteralPath $passwordPath | ConvertTo-SecureString
  $env:WF_STORE_PASS = [Net.NetworkCredential]::new('', $secret).Password
  if (!(Test-Path $env:WF_STORE_FILE)) {
    & keytool.exe -genkeypair -keystore $env:WF_STORE_FILE -storepass:env WF_STORE_PASS -storetype PKCS12 -alias wordflow -keyalg RSA -keysize 3072 -validity 11000 -dname "CN=WordFlow Personal, O=WordFlow"
    if ($LASTEXITCODE) {throw 'Android 应用签名证书生成失败'}
  }
}
if (!$env:WF_STORE_PASS -or !(Test-Path $env:WF_STORE_FILE)) {throw '请配置 WF_STORE_FILE 和 WF_STORE_PASS'}
