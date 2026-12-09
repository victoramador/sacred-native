param(
    [Parameter(Mandatory)] [string] $Sdk,
    [Parameter(Mandatory)] [string] $Jdk,
    [string] $UnsignedApk,
    [string] $SignedApk,
    [switch] $CreateLocalKey
)

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../..')).Path
$keys = Join-Path $root 'build/release-signing-private'
$certificate = 'sacred-native-release'
$passwordVariable = 'SACRED_ANDROID_RELEASE_PASSWORD'
$tools = Join-Path $Sdk 'build-tools/36.0.0'
. (Join-Path $PSScriptRoot 'android-drive-signature.ps1')
if (([bool]$UnsignedApk -ne [bool]$SignedApk) -or (!$UnsignedApk -and !$CreateLocalKey)) {
    throw 'Indica ambos APK para firmar, o usa -CreateLocalKey sin APK para preparar la clave y su huella.'
}
$unsigned = if ($UnsignedApk) { (Resolve-Path -LiteralPath $UnsignedApk).Path }
$output = if ($SignedApk) { $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($SignedApk) }
if ($output -and $output -eq $unsigned) { throw 'Elige rutas diferentes para la entrada y el APK firmado.' }

function Invoke-Tool([string] $command, [string[]] $arguments) {
    & $command @arguments
    if ($LASTEXITCODE -ne 0) { throw "Falló $command (código $LASTEXITCODE)." }
}

$env:JAVA_HOME = (Resolve-Path -LiteralPath $Jdk).Path
if ($unsigned) {
    $badging = & (Join-Path $tools 'aapt2.exe') dump badging $unsigned
    if ($LASTEXITCODE -ne 0 -or -not ($badging -match "package: name='dev\.sacredgold\.nativeapp'") -or
        ($badging -match 'application-debuggable')) {
        throw 'La entrada debe ser el APK público de Sacred Native.'
    }
}

$keystore = Join-Path $keys 'sacred-native-release.p12'
$password = Join-Path $keys 'password.dpapi'
$signed = if ($output) { "$output.$([Guid]::NewGuid().ToString('N')).apk" }
try {
    if (-not (Test-Path -LiteralPath $keys)) {
        if (-not $CreateLocalKey) { throw 'No hay clave local. Usa -CreateLocalKey para crearla.' }
        $staging = Join-Path (Split-Path -Parent $keys) ('release-key-' + [Guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $staging
        $stageKey = Join-Path $staging 'sacred-native-release.p12'
        $stagePassword = Join-Path $staging 'password.dpapi'
        try {
            $bytes = New-Object byte[] 32
            $random = [Security.Cryptography.RandomNumberGenerator]::Create()
            try { $random.GetBytes($bytes) } finally { $random.Dispose() }
            $plain = [Convert]::ToBase64String($bytes)
            [Array]::Clear($bytes, 0, $bytes.Length)
            [Environment]::SetEnvironmentVariable($passwordVariable, $plain, 'Process')
            ConvertFrom-SecureString (ConvertTo-SecureString $plain -AsPlainText -Force) |
                Set-Content -LiteralPath $stagePassword -Encoding ascii
            $plain = $null
            Invoke-Tool (Join-Path $Jdk 'bin/keytool.exe') @('-genkeypair', '-keystore', $stageKey,
                '-storetype', 'PKCS12', '-storepass:env', $passwordVariable, '-alias', $certificate, '-dname',
                'CN=Sacred Native Android Release', '-keyalg', 'RSA', '-keysize', '3072', '-validity', '10000')
            $resolved = (Resolve-Path -LiteralPath $staging).Path
            if ((Split-Path -Parent $resolved) -ne (Split-Path -Parent $keys)) {
                throw 'La carpeta temporal de firma está fuera del directorio privado.'
            }
            Move-Item -LiteralPath $resolved -Destination $keys
        } finally {
            if (Test-Path -LiteralPath $stageKey) { Remove-Item -LiteralPath $stageKey }
            if (Test-Path -LiteralPath $stagePassword) { Remove-Item -LiteralPath $stagePassword }
            if (Test-Path -LiteralPath $staging) { Remove-Item -LiteralPath $staging }
        }
    }

    if (-not (Test-Path -LiteralPath $keystore -PathType Leaf) -or
        -not (Test-Path -LiteralPath $password -PathType Leaf)) {
        throw 'Faltan archivos de la clave local. Conserva el almacén original para las actualizaciones.'
    }
    $secure = ConvertTo-SecureString ((Get-Content -LiteralPath $password -Raw).Trim())
    $credential = [System.Management.Automation.PSCredential]::new($certificate, $secure)
    [Environment]::SetEnvironmentVariable($passwordVariable, $credential.GetNetworkCredential().Password, 'Process')
    if (!$unsigned) {
        $details = & (Join-Path $Jdk 'bin/keytool.exe') -list -v -keystore $keystore -storetype PKCS12 `
            '-storepass:env' $passwordVariable -alias $certificate
        if ($LASTEXITCODE -ne 0) { throw 'No se pudo leer la huella de la clave local.' }
        $fingerprint = $details | Select-String 'SHA1:'
        if (!$fingerprint) { throw 'No se encontró la huella SHA-1 de la clave local.' }
        $fingerprint.Line.Trim()
        return
    }
    Invoke-Tool (Join-Path $tools 'apksigner.bat') @('sign', '--ks', $keystore, '--ks-key-alias', $certificate,
        '--ks-pass', "env:$passwordVariable", '--key-pass', "env:$passwordVariable",
        '--v4-signing-enabled', 'false', '--out', $signed, $unsigned)
    Assert-SacredAndroidDriveSignature $tools $signed
    Invoke-Tool (Join-Path $tools 'zipalign.exe') @('-c', '-P', '16', '4', $signed)
    Move-Item -LiteralPath $signed -Destination $output -Force
    Get-FileHash -LiteralPath $output -Algorithm SHA256
} finally {
    [Environment]::SetEnvironmentVariable($passwordVariable, $null, 'Process')
    if ($signed -and (Test-Path -LiteralPath $signed)) { Remove-Item -LiteralPath $signed }
}
