param(
    [Parameter(Mandatory)]
    [ValidateSet('check', 'register', 'refresh')]
    [string]$Action,

    [Parameter()]
    [string]$ConfigFile = "$PSScriptRoot\zeus_config.json"
)

using namespace System.IO

function Get-ScriptHash {
    param([string]$FilePath)

    if (-not (Test-Path $FilePath)) {
        return $null
    }

    $stream = [File]::OpenRead($FilePath)
    try {
        $sha256 = [Security.Cryptography.SHA256]::Create()
        $hashBytes = $sha256.ComputeHash($stream)
        return [Convert]::ToHexString($hashBytes).ToLowerInvariant()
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
