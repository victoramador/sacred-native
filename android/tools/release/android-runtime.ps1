param(
    [Parameter(Mandatory)] [string] $Sdk,
    [Parameter(Mandatory)] [string] $Jdk,
    [Parameter(Mandatory)] [string] $Ndk,
    [Parameter(Mandatory)] [string] $Dependencies,
    [Parameter(Mandatory)] [string] $SdlLibrary,
    [Parameter(Mandatory)] [string] $CMake,
    [Parameter(Mandatory)] [string] $Ninja,
    [string] $OutputApk,
    [string] $Gradle,
    [string] $OnDevicePreparer,
    [string] $DriveAndroidConfig,
    [string] $BuildDirectory,
    [string] $VersionName = '0.14',
    [ValidateRange(1, 2147483647)] [int] $VersionCode = 14,
    [ValidateRange(1, 32)] [int] $Jobs = 8,
    [switch] $TestApk
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
. (Join-Path $PSScriptRoot 'android-drive-signature.ps1')
$DriveAndroidConfig = Resolve-SacredAndroidDriveConfig $DriveAndroidConfig
if (-not $BuildDirectory) { $BuildDirectory = Join-Path $root 'build/android-runtime-release' }
$work = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($BuildDirectory)
$dependencyRoot = (Resolve-Path -LiteralPath $Dependencies).Path
$toolchain = Join-Path (Resolve-Path -LiteralPath $Ndk).Path 'build/cmake/android.toolchain.cmake'
$sdl = Join-Path $dependencyRoot 'SDL2-2.32.10'
if (-not $OutputApk) {
    $name = if ($TestApk) { 'SacredNative-Android-QA.apk' } else { 'SacredNative-Android-unsigned.apk' }
    $OutputApk = Join-Path $work $name
}
$configure = @('-S', $root, '-B', $work, '-G', 'Ninja', "-DCMAKE_MAKE_PROGRAM=$Ninja",
    "-DCMAKE_TOOLCHAIN_FILE=$toolchain", '-DCMAKE_BUILD_TYPE=Release', '-DANDROID_ABI=arm64-v8a',
    '-DANDROID_PLATFORM=android-26', "-DSACRED_ANDROID_DEPS=$dependencyRoot",
    "-DSACRED_ANDROID_SDL_LIBRARY=$SdlLibrary", '-DSACRED_BUILD_GAME=ON', '-DSACRED_GAME_MODULE=ON',
    '-DSACRED_QA=OFF', '-DSACRED_ASSETS=', '-DSACRED_SERVER_GENERATED_DIR=',
    "-DSACRED_GENERATED_DIR=$(Join-Path $work 'no-generated-code')")
& $CMake @configure
if ($LASTEXITCODE -ne 0) { throw 'No se pudo configurar el motor de Android.' }
& $CMake --build $work --target sacred-native sacred_server sacred_softfloat --parallel $Jobs
if ($LASTEXITCODE -ne 0) { throw 'No se pudo compilar el motor de Android.' }

$package = @{
    Sdk = $Sdk; Jdk = $Jdk; Ndk = $Ndk; Sdl = $sdl; SdlLibrary = $SdlLibrary; NativeBuild = $work;
    IncludeServer = $true; OutputApk = $OutputApk; VersionName = $VersionName; VersionCode = $VersionCode;
    DriveAndroidConfig = $DriveAndroidConfig;
    PublicRelease = -not $TestApk; PublicTest = [bool]$TestApk
}
if ($OnDevicePreparer) { $package.OnDevicePreparer = $OnDevicePreparer }
if ($Gradle) { $package.Gradle = $Gradle }
& (Join-Path $root 'app/package.ps1') @package
