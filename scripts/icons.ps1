# 以 A2 原图生成圆角资源，各档直接从原图采样，避免重复缩放丢失细线。
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Drawing
$base=Split-Path $PSScriptRoot -Parent
$source=[Drawing.Image]::FromFile("$base/client/assets/cifeng.png")
function New-CiFengIcon([int]$Size){
  $bitmap=[Drawing.Bitmap]::new($Size,$Size)
  $graphics=[Drawing.Graphics]::FromImage($bitmap)
  $path=[Drawing.Drawing2D.GraphicsPath]::new()
  $brush=[Drawing.TextureBrush]::new($source,[Drawing.Drawing2D.WrapMode]::TileFlipXY)
  $stream=[IO.MemoryStream]::new()
  try {
    $graphics.SmoothingMode='AntiAlias'
    $graphics.InterpolationMode='HighQualityBicubic'
    $graphics.PixelOffsetMode='HighQuality'
    $brush.ScaleTransform($Size/$source.Width,$Size/$source.Height)
    $d=[single]($Size*0.48)
    $path.AddArc(0.0,0.0,$d,$d,180,90)
    $path.AddArc(($Size-$d),0.0,$d,$d,270,90)
    $path.AddArc(($Size-$d),($Size-$d),$d,$d,0,90)
    $path.AddArc(0.0,($Size-$d),$d,$d,90,90)
    $path.CloseFigure()
    $graphics.FillPath($brush,$path)
    $bitmap.Save($stream,[Drawing.Imaging.ImageFormat]::Png)
    return ,$stream.ToArray()
  } finally {
    foreach($item in @($graphics,$bitmap,$path,$brush,$stream)){$item.Dispose()}
  }
}
try {
foreach($item in @{mdpi=48;hdpi=72;xhdpi=96;xxhdpi=144;xxxhdpi=192}.GetEnumerator()){
  [IO.File]::WriteAllBytes("$base\client\android\app\src\main\res\mipmap-$($item.Key)\ic_launcher.png",(New-CiFengIcon $item.Value))
}
$sizes=@(16,24,32,48,64,128,256)
$ico=[IO.MemoryStream]::new()
$writer=[IO.BinaryWriter]::new($ico)
$writer.Write([uint16]0);$writer.Write([uint16]1);$writer.Write([uint16]$sizes.Count)
$offset=6+16*$sizes.Count
$icons=@{}
foreach($size in $sizes){
  $icons["$size"]=New-CiFengIcon $size
  $writer.Write([byte]($size%256));$writer.Write([byte]($size%256))
  $writer.Write([uint16]0);$writer.Write([uint16]1);$writer.Write([uint16]32)
  $writer.Write([uint32]$icons["$size"].Length);$writer.Write([uint32]$offset)
  $offset+=$icons["$size"].Length
}
foreach($size in $sizes){$writer.Write([byte[]]$icons["$size"])}
[IO.File]::WriteAllBytes("$base\client\windows\runner\resources\app_icon.ico",$ico.ToArray())
$writer.Dispose();$ico.Dispose()

} finally { $source.Dispose() }
