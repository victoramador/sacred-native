param(
    [string]$CMake,
    [ValidateRange(1, 64)][int]$Jobs = 8
)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$build = Join-Path $repo 'build'
$source = Join-Path $build 'sacred-bild-controller-src'
$packages = Join-Path $build 'sacred-bild-vcpkg'
$cache = Join-Path $build 'sacred-bild-vcpkg-cache'
$output = Join-Path $build 'sacred-bild-controller'
$patch = Join-Path $PSScriptRoot 'SacredBild-PC.patch'
$bildCommit = 'a9111637b276865d91be3a6d00d7ff9ab995444b'
$vcpkgCommit = '504152f3f2a9fc3290c4214d05ff641be2c9b4c1'

if (-not $CMake) {
    $cmakeCommand = Get-Command cmake.exe -ErrorAction SilentlyContinue
    if ($cmakeCommand) { $CMake = $cmakeCommand.Source }
    else { $CMake = Join-Path $build 'android-deps/python/cmake/data/bin/cmake.exe' }
}
if (-not (Test-Path -LiteralPath $CMake -PathType Leaf)) {
    throw 'Indica la ruta de CMake 4.2 o posterior con -CMake.'
}
if (-not (Test-Path -LiteralPath $patch -PathType Leaf)) {
    throw 'Falta SacredBild-PC.patch junto al script.'
}
New-Item -ItemType Directory -Force -Path $build, $cache, $output | Out-Null

if (-not (Test-Path -LiteralPath $source)) {
    & git clone --filter=blob:none --single-branch 'https://github.com/kirides/sacred-bild.git' $source
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo obtener el código público de SacredBild.' }
}
if ((& git -C $source rev-parse HEAD) -ne $bildCommit) {
    & git -C $source diff --quiet HEAD
    if ($LASTEXITCODE -ne 0) { throw 'La copia de compilación de SacredBild tiene cambios en otra revisión.' }
    & git -C $source checkout --detach $bildCommit
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo seleccionar la revisión de SacredBild.' }
}
& git -C $source apply --reverse --check $patch 2>$null
if ($LASTEXITCODE -ne 0) {
    & git -C $source apply --check $patch
    if ($LASTEXITCODE -ne 0) { throw 'El parche de PC no coincide con la copia de SacredBild.' }
    & git -C $source apply $patch
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo aplicar el parche de PC de SacredBild.' }
}

if (-not (Test-Path -LiteralPath $packages)) {
    New-Item -ItemType Directory -Path $packages | Out-Null
}
if (-not (Test-Path -LiteralPath (Join-Path $packages '.git'))) {
    & git -C $packages init
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo preparar la carpeta de vcpkg.' }
}
$packageHead = & git -C $packages rev-parse --verify HEAD 2>$null
if ($LASTEXITCODE -ne 0) {
    & git -C $packages fetch --depth=1 'https://github.com/microsoft/vcpkg.git' $vcpkgCommit
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo obtener vcpkg.' }
    & git -C $packages checkout --detach FETCH_HEAD
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo seleccionar la revisión de vcpkg.' }
}
elseif ($packageHead -ne $vcpkgCommit) {
    throw "La copia de compilación de vcpkg debe estar en $vcpkgCommit."
}
if (-not (Test-Path -LiteralPath (Join-Path $packages 'vcpkg.exe') -PathType Leaf)) {
    & (Join-Path $packages 'bootstrap-vcpkg.bat') -disableMetrics
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo preparar vcpkg.' }
}

$savedRoot = $env:VCPKG_ROOT
$savedCache = $env:VCPKG_BINARY_SOURCES
$savedMetrics = $env:VCPKG_DISABLE_METRICS
Push-Location -LiteralPath $source
try {
    $env:VCPKG_ROOT = $packages
    $env:VCPKG_BINARY_SOURCES = 'clear;files,' + $cache + ',readwrite'
    $env:VCPKG_DISABLE_METRICS = '1'
    & $CMake --preset msvc-x86
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo configurar la compilación Win32 de SacredBild.' }
    & $CMake --build --preset release --target ddraw --parallel $Jobs
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo compilar SacredBild.' }

    $dll = Join-Path $source 'out/build/msvc-x86/RelWithDebInfo/ddraw.dll'
    Copy-Item -LiteralPath $dll -Destination $output
    Copy-Item -LiteralPath (Join-Path $source 'LICENSE') -Destination (Join-Path $output 'LICENSE-SacredBild.txt')
    Copy-Item -LiteralPath $patch, (Join-Path $PSScriptRoot 'SacredBild-PC.md') -Destination $output
    Get-FileHash -LiteralPath (Join-Path $output 'ddraw.dll') -Algorithm SHA256
}
finally {
    Pop-Location
    $env:VCPKG_ROOT = $savedRoot
    $env:VCPKG_BINARY_SOURCES = $savedCache
    $env:VCPKG_DISABLE_METRICS = $savedMetrics
}
