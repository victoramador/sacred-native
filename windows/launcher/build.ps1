param(
    [string] $SacredIconSource,
    [string] $OutputExe,
    [string] $DriveDesktopConfig,
    [switch] $PublicRelease
)

$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if (-not $DriveDesktopConfig) { $DriveDesktopConfig = $env:SACRED_WINDOWS_DRIVE_DESKTOP_CONFIG }
if (-not $DriveDesktopConfig) { $DriveDesktopConfig = Join-Path $root 'build/drive-config/oauth-desktop.json' }
if (-not (Test-Path -LiteralPath $DriveDesktopConfig -PathType Leaf)) {
    throw 'Google Drive is required. Set -DriveDesktopConfig or SACRED_WINDOWS_DRIVE_DESKTOP_CONFIG to the approved Desktop OAuth JSON.'
}
$driveConfig = (Resolve-Path -LiteralPath $DriveDesktopConfig).Path
$client = (Get-Content -LiteralPath $driveConfig -Raw | ConvertFrom-Json).installed
if ($client.client_id -notmatch '^[A-Za-z0-9._-]{1,130}\.apps\.googleusercontent\.com$' -or
    $client.client_secret -notmatch '^[A-Za-z0-9_-]{1,256}$') { throw 'Invalid Google OAuth Desktop configuration.' }
$framework = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319'
$compiler = Join-Path $framework 'csc.exe'
$wpf = Join-Path $framework 'WPF'
$stage = Join-Path $root 'build/windows-launcher'
$null = New-Item -ItemType Directory -Force -Path $stage
if (-not $OutputExe) { $OutputExe = Join-Path $root 'build/SacredGold-Launcher-PC.exe' }
$OutputExe = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputExe)
$null = New-Item -ItemType Directory -Force -Path (Split-Path $OutputExe -Parent)

$crest = Join-Path $root 'assets/sacred-native-256.png'
$iconArgs = @()
$publicIcon = $null
if ($PublicRelease) {
    if ($SacredIconSource) { throw 'Public builds use the project logo.' }
    $png = [IO.File]::ReadAllBytes($crest)
    if ($png.Length -lt 24 -or [BitConverter]::ToString($png, 0, 8) -ne '89-50-4E-47-0D-0A-1A-0A' `
        -or [BitConverter]::ToString($png, 16, 8) -ne '00-00-01-00-00-00-01-00') {
        throw 'Expected a 256 × 256 PNG project logo.'
    }
    $publicIcon = Join-Path $stage ('sacred-native-' + [Guid]::NewGuid().ToString('N') + '.ico')
    $writer = [IO.BinaryWriter]::new([IO.File]::Create($publicIcon))
    try {
        $writer.Write([uint16]0)
        $writer.Write([uint16]1)
        $writer.Write([uint16]1)
        $writer.Write([uint32]0) # 256 × 256, no palette
        $writer.Write([uint16]1)
        $writer.Write([uint16]32)
        $writer.Write([uint32]$png.Length)
        $writer.Write([uint32]22)
        $writer.Write($png)
    } finally { $writer.Dispose() }
    $iconArgs = @("/win32icon:$publicIcon", '/define:SACRED_PUBLIC_RELEASE')
} elseif ($SacredIconSource) {
    Add-Type -AssemblyName System.Drawing
    $icon = $null
    $bitmap = $null
    $iconOutput = $null
    try {
        $source = (Resolve-Path -LiteralPath $SacredIconSource).Path
        $extract = [Drawing.Icon].GetMethod('ExtractIcon', [type[]] @([string], [int], [int]))
        $icon = if ($extract) { $extract.Invoke($null, @($source, 0, 64)) }
            else { [Drawing.Icon]::ExtractAssociatedIcon($source) }
        if (-not $icon) { throw 'No application icon in the selected file.' }
        $bitmap = $icon.ToBitmap()
        $localCrest = Join-Path $stage 'sacred-crest.png'
        $bitmap.Save($localCrest, [Drawing.Imaging.ImageFormat]::Png)
        $iconPath = Join-Path $stage 'sacred-crest.ico'
        $iconOutput = [IO.File]::Create($iconPath)
        $icon.Save($iconOutput)
        $crest = $localCrest
        $iconArgs = @("/win32icon:$iconPath")
    } catch {
        Write-Warning "Using the Sacred Native icon. $($_.Exception.Message)"
    } finally {
        if ($iconOutput) { $iconOutput.Dispose() }
        if ($bitmap) { $bitmap.Dispose() }
        if ($icon) { $icon.Dispose() }
    }
}

$references = @(
    (Join-Path $wpf 'PresentationCore.dll'), (Join-Path $wpf 'PresentationFramework.dll'),
    (Join-Path $wpf 'WindowsBase.dll'), (Join-Path $framework 'System.Xaml.dll'),
    (Join-Path $wpf 'UIAutomationTypes.dll'), (Join-Path $framework 'System.Windows.Forms.dll'),
    (Join-Path $framework 'System.Xml.Linq.dll'), (Join-Path $framework 'System.Security.dll'),
    (Join-Path $framework 'System.Web.dll'), (Join-Path $framework 'System.Web.Extensions.dll')
)
$arguments = @('/nologo', '/target:winexe', '/platform:x64', '/optimize+', '/langversion:5', '/codepage:65001',
    '/utf8output', "/out:$OutputExe", "/resource:$(Join-Path $PSScriptRoot 'Launcher.xaml'),Sacred.Window",
    "/resource:$(Join-Path $PSScriptRoot 'strings.tsv'),Sacred.Strings", "/resource:$crest,Sacred.Crest")
$arguments += $references | ForEach-Object { "/reference:$_" }
$arguments += $iconArgs
$arguments += "/resource:$driveConfig,Sacred.DriveDesktop"
$arguments += (Join-Path $PSScriptRoot 'GameSettings.cs'), (Join-Path $PSScriptRoot 'GameAudio.cs'), (Join-Path $PSScriptRoot 'PrivateLan.cs'), (Join-Path $PSScriptRoot 'Launcher.cs'), (Join-Path $PSScriptRoot 'PadBindings.cs')
$arguments += Join-Path $root 'windows/voice/VoicePreferences.cs'
$arguments += Join-Path $root 'windows/voice/GameInvitation.cs'
$arguments += (Join-Path $PSScriptRoot 'SaveSync.cs'), (Join-Path $PSScriptRoot 'GoogleDriveSaves.cs')
try {
    & $compiler @arguments
    if ($LASTEXITCODE -ne 0) { throw 'Could not compile the Windows launcher.' }
} finally {
    if ($publicIcon) { Remove-Item -LiteralPath $publicIcon -ErrorAction SilentlyContinue }
}
Get-Item -LiteralPath $OutputExe
