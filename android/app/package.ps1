param(
    [Parameter(Mandatory)] [string] $Sdk,
    [Parameter(Mandatory)] [string] $Jdk,
    [Parameter(Mandatory)] [string] $Ndk,
    [Parameter(Mandatory)] [string] $Sdl,
    [Parameter(Mandatory)] [string] $SdlLibrary,
    [Parameter(Mandatory)] [string] $NativeBuild,
    [switch] $IncludeServer,
    [string] $OutputApk,
    [string] $VersionName,
    [ValidateRange(1, 2147483647)] [int] $VersionCode,
    [string] $SacredIconSource,
    [switch] $PublicRelease,
    [switch] $PublicTest,
    [string] $FreeType,
    [string] $Gradle,
    [string] $OnDevicePreparer,
    [string] $DriveAndroidConfig
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
. (Join-Path $root 'tools/release/android-drive-signature.ps1')
$DriveAndroidConfig = Resolve-SacredAndroidDriveConfig $DriveAndroidConfig
$tools = Join-Path $Sdk 'build-tools/36.0.0'
if (-not $Gradle) { $Gradle = Join-Path $root 'build/android-tools/gradle-9.1.0/bin/gradle.bat' }
$Gradle = (Resolve-Path -LiteralPath $Gradle).Path
$basePack = Join-Path $root 'build/apk'
$external = $PublicRelease -or $PublicTest
if ($PublicRelease -and $PublicTest) { throw 'Select only one public build mode.' }
if ($external -and ($SacredIconSource -or -not $OutputApk)) {
    throw 'Public builds require their own output and use the original Sacred Native project icon.'
}
if ($external) {
    $cache = Get-Content -LiteralPath (Join-Path $NativeBuild 'CMakeCache.txt') -Raw
    $generated = [regex]::Match($cache, '(?m)^SACRED_GENERATED_DIR:PATH=([^\r\n]+)\r?$')
    if ($cache -notmatch '(?m)^SACRED_GAME_MODULE:BOOL=ON\r?$' -or
        $cache -notmatch '(?m)^SACRED_QA:BOOL=OFF\r?$' -or
        $cache -notmatch '(?m)^SACRED_ASSETS:PATH=\r?$' -or
        -not $generated.Success) {
        throw 'Public builds need a clean dynamic-module Android build with SACRED_QA=OFF.'
    }
    if (Test-Path -LiteralPath (Join-Path $generated.Groups[1].Value 'sources.cmake')) {
        throw 'Game-generated sources are present in the public runtime build.'
    }
    if ($cache -match '(?m)^SACRED_SERVER_GENERATED_DIR:PATH=([^\r\n]+)\r?$') {
        throw 'Server-generated sources are configured in the public runtime build.'
    }
}
$packName = if ($PublicRelease) { 'apk-public' }
    elseif ($PublicTest) { 'apk-public-test' }
    elseif ($IncludeServer) { 'apk-host' } else { 'apk' }
$packRoot = if ($OutputApk) { $NativeBuild } else { Join-Path $root 'build' }
$pack = Join-Path $packRoot $packName
$resourceStage = Join-Path $pack 'res'
$generatedJava = Join-Path $pack 'generated-java'
$packageLibraries = Join-Path $pack 'jni/arm64-v8a'
$libcxx = Join-Path $Ndk 'toolchains/llvm/prebuilt/windows-x86_64/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so'
$env:JAVA_HOME = $Jdk

function Invoke-Tool([string] $Command, [string[]] $Arguments) {
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Failed: $Command (exit $LASTEXITCODE)" }
}

function Write-LauncherIcon([string] $Executable, [string] $Destination) {
    if ($Executable) {
        $icon = $null
        $bitmap = $null
        try {
            $source = (Resolve-Path -LiteralPath $Executable -ErrorAction Stop).Path
            Add-Type -AssemblyName System.Drawing
            $extract = [Drawing.Icon].GetMethod('ExtractIcon', [type[]] @([string], [int], [int]))
            $icon = if ($extract) {
                $extract.Invoke($null, @($source, 0, 64))
            } else {
                [Drawing.Icon]::ExtractAssociatedIcon($source)
            }
            if (-not $icon) { throw 'The supplied file has no application icon.' }
            $bitmap = $icon.ToBitmap()
            $bitmap.Save($Destination, [Drawing.Imaging.ImageFormat]::Png)
            return
        } catch {
            Write-Warning "Could not read the game icon. Using the Sacred Native icon. $($_.Exception.Message)"
        } finally {
            if ($bitmap) { $bitmap.Dispose() }
            if ($icon) { $icon.Dispose() }
        }
    }

    Copy-Item -LiteralPath (Join-Path $root '../assets/sacred-native-256.png') -Destination $Destination -Force
}

$null = New-Item -ItemType Directory -Force -Path $pack, $packageLibraries
$resolvedPack = (Resolve-Path -LiteralPath $pack).Path
foreach ($directory in @($resourceStage, $generatedJava)) {
    if (Test-Path -LiteralPath $directory) {
        $staging = Get-Item -LiteralPath $directory
        if ($staging.Parent.FullName -ne $resolvedPack -or
                ($staging.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Unexpected Android staging directory: $directory"
        }
        Remove-Item -LiteralPath $staging.FullName -Recurse -Force
    }
    $null = New-Item -ItemType Directory -Path $directory
}
$aligned = Join-Path $pack 'sacred-aligned.apk'
if ([bool]$VersionName -ne [bool]$VersionCode) { throw 'Set VersionName and VersionCode together.' }
$version = if ($VersionName) { $VersionName } elseif ($IncludeServer) { '0.3' } else { '0.2' }
$code = if ($VersionCode) { $VersionCode } elseif ($IncludeServer) { 3 } else { 2 }
$final = if ($OutputApk) {
    $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputApk)
} else {
    Join-Path $root "build/SacredGold-Android-v$version.apk"
}
$manifest = Join-Path $pack 'AndroidManifest.xml'
$assetRoot = Join-Path $PSScriptRoot 'assets'
$licenses = Join-Path $pack 'apk-assets/licenses'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'AndroidManifest.xml') -Destination $manifest -Force
$applicationId = 'dev.sacredgold.android'
Copy-Item -Path (Join-Path $PSScriptRoot 'res/*') -Destination $resourceStage -Recurse
if ($external) {
    $applicationId = if ($PublicTest) { 'dev.sacredgold.nativeapp.qa' } else { 'dev.sacredgold.nativeapp' }
    foreach ($catalog in Get-ChildItem -LiteralPath $resourceStage -Recurse -Filter 'strings.xml') {
        $translations = Get-Content -LiteralPath $catalog.FullName -Raw -Encoding utf8
        $translations -replace '<string name="app_name">[^<]+</string>', '<string name="app_name">Sacred Native</string>' |
            Set-Content -LiteralPath $catalog.FullName -Encoding utf8
    }
    if (-not $FreeType) { $FreeType = Join-Path (Split-Path -Parent $Sdl) 'freetype-2.13.3' }
    & (Join-Path $root 'tools/release/stage-android-licenses.ps1') -Sdl $Sdl -FreeType $FreeType -Ndk $Ndk -Destination $licenses |
        Out-Null
}
$iconFolder = New-Item -ItemType Directory -Force -Path (Join-Path $resourceStage 'drawable-nodpi')
Write-LauncherIcon $SacredIconSource (Join-Path $iconFolder.FullName 'sacred_launcher_art.png')
if (-not $external) {
    $null = New-Item -ItemType Directory -Force -Path $licenses
    Copy-Item -LiteralPath (Join-Path $root '../LICENSE') -Destination (Join-Path $licenses 'SacredNative.txt') -Force
}

