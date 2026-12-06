[CmdletBinding()]
param([string]$OutputZip, [string]$SacredBildZip, [string]$DriveDesktopConfig)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
if (-not $OutputZip) { $OutputZip = Join-Path $root 'build/public-release/SacredGold-Windows.zip' }
$OutputZip = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputZip)
if ([IO.Path]::GetExtension($OutputZip) -ine '.zip') { throw 'OutputZip debe terminar en .zip.' }

$payload = Join-Path $root ('build/windows-package-' + [Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($payload)
$launcher = Join-Path $payload 'SacredGold-Launcher-PC.exe'
$null = & (Join-Path $root 'windows/launcher/build.ps1') -PublicRelease -OutputExe $launcher -DriveDesktopConfig $DriveDesktopConfig
$voice = & (Join-Path $root 'windows/voice/build.ps1')
Copy-Item -LiteralPath $voice -Destination (Join-Path $payload 'SacredVoice.exe')

$files = @{
    'windows/launcher/LEEME.txt' = 'LEEME.txt'
    'docs/guardar-en-google-drive.md' = 'GUARDADOS-GOOGLE-DRIVE.md'
    'LICENSE' = 'LICENSE.txt'
}
foreach ($source in $files.Keys) {
    Copy-Item -LiteralPath (Join-Path $root $source) -Destination (Join-Path $payload $files[$source])
}
if ($SacredBildZip) {
    Copy-Item -LiteralPath (Resolve-Path -LiteralPath $SacredBildZip).Path -Destination (Join-Path $payload 'SacredBild-PC.zip')
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
[void][IO.Directory]::CreateDirectory((Split-Path $OutputZip -Parent))
$temporary = $OutputZip + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
try {
    [IO.Compression.ZipFile]::CreateFromDirectory($payload, $temporary, [IO.Compression.CompressionLevel]::Optimal, $false)
    if ([IO.File]::Exists($OutputZip)) { [IO.File]::Replace($temporary, $OutputZip, [NullString]::Value) }
    else { [IO.File]::Move($temporary, $OutputZip) }
} finally {
    [IO.File]::Delete($temporary)
}
Get-FileHash -LiteralPath $OutputZip -Algorithm SHA256
