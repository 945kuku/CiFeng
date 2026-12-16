#requires -Version 5.1
param([Parameter(Mandatory=$true)][string]$Words,[Parameter(Mandatory=$true)][string]$OutFile)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Speech
$rows=Get-Content -LiteralPath $Words -Raw -Encoding UTF8|ConvertFrom-Json
$voice=New-Object System.Speech.Synthesis.SpeechSynthesizer
$sha=[Security.Cryptography.SHA256]::Create()
$memory=New-Object IO.MemoryStream
$out=New-Object IO.BinaryWriter($memory)
try {
    $english=$voice.GetInstalledVoices()|Where-Object {$_.Enabled -and $_.VoiceInfo.Culture.Name -eq 'en-US'}|Select-Object -First 1
    if(!$english){throw 'No US English voice available'}
    $voice.SelectVoice($english.VoiceInfo.Name)
    $format=New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(22050,[System.Speech.AudioFormat.AudioBitsPerSample]::Sixteen,[System.Speech.AudioFormat.AudioChannel]::Mono)
    $out.Write([Text.Encoding]::ASCII.GetBytes('WFPCM001'))
    $seen=@{}
    # Windows PowerShell 5.1 also reads scripts without a BOM using the local code page.
    $wordKey=([string][char]0x5355)+[char]0x8bcd
    $exampleKey=([string][char]0x4f8b)+[char]0x53e5
    foreach($line in @('Welcome to WordFlow.') + @($rows|ForEach-Object {
        if($_.word){$_.word}else{$_.$wordKey}
        if($_.example){$_.example}else{$_.$exampleKey}
    })){
        if(!$line){continue}
        $line=$line.Trim()
        $key=$line.ToLowerInvariant()
        if($seen.ContainsKey($key)){continue}
        $seen[$key]=$true
        $stream=New-Object IO.MemoryStream
        try {
            $voice.SetOutputToAudioStream($stream,$format)
            $voice.Speak($line)
            $voice.SetOutputToNull()
            $pcm=$stream.ToArray()
            if($pcm.Length -lt 4410 -or $pcm.Length -gt 1323000 -or $pcm.Length%2){throw 'Unexpected audio length'}
            $out.Write($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)))
            $out.Write([int]$pcm.Length)
            $out.Write($pcm)
            if($memory.Length -gt 48000000){throw 'Split the word list into smaller batches'}
        } finally {$stream.Dispose()}
    }
    if($seen.Count -lt 2){throw 'No words or examples found in JSON'}
    $out.Flush()
    $out.Write($sha.ComputeHash($memory.ToArray()))
    $out.Flush()
    $path=$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
    [IO.File]::WriteAllBytes($path,$memory.ToArray())
    Write-Output "Voice pack generated: $($seen.Count) clips / $($memory.Length) bytes"
} finally {$out.Dispose();$sha.Dispose();$voice.Dispose()}
