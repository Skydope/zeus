using namespace System.IO

param(
    [Parameter(Mandatory)]
    [ValidateSet('check', 'register', 'refresh')]
    [string]$Action,

    [Parameter()]
    [string]$ConfigFile = "$PSScriptRoot\zeus_config.json"
)

function Get-ScriptHash {
    param([string]$FilePath)

    if (-not (Test-Path $FilePath)) {
        return $null
    }

    $stream = [File]::OpenRead($FilePath)
    try {
        $sha256 = [Security.Cryptography.SHA256]::Create()
        $hashBytes = $sha256.ComputeHash($stream)
        return [System.BitConverter]::ToString($hashBytes).Replace('-', '').ToLowerInvariant()
    }
    finally {
        $stream.Close()
    }
}

function Register-Integrity {
    param(
        [string]$ConfigPath,
        [string]$IntegrityFile
    )

    $scriptsToCheck = @(
        "$PSScriptRoot\Private\CryptoUtils.ps1",
        "$PSScriptRoot\zeus_core.ps1",
        $ConfigPath
    )

    $hashes = @{}
    foreach ($script in $scriptsToCheck) {
        if (Test-Path $script) {
            $name = [IO.Path]::GetFileName($script)
            $hashes[$name] = Get-ScriptHash -FilePath $script
        }
    }

    $timestamp = Get-Date -Format "yyyy-MM-ddTHH:mm:ss"
    $entry = @{
        timestamp = $timestamp
        hashes = $hashes
    } | ConvertTo-Json -Compress

    $dir = Split-Path $IntegrityFile -Parent
    if (-not (Test-Path $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }

    Add-Content -Path $IntegrityFile -Value $entry
    return $true
}

function Check-Integrity {
    param(
        [string]$ConfigPath,
        [string]$IntegrityFile
    )

    if (-not (Test-Path $IntegrityFile)) {
        return @{
            success = $false
            message = "Integrity file not found. Run with -Action register first."
            compromised = @()
        }
    }

    $scriptsToCheck = @(
        "$PSScriptRoot\Private\CryptoUtils.ps1",
        "$PSScriptRoot\zeus_core.ps1",
        $ConfigPath
    )

    $compromised = @()
    $lastEntry = Get-Content $IntegrityFile | Select-Object -Last 1 | ConvertFrom-Json
    $storedHashes = $lastEntry.hashes

    foreach ($script in $scriptsToCheck) {
        if (-not (Test-Path $script)) {
            continue
        }

        $name = [IO.Path]::GetFileName($script)
        $currentHash = Get-ScriptHash -FilePath $script

        if ($storedHashes.PSObject.Properties.Name -contains $name) {
            if ($storedHashes.$name -ne $currentHash) {
                $compromised += $name
            }
        }
    }

    if ($compromised.Count -gt 0) {
        return @{
            success = $false
            message = "Integrity check FAILED. Modified files: $($compromised -join ', ')"
            compromised = $compromised
        }
    }

    return @{
        success = $true
        message = "Integrity check PASSED. All files verified."
        compromised = @()
    }
}

function Refresh-Integrity {
    param(
        [string]$ConfigPath,
        [string]$IntegrityFile
    )

    return Register-Integrity -ConfigPath $ConfigPath -IntegrityFile $IntegrityFile
}

$config = Get-Content $ConfigFile -Raw -ErrorAction SilentlyContinue | ConvertFrom-Json
if (-not $config) {
    Write-Error "Failed to load config: $ConfigFile"
    exit 1
}

$integrityPath = $ExecutionContext.InvokeCommand.ExpandString($config.paths.integrity_file)

switch ($Action) {
    'register' {
        $result = Register-Integrity -ConfigPath $ConfigFile -IntegrityFile $integrityPath
        if ($result) {
            Write-Host "SUCCESS: Integrity registered"
        }
    }
    'check' {
        $result = Check-Integrity -ConfigPath $ConfigFile -IntegrityFile $integrityPath
        if (-not $result.success) {
            Write-Host "ERROR: $($result.message)" -ForegroundColor Red
            exit 1
        } else {
            Write-Host "OK: $($result.message)" -ForegroundColor Green
        }
    }
    'refresh' {
        $result = Refresh-Integrity -ConfigPath $ConfigFile -IntegrityFile $integrityPath
        if ($result) {
            Write-Host "SUCCESS: Integrity refreshed"
        }
    }
}

# SIG # Begin signature block
# MIIFwgYJKoZIhvcNAQcCoIIFszCCBa8CAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCCl2LtbQjPvH3/r
# v2lv9AUkQvHkJKTZkf7EVJ3FDAzHgKCCAygwggMkMIICDKADAgECAhAYpaLSdtV3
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
# ARUwLwYJKoZIhvcNAQkEMSIEIHPLtWHFKDDFvzIDpGt0AwrSd6To7dN2dvSWJ/Ps
# fQx/MA0GCSqGSIb3DQEBAQUABIIBABXDaSgnTfA3Omzg9NgE2+/uxqk8jlcgjJ6+
# IwPvvOUH+HB+jewTWwvKW+ckfvZKvYc22p6Z27xu7A11SHFXlQLRmY8cLvj2zcj+
# q3im2iXvdLsMF4Aabcq7c5154IHBCaYcEVzRY7YwGritu9JT8D1xQv2OSs+sQ2s6
# bkEIVqczIjZcuEjbwgqC7opFUzxdV4aobX8ByC5Btf2UacZBab78ySZDu2gCnTQb
# tpeUC9C/0kEAavcQRBAFF8IQdyFGSV4BPOh9iqAAWPHNkvm8xwHZDHzPxQLcRnjA
# YjojEY4pwSRsWlMMmBKqU3CNGuCzb19Bk3/0+9NGqjFjinMajk8=
# SIG # End signature block
