#requires -Version 7.0
param([Parameter(Mandatory)][string]$Source,[Parameter(Mandatory)][string]$OutFile)
$ErrorActionPreference='Stop'
$root=Split-Path -Parent $PSScriptRoot
$wix=Join-Path $root '.tools\wix\wix.exe'
if(!(Test-Path $wix)){throw 'Install WiX 4.0.6 per docs/BUILD.md'}
$Source=(Resolve-Path -LiteralPath $Source).Path
$stage=Join-Path $root '.local\msi'
New-Item -ItemType Directory -Force $stage|Out-Null
# 每个文件独立组件，按相对路径生成稳定的 GUID。安装和卸载仅针对当前用户。
function Get-WordFlowComponentId([string]$Path){
    $hash=[Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes("WordFlow-1/$Path"))
    [guid]::new([byte[]]$hash[0..15]).ToString()
}
function Write-WordFlowDirectory([string]$Folder,[string]$Id){
    $relative=[IO.Path]::GetRelativePath($Source,$Folder)
    $guid=Get-WordFlowComponentId "dir-$relative"
    $key="d"+$guid.Replace('-','')
    "<Component Id='$key' Guid='$guid'><RemoveFolder Id='rm$key' On='uninstall'/><RegistryValue Root='HKCU' Key='Software\WordFlow\Installer' Name='$key' Type='integer' Value='1' KeyPath='yes'/></Component>"
    foreach($item in (Get-ChildItem -LiteralPath $Folder -File|Sort-Object Name)){
        $guid=Get-WordFlowComponentId ([IO.Path]::GetRelativePath($Source,$item.FullName))
        $key='f'+$guid.Replace('-','')
        $path=[Security.SecurityElement]::Escape($item.FullName)
        "<Component Id='$key' Guid='$guid'><File Source='$path' Id='file$key' KeyPath='no'/><RegistryValue Root='HKCU' Key='Software\WordFlow\Installer' Name='$key' Type='integer' Value='1' KeyPath='yes'/></Component>"
    }
    foreach($dir in (Get-ChildItem -LiteralPath $Folder -Directory|Sort-Object Name)){
        $child='dir'+(Get-WordFlowComponentId ([IO.Path]::GetRelativePath($Source,$dir.FullName))).Replace('-','')
        "<Directory Id='$child' Name='$([Security.SecurityElement]::Escape($dir.Name))'>"
        Write-WordFlowDirectory $dir.FullName $child
        '</Directory>'
    }
}
$components=(Write-WordFlowDirectory $Source 'INSTALLFOLDER') -join [Environment]::NewLine
$references=[regex]::Matches($components,"<Component Id='([^']+)'")|ForEach-Object {"<ComponentRef Id='$($_.Groups[1].Value)'/>"}
$icon=[Security.SecurityElement]::Escape("$Source\词逢.exe")
@"
<Wix xmlns="http://wixtoolset.org/schemas/v4/wxs">
  <Package Name="词逢" Manufacturer="CiFeng" Version="1.0.2" Language="2052" Codepage="936" Scope="perUser" UpgradeCode="102A5C25-B5BD-493C-88F5-125C60D5DB7D">
    <SummaryInformation Codepage="936"/>
    <MajorUpgrade DowngradeErrorMessage="已安装更新版本的词逢。" AllowSameVersionUpgrades="yes" />
    <MediaTemplate EmbedCab="yes"/>
    <Icon Id="WordFlow.exe" SourceFile="$icon"/>
    <Property Id="ARPPRODUCTICON" Value="WordFlow.exe"/>
    <StandardDirectory Id="LocalAppDataFolder">
      <Directory Id="UserPrograms" Name="Programs">
        <Directory Id="INSTALLFOLDER" Name="WordFlow">
          $components
        </Directory>
      </Directory>
    </StandardDirectory>
    <StandardDirectory Id="ProgramMenuFolder">
      <Component Id="StartMenu" Guid="072B63B4-23A3-4F46-867B-B81024F93A38">
        <Shortcut Id="StartLink" Name="词逢" Target="[INSTALLFOLDER]词逢.exe" WorkingDirectory="INSTALLFOLDER" Icon="WordFlow.exe"/>
        <RegistryValue Root="HKCU" Key="Software\WordFlow\Installer" Name="Shortcut" Type="integer" Value="1" KeyPath="yes"/>
      </Component>
    </StandardDirectory>
    <StandardDirectory Id="DesktopFolder">
      <Component Id="DesktopLink" Guid="311EF4DE-E7BD-4037-B838-03EF53263C26">
        <Shortcut Id="DesktopShortcut" Name="词逢" Target="[INSTALLFOLDER]词逢.exe" WorkingDirectory="INSTALLFOLDER" Icon="WordFlow.exe"/>
        <RegistryValue Root="HKCU" Key="Software\WordFlow\Installer" Name="DesktopShortcut" Type="integer" Value="1" KeyPath="yes"/>
      </Component>
    </StandardDirectory>
    <Feature Id="WordFlow" Title="词逢" Level="1">
      $($references -join [Environment]::NewLine)
      <ComponentRef Id="StartMenu"/>
      <ComponentRef Id="DesktopLink"/>
    </Feature>
  </Package>
</Wix>
"@ | Set-Content -LiteralPath "$stage\WordFlow.wxs" -Encoding utf8
& $wix build -arch x64 -intermediateFolder "$stage\obj" -pdbtype none -o $OutFile "$stage\WordFlow.wxs"
if($LASTEXITCODE){throw 'MSI build failed'}
