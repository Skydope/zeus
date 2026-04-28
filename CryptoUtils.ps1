# Zeus v5.0 — CryptoUtils.ps1
# Funciones criptográficas puras para Zeus Security Utilities
# Aucune logique de negocio - solo operaciones criptográficas

using namespace System.Security.Cryptography
using namespace System.Text

#region Get-SecureRandomBytes
function Get-SecureRandomBytes {
    <#
    .SYNOPSIS
        Genera bytes aleatorios usando RNG criptográfico
    .PARAMETER Length
        Cantidad de bytes a generar
    #>
    param(
        [Parameter(Mandatory)]
        [ValidateRange(1, 1024)]
        [int]$Length
    )

    $bytes = New-Object byte[] $Length
    $rng = [RandomNumberGenerator]::Create()
    $rng.GetBytes($bytes)
    return $bytes
}
#endregion

#region Save-PasswordHash
function Save-PasswordHash {
    <#
    .SYNOPSIS
        Guarda hash de contraseña usando PBKDF2-SHA256
    .PARAMETER Password
        Contraseña en texto plano
    .PARAMETER HashFile
        Path al archivo donde guardar el hash
    .PARAMETER Iterations
        Cantidad de iteraciones PBKDF2 (default: 100000)
    #>
    param(
        [Parameter(Mandatory)]
        [SecureString]$Password,

        [Parameter(Mandatory)]
        [string]$HashFile,

        [int]$Iterations = 100000
    )

    $plainText = [Marshal]::PtrToStringBSTR([Marshal]::SecureStringToBSTR($Password))
    try {
        $saltBytes = Get-SecureRandomBytes -Length 32

        $pbkdf2 = [Rfc2898DeriveBytes]::new(
            $plainText,
            $saltBytes,
            $Iterations,
            [HashAlgorithmName]::SHA256
        )
        $hashBytes = $pbkdf2.GetBytes(32)

        $saltB64 = [Convert]::ToBase64String($saltBytes)
        $hashB64 = [Convert]::ToBase64String($hashBytes)

        $stored = "PBKDF2`$SHA256`$$Iterations`$$saltB64`$$hashB64"

        $dir = Split-Path $HashFile -Parent
        if (-not (Test-Path $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }

        [File]::WriteAllText($HashFile, $stored)
        return $true
    }
    finally {
        $plainBytes = [Text.Encoding]::UTF8.GetBytes($plainText)
        [Array]::Clear($plainBytes, 0, $plainBytes.Length)
    }
}
#endregion

#region Test-PasswordHash
function Test-PasswordHash {
    <#
    .SYNOPSIS
        Valida contraseña contra hash almacenado (comparacion en tiempo constante)
    .PARAMETER Password
        Contraseña a verificar
    .PARAMETER HashFile
        Path al archivo de hash
    #>
    param(
        [Parameter(Mandatory)]
        [SecureString]$Password,

        [Parameter(Mandatory)]
        [string]$HashFile
    )

    if (-not (Test-Path $HashFile)) {
        return $false
    }

    $stored = [File]::ReadAllText($HashFile).Trim()
    $parts = $stored.Split('$')

    if ($parts.Length -ne 5) {
        return $false
    }

    $iterations = [int]$parts[2]
    $saltBytes = [Convert]::FromBase64String($parts[3])
    $storedHashBytes = [Convert]::FromBase64String($parts[4])

    $plainText = [Marshal]::PtrToStringBSTR([Marshal]::SecureStringToBSTR($Password))
    try {
        $pbkdf2 = [Rfc2898DeriveBytes]::new(
            $plainText,
            $saltBytes,
            $iterations,
            [HashAlgorithmName]::SHA256
        )
        $inputHashBytes = $pbkdf2.GetBytes(32)

        $match = [CryptographicOperations]::FixedTimeEquals($inputHashBytes, $storedHashBytes)
        return $match
    }
    finally {
        if ($null -ne $plainText) {
            $plainBytes = [Text.Encoding]::UTF8.GetBytes($plainText)
            [Array]::Clear($plainBytes, 0, $plainBytes.Length)
        }
    }
}
#endregion

#region Encrypt-FileAuth
function Encrypt-FileAuth {
    <#
    .SYNOPSIS
        Encripta archivo usando AES-256-CBC + HMAC-SHA256
    .DESCRIPTION
        Formato de salida: MAGIC(6)|SALT(32)|IV(16)|HMAC(32)|CIPHERTEXT
    .PARAMETER InputFile
        Path al archivo a encriptar
    .PARAMETER OutputFile
        Path al archivo de salida
    .PARAMETER Password
        Contraseña para derivar claves
    #>
    param(
        [Parameter(Mandatory)]
        [string]$InputFile,

        [Parameter(Mandatory)]
        [string]$OutputFile,

        [Parameter(Mandatory)]
        [SecureString]$Password
    )

    if (-not (Test-Path $InputFile)) {
        throw "Input file not found: $InputFile"
    }

    $plainText = [Marshal]::PtrToStringBSTR([Marshal]::SecureStringToBSTR($Password))
    try {
        $saltBytes = Get-SecureRandomBytes -Length 32

        $pbkdf2Enc = [Rfc2898DeriveBytes]::new(
            $plainText,
            $saltBytes,
            100000,
            [HashAlgorithmName]::SHA256
        )
        $encKey = $pbkdf2Enc.GetBytes(32)

        $pbkdf2Mac = [Rfc2898DeriveBytes]::new(
            $plainText + "_mac",
            $saltBytes,
            100000,
            [HashAlgorithmName]::SHA256
        )
        $macKey = $pbkdf2Mac.GetBytes(32)

        $ivBytes = Get-SecureRandomBytes -Length 16

        $aes = [Aes]::Create()
        $aes.Key = $encKey
        $aes.IV = $ivBytes
        $aes.Mode = [CipherMode]::CBC
        $aes.Padding = [PaddingMode]::PKCS7

        $plainBytes = [File]::ReadAllBytes($InputFile)
        $encryptor = $aes.CreateEncryptor()
        $cipherText = $encryptor.TransformFinalBlock($plainBytes, 0, $plainBytes.Length)

        $hmac = [HMACSHA256]::new($macKey)
        $dataToMac = $saltBytes + $ivBytes + $cipherText
        $macBytes = $hmac.ComputeHash($dataToMac)

        $magicBytes = [Text]::Encoding::ASCII.GetBytes("ZEUS5")
        $output = $magicBytes + $saltBytes + $ivBytes + $macBytes + $cipherText

        [File]::WriteAllBytes($OutputFile, $output)
        return $true
    }
    finally {
        if ($null -ne $plainText) {
            $plainBytes = [Text.Encoding]::UTF8.GetBytes($plainText)
            [Array]::Clear($plainBytes, 0, $plainBytes.Length)
        }
    }
}
#endregion

#region Decrypt-FileAuth
function Decrypt-FileAuth {
    <#
    .SYNOPSIS
        Desencripta archivo ZEUS5 (verifica HMAC antes de descifrar)
    .PARAMETER InputFile
        Path al archivo encriptado
    .PARAMETER OutputFile
        Path al archivo de salida
    .PARAMETER Password
        Contraseña para derivar claves
    #>
    param(
        [Parameter(Mandatory)]
        [string]$InputFile,

        [Parameter(Mandatory)]
        [string]$OutputFile,

        [Parameter(Mandatory)]
        [SecureString]$Password
    )

    if (-not (Test-Path $InputFile)) {
        throw "Input file not found: $InputFile"
    }

    $fileBytes = [File]::ReadAllBytes($InputFile)

    if ($fileBytes.Length -lt 86) {
        throw "File too small to be valid ZEUS5 format"
    }

    $magicBytes = $fileBytes[0..5]
    $magicStr = [Text.Encoding]::ASCII.GetString($magicBytes)
    if ($magicStr -ne "ZEUS5") {
        throw "Invalid file format: expected ZEUS5, got $magicStr"
    }

    $saltBytes = $fileBytes[6..37]
    $ivBytes = $fileBytes[38..53]
    $storedMacBytes = $fileBytes[54..85]
    $cipherText = $fileBytes[86..($fileBytes.Length - 1)]

    $plainText = [Marshal]::PtrToStringBSTR([Marshal]::SecureStringToBSTR($Password))
    try {
        $pbkdf2Enc = [Rfc2898DeriveBytes]::new(
            $plainText,
            $saltBytes,
            100000,
            [HashAlgorithmName]::SHA256
        )
        $encKey = $pbkdf2Enc.GetBytes(32)

        $pbkdf2Mac = [Rfc2898DeriveBytes]::new(
            $plainText + "_mac",
            $saltBytes,
            100000,
            [HashAlgorithmName]::SHA256
        )
        $macKey = $pbkdf2Mac.GetBytes(32)

        $hmac = [HMACSHA256]::new($macKey)
        $dataToMac = $saltBytes + $ivBytes + $cipherText
        $computedMac = $hmac.ComputeHash($dataToMac)

        if (-not [CryptographicOperations]::FixedTimeEquals($storedMacBytes, $computedMac)) {
            throw "HMAC verification failed - file corrupted or tampered"
        }

        $aes = [Aes]::Create()
        $aes.Key = $encKey
        $aes.IV = $ivBytes
        $aes.Mode = [CipherMode]::CBC
        $aes.Padding = [PaddingMode]::PKCS7

        $decryptor = $aes.CreateDecryptor()
        $plainBytes = $decryptor.TransformFinalBlock($cipherText, 0, $cipherText.Length)

        [File]::WriteAllBytes($OutputFile, $plainBytes)
        return $true
    }
    finally {
        if ($null -ne $plainText) {
            $plainBytes = [Text.Encoding]::UTF8.GetBytes($plainText)
            [Array]::Clear($plainBytes, 0, $plainBytes.Length)
        }
    }
}
#endregion

#region Remove-SecureFile
function Remove-SecureFile {
    <#
    .SYNOPSIS
        Elimina archivo de forma segura (sobrescritura + delete)
    .PARAMETER FilePath
        Path al archivo a eliminar
    .PARAMETER Passes
        Cantidad de pasadas de sobrescritura (default: 3)
    #>
    param(
        [Parameter(Mandatory)]
        [string]$FilePath,

        [int]$Passes = 3
    )

    if (-not (Test-Path $FilePath)) {
        return $false
    }

    $fileInfo = [File]::new($FilePath)
    $fileSize = $fileInfo.Length

    $random = [RandomNumberGenerator]::Create()

    for ($i = 0; $i -lt $Passes; $i++) {
        $overwriteBytes = New-Object byte[] $fileSize
        $random.GetBytes($overwriteBytes)
        [File]::WriteAllBytes($FilePath, $overwriteBytes)
    }

    [File]::Delete($FilePath)
    return $true
}
#endregion

#region Get-FileHash256
function Get-FileHash256 {
    <#
    .SYNOPSIS
        Calcula SHA-256 de un archivo
    #>
    param(
        [Parameter(Mandatory)]
        [string]$FilePath
    )

    if (-not (Test-Path $FilePath)) {
        throw "File not found: $FilePath"
    }

    $stream = [File]::OpenRead($FilePath)
    try {
        $sha256 = [SHA256]::Create()
        $hashBytes = $sha256.ComputeHash($stream)
        return [Convert]::ToHexString($hashBytes).ToLowerInvariant()
    }
    finally {
        $stream.Close()
    }
}
#endregion

#region Class Wrappers for zeus_core.ps1
class PasswordHasher {
    static [bool] Save([System.Security.SecureString]$Password, [string]$HashFile) {
        return Save-PasswordHash -Password $Password -HashFile $HashFile
    }
}

class PasswordValidator {
    static [bool] Validate([System.Security.SecureString]$Password, [string]$HashFile) {
        return Test-PasswordHash -Password $Password -HashFile $HashFile
    }
}

class FileEncryptor {
    static [bool] Encrypt([string]$InputFile, [string]$OutputFile, [System.Security.SecureString]$Password) {
        return Encrypt-FileAuth -InputFile $InputFile -OutputFile $OutputFile -Password $Password
    }
}

class FileDecryptor {
    static [bool] Decrypt([string]$InputFile, [string]$OutputFile, [System.Security.SecureString]$Password) {
        return Decrypt-FileAuth -InputFile $InputFile -OutputFile $OutputFile -Password $Password
    }
}

class FileShredder {
    static [bool] Shred([string]$FilePath) {
        return Remove-SecureFile -FilePath $FilePath -Passes 3
    }
}
#endregion