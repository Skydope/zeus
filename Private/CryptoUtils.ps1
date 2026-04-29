# Zeus v5.0 — CryptoUtils.ps1
# Funciones criptográficas puras para Zeus Security Utilities
# Aucune logique de negocio - solo operaciones criptográficas

function ConvertTo-SecureStringFromPlain {
    param([string]$PlainText)
    $secure = [System.Security.SecureString]::new()
    $PlainText.ToCharArray() | ForEach-Object { $secure.AppendChar($_) }
    return $secure
}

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
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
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
        [System.Security.SecureString]$Password,

        [Parameter(Mandatory)]
        [string]$HashFile,

        [int]$Iterations = 100000
    )

    $plainText = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR([System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password))
    try {
        $saltBytes = Get-SecureRandomBytes -Length 32

        $pbkdf2 = [System.Security.Cryptography.Rfc2898DeriveBytes]::new(
            $plainText,
            $saltBytes,
            $Iterations,
            [System.Security.Cryptography.HashAlgorithmName]::SHA256
        )
        $hashBytes = $pbkdf2.GetBytes(32)

        $saltB64 = [System.Convert]::ToBase64String($saltBytes)
        $hashB64 = [System.Convert]::ToBase64String($hashBytes)

        $stored = "PBKDF2`$SHA256`$$Iterations`$$saltB64`$$hashB64"

        $dir = Split-Path $HashFile -Parent
        if (-not (Test-Path $dir)) {
            New-Item -ItemType Directory -Path $dir -Force | Out-Null
        }

        [System.IO.File]::WriteAllText($HashFile, $stored)
        return $true
    }
    finally {
        $plainBytes = [System.Text.Encoding]::UTF8.GetBytes($plainText)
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
        [System.Security.SecureString]$Password,

        [Parameter(Mandatory)]
        [string]$HashFile
    )

    if (-not (Test-Path $HashFile)) {
        return $false
    }

    $stored = [System.IO.File]::ReadAllText($HashFile).Trim()
    $parts = $stored.Split('$')

    if ($parts.Length -ne 5) {
        return $false
    }

    $iterations = [int]$parts[2]
    $saltBytes = [System.Convert]::FromBase64String($parts[3])
    $storedHashBytes = [System.Convert]::FromBase64String($parts[4])

    $plainText = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR([System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password))
    try {
        $pbkdf2 = [System.Security.Cryptography.Rfc2898DeriveBytes]::new(
            $plainText,
            $saltBytes,
            $iterations,
            [System.Security.Cryptography.HashAlgorithmName]::SHA256
        )
        $inputHashBytes = $pbkdf2.GetBytes(32)

        if ($inputHashBytes.Length -ne $storedHashBytes.Length) { return $false }
        $diff = 0
        for ($i = 0; $i -lt $inputHashBytes.Length; $i++) {
            $diff = $diff -bor ($inputHashBytes[$i] -bxor $storedHashBytes[$i])
        }
        return $diff -eq 0
    }
    finally {
        if ($null -ne $plainText) {
            $plainBytes = [System.Text.Encoding]::UTF8.GetBytes($plainText)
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
        [System.Security.SecureString]$Password
    )

    if (-not (Test-Path $InputFile)) {
        throw "Input file not found: $InputFile"
    }

    $plainText = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR([System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password))
    try {
        $saltBytes = Get-SecureRandomBytes -Length 32

        $pbkdf2Enc = [System.Security.Cryptography.Rfc2898DeriveBytes]::new(
            $plainText,
            $saltBytes,
            100000,
            [System.Security.Cryptography.HashAlgorithmName]::SHA256
        )
        $encKey = $pbkdf2Enc.GetBytes(32)

        $pbkdf2Mac = [System.Security.Cryptography.Rfc2898DeriveBytes]::new(
            $plainText + "_mac",
            $saltBytes,
            100000,
            [System.Security.Cryptography.HashAlgorithmName]::SHA256
        )
        $macKey = $pbkdf2Mac.GetBytes(32)

        $ivBytes = Get-SecureRandomBytes -Length 16

        $aes = [System.Security.Cryptography.Aes]::Create()
        $aes.Key = $encKey
        $aes.IV = $ivBytes
        $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
        $aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7

        $plainBytes = [System.IO.File]::ReadAllBytes($InputFile)
        $encryptor = $aes.CreateEncryptor()
        $cipherText = $encryptor.TransformFinalBlock($plainBytes, 0, $plainBytes.Length)

        $hmac = [System.Security.Cryptography.HMACSHA256]::new($macKey)
        $dataToMac = $saltBytes + $ivBytes + $cipherText
        $macBytes = $hmac.ComputeHash($dataToMac)

        $magicBytes = [System.Text.Encoding]::ASCII.GetBytes("ZEUS5")
        $output = $magicBytes + $saltBytes + $ivBytes + $macBytes + $cipherText

        [System.IO.File]::WriteAllBytes($OutputFile, $output)
        return $true
    }
    finally {
        if ($null -ne $plainText) {
            $plainBytes = [System.Text.Encoding]::UTF8.GetBytes($plainText)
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
        [System.Security.SecureString]$Password
    )

    if (-not (Test-Path $InputFile)) {
        throw "Input file not found: $InputFile"
    }

    $fileBytes = [System.IO.File]::ReadAllBytes($InputFile)

    if ($fileBytes.Length -lt 86) {
        throw "File too small to be valid ZEUS5 format"
    }

    $magicBytes = $fileBytes[0..4]
    $magicStr = [System.Text.Encoding]::ASCII.GetString($magicBytes)
    if ($magicStr -ne "ZEUS5") {
        throw "Invalid file format: expected ZEUS5, got $magicStr"
    }

    $saltBytes = $fileBytes[5..36]
    $ivBytes = $fileBytes[37..52]
    $storedMacBytes = $fileBytes[53..84]
    $cipherText = $fileBytes[85..($fileBytes.Length - 1)]

    $plainText = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR([System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($Password))
    try {
        $pbkdf2Enc = [System.Security.Cryptography.Rfc2898DeriveBytes]::new(
            $plainText,
            $saltBytes,
            100000,
            [System.Security.Cryptography.HashAlgorithmName]::SHA256
        )
        $encKey = $pbkdf2Enc.GetBytes(32)

        $pbkdf2Mac = [System.Security.Cryptography.Rfc2898DeriveBytes]::new(
            $plainText + "_mac",
            $saltBytes,
            100000,
            [System.Security.Cryptography.HashAlgorithmName]::SHA256
        )
        $macKey = $pbkdf2Mac.GetBytes(32)

        $hmac = [System.Security.Cryptography.HMACSHA256]::new($macKey)
        $dataToMac = $saltBytes + $ivBytes + $cipherText
        $computedMac = $hmac.ComputeHash($dataToMac)

        $macMatch = $true
        if ($storedMacBytes.Length -ne $computedMac.Length) { $macMatch = $false }
        else {
            $md = 0
            for ($i = 0; $i -lt $storedMacBytes.Length; $i++) {
                $md = $md -bor ($storedMacBytes[$i] -bxor $computedMac[$i])
            }
            $macMatch = $md -eq 0
        }
        if (-not $macMatch) {
            throw "HMAC verification failed - file corrupted or tampered"
        }

        $aes = [System.Security.Cryptography.Aes]::Create()
        $aes.Key = $encKey
        $aes.IV = $ivBytes
        $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
        $aes.Padding = [System.Security.Cryptography.PaddingMode]::PKCS7

        $decryptor = $aes.CreateDecryptor()
        $plainBytes = $decryptor.TransformFinalBlock($cipherText, 0, $cipherText.Length)

        [System.IO.File]::WriteAllBytes($OutputFile, $plainBytes)
        return $true
    }
    finally {
        if ($null -ne $plainText) {
            $plainBytes = [System.Text.Encoding]::UTF8.GetBytes($plainText)
            [Array]::Clear($plainBytes, 0, $plainBytes.Length)
        }
    }
}
#endregion

#region Remove-SecureFile
function Show-ProgressBar {
    param([int]$Current, [int]$Total, [string]$Message = "Processing")
    Write-Progress -Activity $Message -Status "$Current / $Total" -PercentComplete $(if ($Total -gt 0) { [math]::Round(($Current / $Total) * 100) } else { 0 })
}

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

    $fileSize = (Get-Item $FilePath).Length

    $random = [System.Security.Cryptography.RandomNumberGenerator]::Create()

    for ($i = 0; $i -lt $Passes; $i++) {
        Show-ProgressBar -Current $i -Total $Passes -Message "Sobrescribiendo $(Split-Path $FilePath -Leaf)"
        $overwriteBytes = New-Object byte[] $fileSize
        $random.GetBytes($overwriteBytes)
        [System.IO.File]::WriteAllBytes($FilePath, $overwriteBytes)
    }
    Show-ProgressBar -Current $Passes -Total $Passes

    [System.IO.File]::Delete($FilePath)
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

    $stream = [System.IO.File]::OpenRead($FilePath)
    try {
        $sha256 = [System.Security.Cryptography.SHA256]::Create()
        $hashBytes = $sha256.ComputeHash($stream)
        return [System.BitConverter]::ToString($hashBytes).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $stream.Close()
    }
}
#endregion
# SIG # Begin signature block
# MIIFwgYJKoZIhvcNAQcCoIIFszCCBa8CAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCBVukoJC8Ulm23c
# XQOISTBZ/YndjN35CB5K2bDah5iTMaCCAygwggMkMIICDKADAgECAhAYpaLSdtV3
# jk521IDMuTVeMA0GCSqGSIb3DQEBCwUAMCoxEDAOBgNVBAoMB1NreWRvcGUxFjAU
# BgNVBAMMDVpldXMgU2VjdXJpdHkwHhcNMjYwNDI4MTEzNjU1WhcNMjkwNDI4MTE0
# NjU1WjAqMRAwDgYDVQQKDAdTa3lkb3BlMRYwFAYDVQQDDA1aZXVzIFNlY3VyaXR5
# MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAr6KrFrWC0gfQfwQs4e3P
# xXAFkgHrjb0gSNRyb+T3eqHA3QIon8Gt/KVE1grLfMQJ11eeHPbnlvYtyhfNqQ/H
# cCCKDLjKV0wi+awmTJbGDO3RBmU0q3zvTUKPATqTXltbcAmlIoYnAM8zGcR6hEBR
# k9ST1oR3x5C/y6QLfdJ4KVWNKMD+lZ+606YyUeulenL7ypLweAsDySK0NLTZ55kc
# e5zOwpUHq2h6KwBwTJ6lZyyynImn/aLLDw3ja7mYPaLXIN0T4JLnKeDGtyrftAcX
# k1Zadam9TV5vZcmhH3pLiJQv86dcYNmlM7h1CXpfzKowzUSQILLYlpxeUHOahKDt
# 8QIDAQABo0YwRDAOBgNVHQ8BAf8EBAMCB4AwEwYDVR0lBAwwCgYIKwYBBQUHAwMw
# HQYDVR0OBBYEFC10noutgxXGDwv9lqO/PQaL+QOrMA0GCSqGSIb3DQEBCwUAA4IB
# AQBzzqJWQG+C4OI+JpIjhfsaCz3wYDCaT50//ldeDXOQ8O0SkQbb8PTt6MMG5AE4
# fgbrzjp1wfBzI3ZPzUQb69vOWcwECuzCU96tCzv4c1iq0xk0tnpKhqpBG4ezt4lt
# 0TdIo7B2iikZK6AnZPCFJGLJqpd03OKxnqgqXb+3OAWKJZwGj5A3atkugLWKwQ5l
# 0mi1vOuZBDp4HdkQ+h2hjLxZU9bhzrNo+QKK8oALgdWPYsWXY9jOAvqqOy235iJw
# aZam8QI1AZevvuodtgBigfOo7/yAYgfHMnku3HXKIoJSsA61uG/7dvz6iHwnAOzn
# 9yloTMEV1XCzjBl/EavpyD5EMYIB8DCCAewCAQEwPjAqMRAwDgYDVQQKDAdTa3lk
# b3BlMRYwFAYDVQQDDA1aZXVzIFNlY3VyaXR5AhAYpaLSdtV3jk521IDMuTVeMA0G
# CWCGSAFlAwQCAQUAoIGEMBgGCisGAQQBgjcCAQwxCjAIoAKAAKECgAAwGQYJKoZI
# hvcNAQkDMQwGCisGAQQBgjcCAQQwHAYKKwYBBAGCNwIBCzEOMAwGCisGAQQBgjcC
# ARUwLwYJKoZIhvcNAQkEMSIEIG55RRccqpviPWnvRqnGJQp6GkX8neXHjrsyuFMl
# WgV8MA0GCSqGSIb3DQEBAQUABIIBAFnM4IVMel/GzOXTDO/AkIZ1hrYP9uIyxsuo
# uBHn7p9ZOeXzuUdhlLfp7tZcFLQf8lg7erkPcJ8uIb6aT2qRksXZlI15LXIW372E
# bO11e8/V7rWueglVFH8kQRUbucy/Z4LQIjzQ3HphmCBNU1hArQiY22i4pYfCNZwc
# bRizz98bTWAhiKR27CMumnsf5MrrjVGS2OLRDkn8LbOJ9dcUuc4+eheo6eD8orYZ
# Co2YJd1I8IPmDRz85AILp8fO9EKEuiWxZdSXxCLzL2abLIe/E7a4bA1Ayh1uWpBK
# Y68plw3MhNtfFXsv8jtl7A19nRdWdNj9F3WcwIDz8LonyRNZEmU=
# SIG # End signature block
