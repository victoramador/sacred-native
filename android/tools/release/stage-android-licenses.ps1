param(
    [Parameter(Mandatory)] [string] $Sdl,
    [Parameter(Mandatory)] [string] $FreeType,
    [Parameter(Mandatory)] [string] $Ndk,
    [Parameter(Mandatory)] [string] $Destination
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$notices = [ordered] @{
    'SacredNative.txt' = Join-Path $root '../LICENSE'
    'SDL2.txt' = Join-Path $Sdl 'LICENSE.txt'
    'FreeType.txt' = Join-Path $FreeType 'docs/FTL.TXT'
    'FreeType-licensing.txt' = Join-Path $FreeType 'LICENSE.TXT'
    'FreeType-bdf.txt' = Join-Path $FreeType 'src/bdf/README'
    'FreeType-pcf.txt' = Join-Path $FreeType 'src/pcf/README'
    'NDK-NOTICE.txt' = Join-Path $Ndk 'NOTICE'
    'NDK-NOTICE.toolchain.txt' = Join-Path $Ndk 'NOTICE.toolchain'
    'Bochs-LGPL.txt' = Join-Path $root 'third_party/bochs/COPYING'
    'SoftFloat3e.txt' = Join-Path $root 'third_party/bochs/softfloat3e/COPYING.txt'
    'recomp-kit-MIT.txt' = Join-Path $root 'third_party/recomp-kit/LICENSE'
    'recomp-kit-NOTICE.txt' = Join-Path $root 'third_party/recomp-kit/NOTICE'
    'minimp3-CC0.txt' = Join-Path $root 'third_party/minimp3/LICENSE'
}
$embedded = [ordered] @{
    'stb_image.txt' = @(
        (Join-Path $root 'third_party/stb/stb_image.h'),
        'This software is available under 2 licenses'
    )
    'stb_image_write.txt' = @(
        (Join-Path $root 'third_party/stb/stb_image_write.h'),
        'This software is available under 2 licenses'
    )
    'dr_wav.txt' = @(
        (Join-Path $root 'third_party/dr_libs/dr_wav.h'),
        'This software is available as a choice of the following licenses'
    )
    'FreeType-gzip-zlib.txt' = @(
        (Join-Path $FreeType 'src/gzip/zlib.h'),
        'zlib.h -- interface of the'
    )
}

foreach ($source in $notices.Values) {
    if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "Missing license file: $source"
    }
}
$embeddedNotices = @{}
foreach ($entry in $embedded.GetEnumerator()) {
    $header, $marker = $entry.Value
    $text = Get-Content -LiteralPath $header -Raw -Encoding UTF8
    $start = $text.LastIndexOf($marker, [StringComparison]::Ordinal)
    if ($start -lt 0) { throw "License marker not found: $header" }
    $end = $text.IndexOf('*/', $start, [StringComparison]::Ordinal)
    if ($end -le $start) { throw "Unterminated license notice: $header" }
    $embeddedNotices[$entry.Key] = $text.Substring($start, $end - $start).Trim()
}

$target = (New-Item -ItemType Directory -Force -Path $Destination).FullName
foreach ($entry in $notices.GetEnumerator()) {
    Copy-Item -LiteralPath $entry.Value -Destination (Join-Path $target $entry.Key) -Force
}
$utf8 = [Text.UTF8Encoding]::new($false)
foreach ($entry in $embeddedNotices.GetEnumerator()) {
    [IO.File]::WriteAllText((Join-Path $target $entry.Key), $entry.Value + "`n", $utf8)
}

$summary = @'
Sacred Native for Android
Copyright (C) 2026 Sacred Native contributors.

The original project code is provided under GNU GPL version 3 or later.
See SacredNative.txt and the corresponding source offered with this release.

This software is based in part on the work of the FreeType Team.
It also uses SDL2, Berkeley SoftFloat, Bochs numerics, LLVM libc++, recomp-kit,
minimp3, dr_wav, stb_image and stb_image_write. Their notices accompany this file.
The upstream recomp-kit notice also lists components outside the vendored subset.
'@
[IO.File]::WriteAllText((Join-Path $target 'Android-notices.txt'), $summary + "`n", $utf8)
