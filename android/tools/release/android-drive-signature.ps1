function Resolve-SacredAndroidDriveConfig([string] $Configuration) {
    if (!$Configuration) { $Configuration = $env:SACRED_ANDROID_DRIVE_CONFIG }
    if (!$Configuration) { $Configuration = Join-Path $PSScriptRoot '../../../build/drive-config/android-registrations.json' }
    if (!(Test-Path -LiteralPath $Configuration -PathType Leaf)) {
        throw 'Google Drive is required. Supply -DriveAndroidConfig or SACRED_ANDROID_DRIVE_CONFIG with the Android OAuth registrations.'
    }
    (Resolve-Path -LiteralPath $Configuration).Path
}

function Assert-SacredAndroidDriveSignature([string] $BuildTools, [string] $Apk) {
    $manifest = & (Join-Path $BuildTools 'aapt2.exe') dump xmltree $Apk --file AndroidManifest.xml
    if ($LASTEXITCODE -ne 0) { throw 'Could not read the APK AndroidManifest.xml.' }
    $registration = [regex]::Match(($manifest -join "`n"),
        'android:name[^\n]*="dev\.sacredgold\.drive\.registrations"[^\n]*\n[^\n]*android:value[^\n]*="sha1:([0-9a-f,]+)"')
    if (-not $registration.Success) { throw 'The APK is missing its Google Drive certificate registrations. Rebuild the package.' }

    $certificates = & (Join-Path $BuildTools 'apksigner.bat') verify --print-certs $Apk
    if ($LASTEXITCODE -ne 0) { throw 'Could not verify the APK signature.' }
    $registered = $registration.Groups[1].Value.Split(',')
    $signers = @($certificates | ForEach-Object {
        if ($_ -match '^Signer #\d+ certificate SHA-1 digest:\s*([0-9a-f]{40})\s*$') { $Matches[1] }
    })
    if (!$signers.Count -or ($signers | Where-Object { $_ -notin $registered })) {
        throw 'The APK signer is not registered for Google Drive. Register this package and SHA-1 in the shared Google Cloud project before releasing it.'
    }
}
