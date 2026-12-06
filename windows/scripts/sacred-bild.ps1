param([string]$OutputZip)

$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$release = Join-Path $repo 'build/public-release'
if (-not $OutputZip) { $OutputZip = Join-Path $release 'SacredBild-PC.zip' }
$OutputZip = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputZip)
if ([IO.Path]::GetExtension($OutputZip) -ine '.zip') { throw 'OutputZip must end in .zip.' }

$stage = Join-Path $repo ('build/windows-release-work/sacred-bild-stage-' + [Guid]::NewGuid().ToString('N'))
$payload = Join-Path $stage 'payload'
$source = Join-Path $repo 'build/sacred-bild-controller-src'
$vcpkg = Join-Path $repo 'build/sacred-bild-vcpkg'
$artifact = Join-Path $repo 'build/sacred-bild-controller'
$launchFiles = Join-Path $repo 'windows/launcher'
$commit = 'a9111637b276865d91be3a6d00d7ff9ab995444b'
$vcpkgCommit = '504152f3f2a9fc3290c4214d05ff641be2c9b4c1'
$compiled = Join-Path $artifact 'ddraw.dll'
$buildFile = Join-Path $source 'out/build/msvc-x86/RelWithDebInfo/ddraw.dll'
$patch = Join-Path $launchFiles 'SacredBild-PC.patch'