$javaPackage = Join-Path $generatedJava 'dev/sacredgold/android'
$null = New-Item -ItemType Directory -Force -Path $javaPackage
$preparerId = ''
$preparerNames = @('libsetup_python.so', 'libsetup_clang.so', 'libsetup_lld.so')
$preparerAsset = Join-Path $pack 'apk-assets/android-preparer.zip'
if ($OnDevicePreparer) {
    if (-not $external) { throw 'On-device preparation requires a dynamic module build.' }
    $preparerRoot = (Resolve-Path -LiteralPath $OnDevicePreparer).Path
    $preparerArchive = Join-Path $preparerRoot 'android-preparer.zip'
    $preparerId = (Get-FileHash -LiteralPath $preparerArchive -Algorithm SHA256).Hash.ToLowerInvariant()
    Copy-Item -LiteralPath $preparerArchive -Destination $preparerAsset -Force
    foreach ($name in $preparerNames) {
        Copy-Item -LiteralPath (Join-Path $preparerRoot $name) -Destination (Join-Path $packageLibraries $name) -Force
    }
} else {
    foreach ($file in @($preparerAsset) + @($preparerNames | ForEach-Object { Join-Path $packageLibraries $_ })) {
        if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
    }
}
$moduleMode = if ($external) { 'true' } else { 'false' }
@"
package dev.sacredgold.android;
final class BuildMode {
    static final boolean EXTERNAL_MODULES = $moduleMode;
    static final String PREPARER_ID = "$preparerId";
    private BuildMode() {}
}
"@ | Set-Content -LiteralPath (Join-Path $javaPackage 'BuildMode.java') -Encoding ascii

