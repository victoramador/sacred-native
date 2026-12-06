param(
    [Parameter(Mandatory)][string]$VcpkgRoot,
    [string]$CMake = 'cmake.exe',
    [ValidateRange(1, 64)][int]$Jobs = 8
)

$ErrorActionPreference = 'Stop'
$source = Join-Path $PSScriptRoot 'SacredBild'
$vcpkgCommit = '504152f3f2a9fc3290c4214d05ff641be2c9b4c1'
$VcpkgRoot = (Resolve-Path -LiteralPath $VcpkgRoot).Path
if ((& git -C $VcpkgRoot rev-parse HEAD) -ne $vcpkgCommit -or $LASTEXITCODE -ne 0) {
    throw "Expected vcpkg at revision $vcpkgCommit."
}
if (-not (Test-Path -LiteralPath (Join-Path $VcpkgRoot 'vcpkg.exe') -PathType Leaf)) {
    & (Join-Path $VcpkgRoot 'bootstrap-vcpkg.bat') -disableMetrics
    if ($LASTEXITCODE -ne 0) { throw 'Could not bootstrap vcpkg.' }
}

$savedRoot = $env:VCPKG_ROOT
$savedDownloads = $env:VCPKG_DOWNLOADS
$savedMetrics = $env:VCPKG_DISABLE_METRICS
Push-Location -LiteralPath $source
try {
    $env:VCPKG_ROOT = $VcpkgRoot
    $env:VCPKG_DOWNLOADS = Join-Path $PSScriptRoot 'downloads'
    $env:VCPKG_DISABLE_METRICS = '1'
    & $CMake --preset msvc-x86 '-DSACRED_GAME_DIR=' '-DSACREDGEAR=OFF' '-DSACREDGEAR_SANDBOX=OFF' '-DSACREDBILD_RHITEST=OFF'
    if ($LASTEXITCODE -ne 0) { throw 'Could not configure SacredBild.' }
    & $CMake --build --preset release --target ddraw --parallel $Jobs
    if ($LASTEXITCODE -ne 0) { throw 'Could not compile SacredBild.' }
    $output = Join-Path $PSScriptRoot 'out'
    [void][IO.Directory]::CreateDirectory($output)
    Copy-Item -LiteralPath (Join-Path $source 'out/build/msvc-x86/RelWithDebInfo/ddraw.dll') -Destination $output
    Get-FileHash -LiteralPath (Join-Path $output 'ddraw.dll') -Algorithm SHA256
} finally {
    Pop-Location
    $env:VCPKG_ROOT = $savedRoot
    $env:VCPKG_DOWNLOADS = $savedDownloads
    $env:VCPKG_DISABLE_METRICS = $savedMetrics
}