if ((& git -C $source rev-parse HEAD) -ne $commit -or $LASTEXITCODE -ne 0) {
    throw "Expected SacredBild at revision $commit. Run build-controller.ps1 first."
}
if ((& git -C $vcpkg rev-parse HEAD) -ne $vcpkgCommit -or $LASTEXITCODE -ne 0) {
    throw "Expected vcpkg at revision $vcpkgCommit."
}
$workingPatch = (& git -C $source diff --no-color --binary HEAD) -join "`n"
if ($LASTEXITCODE -ne 0 -or $workingPatch -cne ((Get-Content -LiteralPath $patch) -join "`n")) {
    throw 'The SacredBild source checkout differs from the release patch.'
}
$dllHash = (Get-FileHash -LiteralPath $compiled).Hash
$patchHash = (Get-FileHash -LiteralPath $patch).Hash
if ($dllHash -ne (Get-FileHash -LiteralPath $buildFile).Hash -or
    $patchHash -ne (Get-FileHash -LiteralPath (Join-Path $artifact 'SacredBild-PC.patch')).Hash) {
    throw 'The DLL or recorded patch differs from the current build outputs.'
}
if ([Diagnostics.FileVersionInfo]::GetVersionInfo($compiled).ProductName -ne 'SacredBild') {
    throw 'Expected a SacredBild DLL.'
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
[void][IO.Directory]::CreateDirectory($payload)
$sourceArchive = Join-Path $stage 'upstream.zip'
# Exclude documentation screenshots and demo assets. The only included graphics are the CC0 controller atlas.
& git -C $source archive --format=zip -o $sourceArchive $commit -- . `
    ':(exclude)docs/images' ':(exclude)src/gear/examples' ':(exclude)src/gear/res/GearIcons.ttf' `
    ':(exclude)tools/sandbox/fuzz/mods/fuzz/checker.png'
if ($LASTEXITCODE -ne 0) { throw 'Could not archive SacredBild source.' }
$bundledSource = Join-Path $payload 'source/SacredBild'
[IO.Compression.ZipFile]::ExtractToDirectory($sourceArchive, $bundledSource)
$sourceGit = Join-Path $source '.git'
& git -C $bundledSource --git-dir $sourceGit --work-tree $bundledSource apply --check $patch
if ($LASTEXITCODE -ne 0) { throw 'The release patch does not apply to the bundled source.' }
& git -C $bundledSource --git-dir $sourceGit --work-tree $bundledSource apply $patch
if ($LASTEXITCODE -ne 0) { throw 'Could not produce the corresponding modified source.' }
& git -C $bundledSource --git-dir $sourceGit --work-tree $bundledSource apply --reverse --check $patch
if ($LASTEXITCODE -ne 0) { throw 'The modified source does not match the release patch.' }

$downloads = @(
    'bzip2-1.0.8.tar.gz', 'freetype-freetype-VER-2-15-0.tar.gz', 'google-brotli-v1.2.1.tar.gz',
    'greg7mdp-gtl-v1.3.1.tar.gz', 'iboB-itlib-v1.12.2.tar.gz',
    'imgui-proggyclean-license-139ec08a38096161291792313ef5803fc4f0e37b.txt',
    'imgui-proggyforever-license-f8868ba43bb42c4d88454d03ad81cbd139789f72.txt',
    'libsdl-org-SDL-release-3.4.12.tar.gz', 'LuaJIT-LuaJIT-96f7b297326e9fd454b7186c6858b2773f94a0dc.tar.gz',
    'madler-zlib-v1.4.tar.gz', 'martinus-robin-hood-hashing-3.11.5.tar.gz',
    'microsoft-Detours-1dbd4ea281d73d478aa8d09a8b83fbd265f715f7.tar.gz', 'mikke89-RmlUi-6.3.tar.gz',
    'nothings-stb-2c980bb59875b0d32144a71867fbdebb2f77cd20.tar.gz', 'ocornut-imgui-v1.93.0.tar.gz',
    'pnggroup-libpng-v1.6.59.tar.gz', 'skywind3000-kcp-fbd716b257628036375b94061a38a188ea4ed0c8.tar.gz'
)
$downloadPath = Join-Path $payload 'source/downloads'
[void][IO.Directory]::CreateDirectory($downloadPath)
foreach ($file in $downloads) {
    Copy-Item -LiteralPath (Join-Path $vcpkg ('downloads/' + $file)) -Destination $downloadPath
}
$notices = Join-Path $payload 'source/dependency-licenses'
[void][IO.Directory]::CreateDirectory($notices)
$packages = @('brotli', 'bzip2', 'detours', 'freetype', 'gtl', 'imgui', 'itlib', 'kcp', 'libpng', 'luajit',
    'rmlui', 'robin-hood-hashing', 'sdl3', 'stb', 'zlib')
foreach ($package in $packages) {
    $notice = Join-Path $source "vcpkg_installed/x86-windows-static/share/$package/copyright"
    Copy-Item -LiteralPath $notice -Destination (Join-Path $notices ($package + '.txt'))
}

Copy-Item -LiteralPath $compiled -Destination $payload
Copy-Item -LiteralPath (Join-Path $bundledSource 'LICENSE') -Destination (Join-Path $payload 'LICENSE.txt')
Copy-Item -LiteralPath (Join-Path $launchFiles 'SacredBild-LEEME.txt') -Destination (Join-Path $payload 'LEEME.txt')
Copy-Item -LiteralPath (Join-Path $launchFiles 'build-sacredbild-source.ps1') -Destination (Join-Path $payload 'source/Build.ps1')
Copy-Item -LiteralPath $patch -Destination (Join-Path $payload 'source')
$textureTools = Join-Path $payload 'source/texture-tools'
[void][IO.Directory]::CreateDirectory($textureTools)
foreach ($file in @('build_windows_pack.py', 'texture_pack_build.py')) {
    Copy-Item -LiteralPath (Join-Path $repo ('windows/textures/' + $file)) -Destination $textureTools
}
@(
    'Upstream: https://github.com/kirides/sacred-bild',
    "SacredBild revision: $commit", "vcpkg revision: $vcpkgCommit",
    'Target: ddraw, Win32 x86, RelWithDebInfo',
    "ddraw.dll SHA256: $dllHash", "SacredBild-PC.patch SHA256: $patchHash"
) | Set-Content -LiteralPath (Join-Path $payload 'SOURCE-MANIFEST.txt') -Encoding ascii

[void][IO.Directory]::CreateDirectory((Split-Path $OutputZip -Parent))
$temporaryZip = $OutputZip + '.' + [Guid]::NewGuid().ToString('N') + '.tmp'
try {
    [IO.Compression.ZipFile]::CreateFromDirectory($payload, $temporaryZip, [IO.Compression.CompressionLevel]::Optimal, $false)
    $archive = [IO.Compression.ZipFile]::OpenRead($temporaryZip)
    try {
        $paths = @($archive.Entries | ForEach-Object { $_.FullName.Replace('\', '/') })
        $binaries = @($paths | Where-Object { $_ -match '\.(exe|dll|lib|pak|pdb|bmp|tga|png|jpg|gif|ttf|wav|mp3|ico)$' })
        $expected = @('ddraw.dll', 'source/SacredBild/src/bild/controller/prompts.png')
        if (Compare-Object $binaries $expected -CaseSensitive) { throw 'Unexpected binaries or graphics in the SacredBild archive.' }
    } finally { $archive.Dispose() }

    if ([IO.File]::Exists($OutputZip)) { [IO.File]::Replace($temporaryZip, $OutputZip, [NullString]::Value) }
    else { [IO.File]::Move($temporaryZip, $OutputZip) }
} finally {
    [IO.File]::Delete($temporaryZip)
}
Get-FileHash -LiteralPath $OutputZip -Algorithm SHA256