$native = @((Join-Path $NativeBuild 'libmain.so'), (Join-Path $NativeBuild 'libsacred_softfloat.so'),
    $SdlLibrary, $libcxx)
if ($IncludeServer) {
    $native += Join-Path $NativeBuild 'libsacred_server.so'
}
$strip = Join-Path $Ndk 'toolchains/llvm/prebuilt/windows-x86_64/bin/llvm-strip.exe'
foreach ($library in $native) {
    $target = Join-Path $packageLibraries (Split-Path -Leaf $library)
    Invoke-Tool $strip @('--strip-unneeded', '-o', $target, $library)
}
if (-not $IncludeServer) {
    $unusedServer = Join-Path $packageLibraries 'libsacred_server.so'
    if (Test-Path -LiteralPath $unusedServer) { Remove-Item -LiteralPath $unusedServer }
}
$gradleProject = Join-Path $pack 'gradle'
$null = New-Item -ItemType Directory -Force -Path $gradleProject
Copy-Item -Path (Join-Path $PSScriptRoot 'gradle-package/*') -Destination $gradleProject -Force
$env:ANDROID_HOME = (Resolve-Path -LiteralPath $Sdk).Path
if (-not $env:GRADLE_USER_HOME) { $env:GRADLE_USER_HOME = Join-Path $root 'build/android-gradle' }
$sdlJava = Join-Path $Sdl 'android-project/app/src/main/java/org/libsdl/app'
$legacyNative = if ($OnDevicePreparer) { "true" } else { "false" }
$buildTarget = if ($external) { '36' } else { '34' }
$debuggable = if ($PublicRelease) { 'false' } else { 'true' }
Invoke-Tool $Gradle @('--no-daemon', '-p', $gradleProject, 'assembleRelease',
    "-PsacredId=$applicationId", "-PsacredCode=$code", "-PsacredVersion=$version",
    "-PsacredTarget=$buildTarget", "-PsacredLegacyNative=$legacyNative", "-PsacredDebug=$debuggable", "-PsacredJava=$(Join-Path $PSScriptRoot 'src')",
    "-PsacredSdlJava=$((Resolve-Path -LiteralPath $sdlJava).Path)", "-PsacredAssets=$assetRoot",
    "-PsacredDriveConfig=$DriveAndroidConfig")
$unsigned = @(Get-ChildItem -LiteralPath (Join-Path $gradleProject 'build/outputs/apk/release') -File -Filter '*-unsigned.apk')
if ($unsigned.Count -ne 1) { throw 'Gradle did not produce exactly one unsigned APK.' }

Invoke-Tool (Join-Path $tools 'zipalign.exe') @('-f', '-P', '16', '4', $unsigned[0].FullName, $aligned)
if ($PublicRelease) {
    Copy-Item -LiteralPath $aligned -Destination $final -Force
    Invoke-Tool (Join-Path $tools 'zipalign.exe') @('-c', '-P', '16', '4', $final)
    Invoke-Tool (Join-Path $tools 'aapt2.exe') @('dump', 'badging', $final)
    return
}
$keystore = Join-Path $basePack 'debug.keystore'
if (-not (Test-Path -LiteralPath $keystore)) {
    [void][IO.Directory]::CreateDirectory($basePack)
    Invoke-Tool (Join-Path $Jdk 'bin/keytool.exe') @('-genkeypair', '-keystore', $keystore, '-storepass', 'android',
        '-keypass', 'android', '-alias', 'sacred-debug', '-dname', 'CN=Sacred Gold local debug', '-keyalg', 'RSA',
        '-keysize', '2048', '-validity', '3650')
}
$signed = "$final.$([Guid]::NewGuid().ToString('N')).apk"
try {
    Invoke-Tool (Join-Path $tools 'apksigner.bat') @('sign', '--ks', $keystore, '--ks-pass', 'pass:android',
        '--key-pass', 'pass:android', '--v4-signing-enabled', 'false', '--out', $signed, $aligned)
    Assert-SacredAndroidDriveSignature $tools $signed
    Move-Item -LiteralPath $signed -Destination $final -Force
} finally {
    if (Test-Path -LiteralPath $signed) { Remove-Item -LiteralPath $signed }
}
Invoke-Tool (Join-Path $tools 'aapt2.exe') @('dump', 'badging', $final)
