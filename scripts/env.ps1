# 仅影响当前终端，不写全局 PATH，不改其他工程的 Maven / Gradle 配置。
$WordFlowRoot = Split-Path -Parent $PSScriptRoot
$toolsRoot = Join-Path $WordFlowRoot '.tools'
if (Test-Path "$toolsRoot\flutter\bin") { $env:PATH = "$toolsRoot\flutter\bin;$env:PATH" }
if (Test-Path "$toolsRoot\android") { $env:ANDROID_HOME = "$toolsRoot\android"; $env:ANDROID_SDK_ROOT = $env:ANDROID_HOME }
$env:GRADLE_USER_HOME = "$toolsRoot\gradle"
$env:ANDROID_USER_HOME = "$toolsRoot\android-user"
$env:PUB_CACHE = "$toolsRoot\pub"
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:DART_SUPPRESS_ANALYTICS = 'true'
$env:CI = 'true'
if (!$env:JAVA_HOME -and (Test-Path 'C:\Program Files\Java\jdk-25.0.2')) { $env:JAVA_HOME = 'C:\Program Files\Java\jdk-25.0.2' }
if ($env:JAVA_HOME) { $env:Path = "$env:JAVA_HOME\bin;$env:Path" }
if ($env:ANDROID_HOME) { $env:Path = "$env:ANDROID_HOME\platform-tools;$env:ANDROID_HOME\cmdline-tools\latest\bin;$env:Path" }
if (!(Get-Command mvn.cmd -ErrorAction SilentlyContinue)) {
  $wrapper = Get-ChildItem -Path "$env:USERPROFILE\.m2\wrapper\dists\apache-maven-3.9.16-bin" -Filter mvn.cmd -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($wrapper) { $env:Path = "$($wrapper.DirectoryName);$env:Path" }
}
$env:ANDROID_AVD_HOME = Join-Path $env:ANDROID_USER_HOME 'avd'
