$ErrorActionPreference = 'Stop'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework/v4.0.30319/csc.exe'
if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) {
    throw 'Se necesita el compilador de .NET Framework 4 de Windows.'
}

$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$outputDirectory = Join-Path $repo 'build/proximity-voice'
New-Item -ItemType Directory -Force -Path $outputDirectory | Out-Null
$sources = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.cs' -File | Sort-Object Name | ForEach-Object FullName)
$options = @('/nologo', '/platform:x86', '/optimize+', '/warnaserror+', '/codepage:65001',
    '/reference:System.Drawing.dll', '/reference:System.Windows.Forms.dll')
$helper = Join-Path $outputDirectory 'SacredVoice.exe'
& $compiler @options '/target:winexe' "/out:$helper" @sources
if ($LASTEXITCODE -ne 0) { throw 'No se pudo compilar el asistente de voz.' }
Write-Output $helper
