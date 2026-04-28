# Zeus v5.0 — zeus_core.ps1
# Core logic, UI, auth, and orchestration

param(
    [Parameter()]
    [string]$ConfigFile = "$PSScriptRoot\zeus_config.json"
)

$SCRIPT_DIR = $PSScriptRoot
if (-not $SCRIPT_DIR) { $SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Path }

$CRYPTO_SCRIPT = "$SCRIPT_DIR\CryptoUtils.ps1"
$INTEGRITY_SCRIPT = "$SCRIPT_DIR\verify_integrity.ps1"

. $CRYPTO_SCRIPT

$SESSION_ID = [System.IO.Path]::GetRandomFileName()
$loginAttempts = 0
$global:zeus_running = $true

function Resolve-PathVariables {
    param([string]$Path)
    $result = $Path
    $envVars = [System.Text.RegularExpressions.Regex]::Matches($Path, '%([^%]+)%')
    foreach ($var in $envVars) {
        $val = [Environment]::GetEnvironmentVariable($var.Groups[1].Value)
        if ($val) { $result = $result.Replace($var.Value, $val) }
    }
    return $result
}

function Load-Config {
    param([string]$Path)

    if (-not (Test-Path $Path)) {
        Write-Error "Config file not found: $Path"
        exit 1
    }

    $config = Get-Content $Path -Raw | ConvertFrom-Json

    $config.paths.hash_file = Resolve-PathVariables $config.paths.hash_file
    $config.paths.log_file = Resolve-PathVariables $config.paths.log_file
    $config.paths.integrity_file = Resolve-PathVariables $config.paths.integrity_file
    if ($config.paths.recovery_key_file) {
        $config.paths.recovery_key_file = Resolve-PathVariables $config.paths.recovery_key_file
    }

    $logDir = Split-Path $config.paths.log_file -Parent
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

    $config.session_id = $SESSION_ID
    return $config
}

function Test-HostileEnvironment {
    $warnings = @()

    $proc = Get-Process -Id $PID -ErrorAction SilentlyContinue
    if ($proc -and (-not $proc.Responding)) {
        $warnings += "Process not responding (possible debugger attached)"
    }

    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        $model = $cs.Model
        $manufacturer = $cs.Manufacturer
        $vmPatterns = 'Virtual|VMware|VirtualBox|QEMU|Hyper-V|Xen|KVM'
        if ($model -match $vmPatterns -or $manufacturer -match $vmPatterns) {
            $warnings += "Virtualized environment detected: $manufacturer $model"
        }
    } catch {
        $warnings += "Could not check virtualization status"
    }

    if ($warnings.Count -gt 0) {
        Write-Host "`n[!] Hostile Environment Warnings:" -ForegroundColor Yellow
        foreach ($w in $warnings) {
            Write-Host "    $w" -ForegroundColor Yellow
        }
        Write-Host "    Continuing in monitoring mode.`n" -ForegroundColor Yellow
    }
}

function Test-AuthorizedUser {
    param(
        [string]$AuthorizedUser,
        [string]$LogFile
    )

    if (-not $AuthorizedUser) { return $true }
    if ($env:USERNAME -eq $AuthorizedUser) { return $true }

    Write-ActivityLog -Message "ACCESO DENEGADO: Usuario no autorizado $env:USERNAME en $env:COMPUTERNAME" -LogFile $LogFile
    Write-Host "`n[!] Este programa solo puede ser ejecutado por su propietario." -ForegroundColor Red
    Write-Host "    Acceso denegado." -ForegroundColor Red
    Start-Sleep -Seconds 3
    exit 1
}

function Write-ActivityLog {
    param(
        [string]$Message,
        [string]$LogFile
    )

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $entry = "[$timestamp] $Message"

    $prevHash = "GENESIS"
    if (Test-Path $LogFile) {
        $lastLine = Get-Content $LogFile -Tail 1 -ErrorAction SilentlyContinue
        if ($lastLine -match 'CHAIN:([A-Fa-f0-9]+)$') {
            $prevHash = $Matches[1]
        }
    }

    $combined = "$prevHash|$entry"
    $combinedBytes = [System.Text.Encoding]::UTF8.GetBytes($combined)
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    $chainHash = [Convert]::ToHexString($sha256.ComputeHash($combinedBytes)).ToLowerInvariant()

    Add-Content -Path $LogFile -Value "$entry | CHAIN:$chainHash"
}

function Show-Header {
    Clear-Host
    Write-Host @"

                      ▒███████▒▓█████  █    ██   ██████                      z$$$$P
                      ▒ ▒ ▒ ▄▀░▓█   ▀  ██  ▓██▒▒██    ▒                     d$$$$"
                      ░ ▒ ▄▀▒░ ▒███   ▓██  ▒██░░ ▓██▄                      .$$$$$
                        ▄▀▒   ░▒▓█  ▄ ▓▓█  ░██░  ▒   ██▒                  z$$$$$
                      ▒███████▒░▒████▒▒▒█████▓ ▒██████▒▒                 z$$$$P
                      ░▒▒ ▓░▒░▒░░ ▒░ ░░▒▓▒ ▒ ▒ ▒ ▒▓▒ ▒ ░                d$$$$$$$$$$"
                      ░░▒ ▒ ░ ▒ ░ ░  ░░░▒░ ░ ░ ░ ░▒  ░ ░               *******$$$
                      ░ ░ ░ ░ ░   ░    ░░░ ░ ░ ░  ░  ░                      .$$$
                        ░ ░       ░  ░   ░           ░                     .$$"
                      ░                                                   4$P"
                    🔐 UTILIDADES DE SEGURIDAD v5.0 🔐                   z$"
                         Desarrollado por Skydope                       zP
"@ -ForegroundColor Green
}

function Get-SecureInput {
    param([string]$Prompt)

    $secureString = Read-Host -AsSecureString -Prompt $Prompt
    if (-not $secureString) { return $null }

    $ptr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureString)
    try {
        $plainText = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)
        return $plainText
    } finally {
        [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
    }
}

function Get-SecureString {
    param([string]$Prompt)
    return Read-Host -AsSecureString -Prompt $Prompt
}

function Show-LoginScreen {
    param(
        [int]$MaxAttempts,
        [int]$LockoutSeconds,
        [string]$HashFile,
        [string]$RecoveryFile
    )

    do {
        Show-Header
        Write-Host "`n[!] Autenticacion requerida" -ForegroundColor Cyan
        Write-Host "    Sistemas de seguridad activos" -ForegroundColor DarkGray
        if ($loginAttempts -gt 0) {
            Write-Host "`n    Intento $loginAttempts de $MaxAttempts" -ForegroundColor Yellow
            $delay = [Math]::Pow(2, $loginAttempts)
            if ($loginAttempts -ge $MaxAttempts) {
                Write-Host "`n    [!] Cuenta bloqueada temporalmente." -ForegroundColor Red
                Write-Host "    Espere $LockoutSeconds segundos o contacte al administrador." -ForegroundColor Red
                Start-Sleep -Seconds $LockoutSeconds
                $loginAttempts = 0
                continue
            }
            if ($loginAttempts -gt 1) {
                Write-Host "    Esperando $delay segundos..." -ForegroundColor Yellow
                Start-Sleep -Seconds $delay
            }
        }
        Write-Host ""

        $password = Get-SecureString -Prompt "    Ingrese su contrasena"
        if (-not $password) { continue }

        $valid = Test-LoginAttempt -Password $password -HashFile $HashFile
        $password = $null
        [GC]::Collect()

        if ($valid) {
            $loginAttempts = 0
            Write-ActivityLog -Message "Acceso autorizado desde $env:COMPUTERNAME" -LogFile $config.paths.log_file
            return $true
        } else {
            $loginAttempts++
            Write-Host "`n    [!] Contrasena incorrecta." -ForegroundColor Red
            Write-ActivityLog -Message "Intento de acceso fallido desde $env:COMPUTERNAME - Usuario: $env:USERNAME" -LogFile $config.paths.log_file
            Start-Sleep -Seconds 1
        }
    } while ($global:zeus_running)

    return $false
}

function Test-LoginAttempt {
    param(
        [System.Security.SecureString]$Password,
        [string]$HashFile
    )

    return [CryptoUtils.PasswordValidator]::Validate($Password, $HashFile)
}

function Initialize-Zeus {
    param([hashtable]$Config)

    $hashFile = $Config.paths.hash_file
    $integrityFile = $Config.paths.integrity_file
    $logFile = $Config.paths.log_file
    $recoveryFile = $Config.paths.recovery_key_file

    $logDir = Split-Path $logFile -Parent
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

    $hashDir = Split-Path $hashFile -Parent
    if (-not (Test-Path $hashDir)) { New-Item -ItemType Directory -Path $hashDir -Force | Out-Null }

    if (Test-Path $hashFile) {
        $content = [System.IO.File]::ReadAllText($hashFile).Trim()
        if ($content -notmatch '^PBKDF2\$') {
            Write-Host "`n[!] Formato de autenticacion antiguo detectado." -ForegroundColor Yellow
            Write-Host "    Migrando a PBKDF2-SHA256 con salt..." -ForegroundColor Yellow
            $result = Migrate-LegacyPassword -HashFile $hashFile -Config $Config
            if (-not $result) {
                Write-Host "    [!] No se pudo migrar. El archivo de hash podria estar corrupto." -ForegroundColor Red
                exit 1
            }
            Write-Host "    [OK] Migracion completada." -ForegroundColor Green
        }
    } else {
        Initialize-FirstSetup -Config $Config
    }

    if (Test-Path $INTEGRITY_SCRIPT) {
        $result = & $INTEGRITY_SCRIPT -Action check -ConfigFile $ConfigFile 2>$null
        $exitCode = $LASTEXITCODE
        if ($exitCode -ne 0) {
            Write-Host "`n[!] ADVERTENCIA DE INTEGRIDAD:" -ForegroundColor Red
            Write-Host "    Los archivos del sistema han sido modificados." -ForegroundColor Red
            Write-Host "    Ejecute verify_integrity.ps1 -Action refresh para actualizar." -ForegroundColor Yellow
            Write-ActivityLog -Message "ALERTA: Integridad comprometida detectada al iniciar" -LogFile $logFile
        }
    }

    Write-ActivityLog -Message "=== Iniciando Zeus Security v5.0 [$SESSION_ID] ===" -LogFile $logFile
}

function Initialize-FirstSetup {
    param([hashtable]$Config)

    $hashFile = $Config.paths.hash_file
    $recoveryFile = $Config.paths.recovery_key_file

    Show-Header
    Write-Host @"

[!] CONFIGURACION INICIAL

    Bienvenido a Zeus Security Utilities v5.0

    Es la primera vez que ejecuta este programa.
    Debe establecer una contrasena maestra.

    IMPORTANTE:
    - Esta contrasena protegera todas las funciones
    - NO hay forma de recuperarla si la olvida
    - Use una contrasena segura y memorable

"@ -ForegroundColor Cyan

    do {
        $pass1 = Get-SecureInput -Prompt "    Establezca su contrasena maestra"
        if (-not $pass1) { Write-Host "    La contrasena no puede estar vacia." -ForegroundColor Red; continue }

        $pass2 = Get-SecureInput -Prompt "    Confirme su contrasena maestra"

        if ($pass1 -ne $pass2) {
            Write-Host "    Las contrasenas no coinciden." -ForegroundColor Red
            $pass1 = $null; $pass2 = $null
            continue
        }

        $securePass = ConvertTo-SecureString $pass1 -AsPlainText -Force
        [CryptoUtils.PasswordHasher]::Save($securePass, $hashFile)
        $pass1 = $null; $pass2 = $null
        [GC]::Collect()
        break
    } while ($true)

    Write-Host "`n    [OK] Configuracion completada." -ForegroundColor Green

    if ($Config.recovery -and $Config.recovery.enabled) {
        Write-Host "`n    Generando clave de recuperacion..." -ForegroundColor Yellow
        $result = New-RecoveryKey -OutputFile $recoveryFile
        if ($result.success) {
            Write-Host "    $($result.key)" -ForegroundColor Cyan
            Write-Host "`n    GUARDELA OFFLINE. No se mostrara nuevamente." -ForegroundColor Yellow
            Write-Host "    Presione Enter cuando la haya guardado." -ForegroundColor Yellow
            Read-Host | Out-Null
        }
    }

    Write-ActivityLog -Message "Primera configuracion completada - Contrasena maestra establecida" -LogFile $Config.paths.log_file
}

function Migrate-LegacyPassword {
    param(
        [string]$HashFile,
        [hashtable]$Config
    )

    Write-Host "    Ingrese su contrasena actual para migrar al nuevo formato: " -ForegroundColor Yellow
    $currentPass = Get-SecureInput -Prompt "    Contrasena actual"

    if (-not $currentPass) { return $false }

    $storedRaw = [System.IO.File]::ReadAllText($HashFile).Trim()
    if ($storedRaw -eq $currentPass) {
        $securePass = ConvertTo-SecureString $currentPass -AsPlainText -Force
        [CryptoUtils.PasswordHasher]::Save($securePass, $HashFile)
        $currentPass = $null
        [GC]::Collect()
        Write-ActivityLog -Message "Migracion de hash legacy completada" -LogFile $Config.paths.log_file
        return $true
    }

    $currentPass = $null
    [GC]::Collect()
    return $false
}

function Show-MainMenu {
    param([hashtable]$Config)

    do {
        Show-Header
        Write-Host @"

[?] Opciones disponibles:

    1.  Encriptar archivo (AES-256 + HMAC)
    2.  Desencriptar archivo
    3.  Bloquear carpeta
    4.  Desbloquear carpeta
    5.  Estado de carpeta
    6.  Cambiar contrasena
    7.  Ver logs de actividad
    8.  Estado del sistema
    9.  Mantenimiento de logs
    10. Exportar reporte de auditoria
    0.  Salir

"@ -ForegroundColor Cyan

        $option = Read-Host "    Elija una opcion (0-10)"
        Write-Host ""

        switch ($option) {
            '1' { Invoke-EncryptFile -Config $Config }
            '2' { Invoke-DecryptFile -Config $Config }
            '3' { Lock-ProtectedFolder -Config $Config }
            '4' { Unlock-ProtectedFolder -Config $Config }
            '5' { Show-FolderStatus -Config $Config }
            '6' { Set-NewPassword -Config $Config }
            '7' { Show-ActivityLogs -Config $Config }
            '8' { Show-SystemStatus -Config $Config }
            '9' { Invoke-LogMaintenance -Config $Config }
            '10' { Export-AuditReport -Config $Config }
            '0' {
                $global:zeus_running = $false
                Close-Zeus -Config $Config
                return
            }
            default {
                Write-Host "    Opcion no valida." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    } while ($global:zeus_running)
}

function Invoke-EncryptFile {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Encriptacion AES-256 + HMAC" -ForegroundColor Cyan
    Write-Host ""

    $inputFile = Read-Host "    Ruta del archivo a encriptar"
    $inputFile = $inputFile.Trim('"')
    if (-not (Test-Path $inputFile)) {
        Write-Host "    El archivo no existe." -ForegroundColor Red
        Pause; return
    }

    $fileInfo = Get-Item $inputFile
    $sizeMB = [Math]::Round($fileInfo.Length / 1MB, 1)
    Write-Host "    Archivo: $($fileInfo.Name) ($sizeMB MB)" -ForegroundColor Gray

    if ($fileInfo.Length -gt 104857600) {
        Write-Host "    [!] Archivo mayor a 100MB. Puede tomar varios minutos." -ForegroundColor Yellow
        $confirm = Read-Host "    Continuar? (s/N)"
        if ($confirm -ne 's') { return }
    }

    $password = Get-SecureString -Prompt "    Contrasena de encriptacion"
    if (-not $password) { Write-Host "    Contrasena vacia." -ForegroundColor Red; return }

    $outputFile = "$inputFile.aes"

    Write-Host "`n    Procesando..." -ForegroundColor Yellow
    try {
        $result = [CryptoUtils.FileEncryptor]::Encrypt($inputFile, $outputFile, $password)
        $password = $null
        [GC]::Collect()

        if ($result) {
            $encInfo = Get-Item $outputFile
            $encSize = [Math]::Round($encInfo.Length / 1KB, 1)
            Write-Host "    [OK] Archivo encriptado exitosamente." -ForegroundColor Green
            Write-Host "    Salida: $outputFile ($encSize KB)" -ForegroundColor Gray
            Write-ActivityLog -Message "Archivo encriptado: $($fileInfo.Name)" -LogFile $Config.paths.log_file

            $delOrig = Read-Host "`n    Eliminar archivo original de forma segura? (s/N)"
            if ($delOrig -eq 's') {
                [CryptoUtils.FileShredder]::Shred($inputFile)
                Write-Host "    [OK] Archivo original eliminado." -ForegroundColor Green
            }
        } else {
            Write-Host "    Error durante la encriptacion." -ForegroundColor Red
        }
    } catch {
        Write-Host "    Error: $_" -ForegroundColor Red
        $password = $null; [GC]::Collect()
    }

    Pause
}

function Invoke-DecryptFile {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Desencriptacion AES-256" -ForegroundColor Cyan
    Write-Host ""

    $inputFile = Read-Host "    Ruta del archivo a desencriptar"
    $inputFile = $inputFile.Trim('"')
    if (-not (Test-Path $inputFile)) {
        Write-Host "    El archivo no existe." -ForegroundColor Red
        Pause; return
    }

    $fileInfo = Get-Item $inputFile
    $sizeKB = [Math]::Round($fileInfo.Length / 1KB, 1)
    Write-Host "    Archivo: $($fileInfo.Name) ($sizeKB KB)" -ForegroundColor Gray

    if ($inputFile -match '\.aes$') {
        $outputFile = $inputFile -replace '\.aes$', ''
    } else {
        $outputFile = "$inputFile.decrypted"
    }

    if ($fileInfo.Length -lt 86) {
        Write-Host "    Archivo demasiado pequeno para ser formato ZEUS5 valido." -ForegroundColor Red
        Pause; return
    }

    $magicBytes = [System.IO.File]::ReadAllBytes($inputFile)[0..5]
    $magicStr = [System.Text.Encoding]::ASCII.GetString($magicBytes)
    if ($magicStr -ne "ZEUS5") {
        Write-Host "    Formato de archivo invalido. No es un archivo ZEUS5." -ForegroundColor Red
        Pause; return
    }

    $password = Get-SecureString -Prompt "    Contrasena de desencriptacion"
    if (-not $password) { Write-Host "    Contrasena vacia." -ForegroundColor Red; return }

    Write-Host "`n    Verificando integridad..." -ForegroundColor Yellow
    try {
        $result = [CryptoUtils.FileDecryptor]::Decrypt($inputFile, $outputFile, $password)
        $password = $null
        [GC]::Collect()

        if ($result) {
            $outInfo = Get-Item $outputFile
            $outSize = [Math]::Round($outInfo.Length / 1KB, 1)
            Write-Host "    [OK] Archivo desencriptado exitosamente." -ForegroundColor Green
            Write-Host "    Salida: $outputFile ($outSize KB)" -ForegroundColor Gray
            Write-ActivityLog -Message "Archivo desencriptado: $($fileInfo.Name)" -LogFile $Config.paths.log_file

            $delEnc = Read-Host "`n    Eliminar archivo encriptado? (s/N)"
            if ($delEnc -eq 's') {
                [CryptoUtils.FileShredder]::Shred($inputFile)
                Write-Host "    [OK] Archivo encriptado eliminado." -ForegroundColor Green
            }
        } else {
            Write-Host "    Error durante la desencriptacion." -ForegroundColor Red
        }
    } catch {
        Write-Host "    Error: $_" -ForegroundColor Red
        $password = $null; [GC]::Collect()
    }

    Pause
}

function Lock-ProtectedFolder {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Bloquear Carpeta" -ForegroundColor Cyan
    Write-Host ""

    $folderName = $Config.folder.name
    $folderTag = $Config.folder.tag
    $folderPath = Resolve-PathVariables "%APPDATA%\$folderName"

    if (-not (Test-Path $folderPath)) {
        Write-Host "    Creando carpeta $folderPath..." -ForegroundColor Yellow
        New-Item -ItemType Directory -Path $folderPath -Force | Out-Null
    }

    $aclBackup = "$env:TEMP\folder_perms.acl"

    Write-Host "    Protegiendo carpeta: $folderPath" -ForegroundColor Gray

    $attribOk = $false
    try {
        & attrib +h +s +r $folderPath 2>$null
        $attribOk = $LASTEXITCODE -eq 0
    } catch {}

    if (-not $attribOk) {
        try {
            $item = Get-Item $folderPath -Force
            $item.Attributes = 'Hidden, System, ReadOnly'
            $attribOk = $true
        } catch {}
    }

    $currentUser = whoami 2>$null
    if (-not $currentUser) { $currentUser = $env:USERNAME }

    $icaclsOk = $true
    try {
        if (-not (Test-Path $aclBackup)) {
            & icacls $folderPath /save $aclBackup 2>$null
        }
        & icacls $folderPath /deny "Users:(RX)" 2>$null
        & icacls $folderPath /deny "${currentUser}:(RX)" 2>$null
        & icacls $folderPath /grant "Administrators:(F)" 2>$null
    } catch { $icaclsOk = $false }

    Write-Host "`n    [OK] Carpeta bloqueada." -ForegroundColor Green
    if ($attribOk) { Write-Host "    Atributos: Oculto, Sistema, Solo lectura" -ForegroundColor Gray }
    if ($icaclsOk) { Write-Host "    Permisos: Acceso restringido" -ForegroundColor Gray }
    if (Test-Path $aclBackup) { Write-Host "    Respaldo: Permisos guardados" -ForegroundColor Gray }

    Write-ActivityLog -Message "Carpeta bloqueada: $folderTag" -LogFile $Config.paths.log_file

    Pause
}

function Unlock-ProtectedFolder {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Desbloquear Carpeta" -ForegroundColor Cyan
    Write-Host ""

    $folderName = $Config.folder.name
    $folderPath = Resolve-PathVariables "%APPDATA%\$folderName"

    if (-not (Test-Path $folderPath)) {
        Write-Host "    La carpeta no existe." -ForegroundColor Red
        Pause; return
    }

    $password = Get-SecureString -Prompt "    Contrasena para desbloquear"
    if (-not $password) { return }

    $valid = Test-LoginAttempt -Password $password -HashFile $Config.paths.hash_file
    $password = $null; [GC]::Collect()

    if (-not $valid) {
        Write-Host "    Contrasena incorrecta." -ForegroundColor Red
        Write-ActivityLog -Message "Intento fallido de desbloqueo de carpeta" -LogFile $Config.paths.log_file
        Pause; return
    }

    Write-Host "`n    Desbloqueando..." -ForegroundColor Yellow

    $aclBackup = "$env:TEMP\folder_perms.acl"
    $currentUser = whoami 2>$null
    if (-not $currentUser) { $currentUser = $env:USERNAME }

    try {
        if (Test-Path $aclBackup) {
            & icacls $folderPath /restore $aclBackup 2>$null
            Remove-Item $aclBackup -Force -ErrorAction SilentlyContinue
        } else {
            & icacls $folderPath /remove:d "Users" 2>$null
            & icacls $folderPath /remove:d $currentUser 2>$null
            & icacls $folderPath /grant "${currentUser}:(F)" 2>$null
            & icacls $folderPath /grant "Users:(M)" 2>$null
        }

        & attrib -h -s -r $folderPath 2>$null
        if ($LASTEXITCODE -ne 0) {
            $item = Get-Item $folderPath -Force
            $item.Attributes = 'Normal'
        }
    } catch {
        Write-Host "    Error al desbloquear: $_" -ForegroundColor Red
        Pause; return
    }

    Write-Host "    [OK] Carpeta desbloqueada." -ForegroundColor Green
    Write-ActivityLog -Message "Carpeta desbloqueada: $folderName" -LogFile $Config.paths.log_file

    Pause
}

function Show-FolderStatus {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Estado de Carpeta Protegida" -ForegroundColor Cyan
    Write-Host ""

    $folderName = $Config.folder.name
    $folderPath = Resolve-PathVariables "%APPDATA%\$folderName"

    if (-not (Test-Path $folderPath)) {
        Write-Host "    La carpeta no existe." -ForegroundColor Yellow
        Pause; return
    }

    $item = Get-Item $folderPath -Force
    Write-Host "    Carpeta: $folderPath" -ForegroundColor Gray

    $attribStr = ($item.Attributes).ToString()
    Write-Host "    Atributos: $attribStr" -ForegroundColor Gray

    try {
        $permInfo = & icacls $folderPath 2>$null | Where-Object { $_ -notmatch 'Successfully' }
        Write-Host "`n    Permisos:" -ForegroundColor White
        foreach ($line in $permInfo) { Write-Host "    $line" -ForegroundColor Gray }
    } catch {
        Write-Host "    Permisos: No se pudieron leer" -ForegroundColor Yellow
    }

    $aclBackup = "$env:TEMP\folder_perms.acl"
    if (Test-Path $aclBackup) {
        Write-Host "`n    Respaldo de permisos: Existe" -ForegroundColor Green
    } else {
        Write-Host "`n    Respaldo de permisos: No existe" -ForegroundColor Yellow
    }

    Pause
}

function Set-NewPassword {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Cambiar Contrasena" -ForegroundColor Cyan
    Write-Host ""

    $current = Get-SecureString -Prompt "    Contrasena actual"
    if (-not $current) { return }

    $valid = Test-LoginAttempt -Password $current -HashFile $Config.paths.hash_file
    if (-not $valid) {
        Write-Host "    Contrasena actual incorrecta." -ForegroundColor Red
        Write-ActivityLog -Message "Intento fallido de cambio de contrasena" -LogFile $Config.paths.log_file
        $current = $null; [GC]::Collect(); Pause; return
    }
    $current = $null; [GC]::Collect()

    $new1 = Get-SecureInput -Prompt "    Nueva contrasena"
    if (-not $new1) { Write-Host "    Contrasena vacia." -ForegroundColor Red; return }

    $new2 = Get-SecureInput -Prompt "    Confirmar nueva contrasena"
    if ($new1 -ne $new2) {
        Write-Host "    Las contrasenas no coinciden." -ForegroundColor Red
        $new1 = $null; $new2 = $null; [GC]::Collect(); Pause; return
    }

    $secureNew = ConvertTo-SecureString $new1 -AsPlainText -Force
    [CryptoUtils.PasswordHasher]::Save($secureNew, $Config.paths.hash_file)
    $new1 = $null; $new2 = $null; [GC]::Collect()

    Write-Host "`n    [OK] Contrasena cambiada." -ForegroundColor Green
    Write-ActivityLog -Message "Contrasena cambiada exitosamente" -LogFile $Config.paths.log_file

    if ($Config.recovery -and $Config.recovery.enabled) {
        Write-Host "`n    Generando nueva clave de recuperacion..." -ForegroundColor Yellow
        $result = New-RecoveryKey -OutputFile $Config.paths.recovery_key_file
        if ($result.success) {
            Write-Host "    $($result.key)" -ForegroundColor Cyan
            Write-Host "    Guardela offline. No se mostrara nuevamente." -ForegroundColor Yellow
            Read-Host "`n    Presione Enter cuando la haya guardado" | Out-Null
        }
    }

    Pause
}

function Show-ActivityLogs {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Registro de Actividad" -ForegroundColor Cyan
    Write-Host ""

    $logFile = $Config.paths.log_file
    if (-not (Test-Path $logFile)) {
        Write-Host "    No hay registros disponibles." -ForegroundColor Yellow
        Pause; return
    }

    $entries = Get-Content $logFile
    $total = $entries.Count
    $lastN = [Math]::Min(20, $total)
    $entries | Select-Object -Last $lastN | ForEach-Object { Write-Host "    $_" }

    Write-Host ""
    Write-Host "    Total de entradas: $total" -ForegroundColor Gray

    Pause
}

function Show-SystemStatus {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Estado del Sistema" -ForegroundColor Cyan
    Write-Host ""

    $hashFile = $Config.paths.hash_file
    $logFile = $Config.paths.log_file
    $folderName = $Config.folder.name
    $folderPath = Resolve-PathVariables "%APPDATA%\$folderName"

    Write-Host "    Informacion del sistema:" -ForegroundColor White
    Write-Host "    Computadora: $env:COMPUTERNAME" -ForegroundColor Gray
    Write-Host "    Usuario: $env:USERNAME" -ForegroundColor Gray
    Write-Host "    Fecha: $(Get-Date)" -ForegroundColor Gray
    Write-Host "    Sesion: $SESSION_ID" -ForegroundColor Gray

    $psVer = $PSVersionTable.PSVersion
    Write-Host "    PowerShell: $psVer" -ForegroundColor Gray

    try {
        net session 2>$null | Out-Null
        Write-Host "    Administrador: OK" -ForegroundColor Green
    } catch {
        Write-Host "    Administrador: No (funciones limitadas)" -ForegroundColor Yellow
    }

    Write-Host "`n    Estado de archivos:" -ForegroundColor White
    if (Test-Path $hashFile) {
        $hashBytes = (Get-Item $hashFile).Length
        Write-Host "    Autenticacion: Configurada ($hashBytes bytes)" -ForegroundColor Green
    } else {
        Write-Host "    Autenticacion: No configurada" -ForegroundColor Yellow
    }

    if (Test-Path $logFile) {
        $logEntries = (Get-Content $logFile).Count
        $logBytes = (Get-Item $logFile).Length
        Write-Host "    Logs: Activos ($logEntries entradas, $logBytes bytes)" -ForegroundColor Green
    } else {
        Write-Host "    Logs: Sin registros" -ForegroundColor Yellow
    }

    if (Test-Path $folderPath) {
        $folderItems = (Get-ChildItem $folderPath -Force -ErrorAction SilentlyContinue).Count
        Write-Host "`n    Carpeta protegida: $folderName" -ForegroundColor White
        Write-Host "    Archivos en carpeta: $folderItems" -ForegroundColor Gray
    }

    Pause
}

function Invoke-LogMaintenance {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Mantenimiento de Logs" -ForegroundColor Cyan
    Write-Host ""

    $logFile = $Config.paths.log_file
    if (-not (Test-Path $logFile)) {
        Write-Host "    No hay logs para mantener." -ForegroundColor Yellow
        Pause; return
    }

    $entries = Get-Content $logFile
    $totalLines = $entries.Count
    $maxSize = $Config.security.log_max_size_bytes
    $logBytes = (Get-Item $logFile).Length

    Write-Host "    Lineas actuales: $totalLines" -ForegroundColor Gray
    Write-Host "    Tamano actual: $logBytes bytes" -ForegroundColor Gray
    Write-Host "    Limite configurado: $maxSize bytes" -ForegroundColor Gray

    if ($logBytes -gt $maxSize) {
        Write-Host "`n    Log excede el limite." -ForegroundColor Yellow
        $trim = Read-Host "    Mantener solo ultimas 50 entradas? (s/N)"
        if ($trim -eq 's') {
            $backupFile = "$logFile.backup.$SESSION_ID"
            Copy-Item $logFile $backupFile -Force
            $entries | Select-Object -Last 50 | Set-Content $logFile
            Write-Host "    [OK] Log recortado. Backup: $backupFile" -ForegroundColor Green
            Write-ActivityLog -Message "Mantenimiento de logs realizado" -LogFile $logFile
        }
    } else {
        Write-Host "    Log dentro del limite." -ForegroundColor Green
    }

    Write-Host ""
    $clearAll = Read-Host "    Limpiar completamente el log? (s/N)"
    if ($clearAll -eq 's') {
        $backupFile = "$logFile.backup.$SESSION_ID"
        Copy-Item $logFile $backupFile -Force
        Clear-Content $logFile
        Write-Host "    [OK] Log limpiado. Backup: $backupFile" -ForegroundColor Green
        Write-ActivityLog -Message "Log completamente limpiado" -LogFile $logFile
    }

    Pause
}

function Clear-TempFiles {
    param([string]$SessionId)

    Clear-Host
    Write-Host "[!] Limpieza de Archivos Temporales" -ForegroundColor Cyan
    Write-Host ""

    $patterns = @(
        "$env:TEMP\temp_*.tmp",
        "$env:TEMP\*_$SessionId_*.tmp",
        "$env:TEMP\encrypt_result_*.tmp",
        "$env:TEMP\decrypt_result_*.tmp",
        "$env:TEMP\temp_secure_hash_*.txt",
        "$env:TEMP\temp_count_*.tmp",
        "$env:TEMP\temp_logs_*.tmp",
        "$env:TEMP\temp_trimmed_*.tmp",
        "$env:TEMP\folder_perms.acl"
    )

    $cleaned = 0
    $totalSize = 0

    foreach ($pattern in $patterns) {
        Get-ChildItem -Path $pattern -ErrorAction SilentlyContinue | ForEach-Object {
            Write-Host "    $($_.Name) ($($_.Length) bytes)" -ForegroundColor Gray
            $totalSize += $_.Length
            Remove-Item $_.FullName -Force -ErrorAction SilentlyContinue
            $cleaned++
        }
    }

    Write-Host "`n    [OK] Archivos eliminados: $cleaned ($totalSize bytes)" -ForegroundColor Green
    Write-ActivityLog -Message "Limpieza de temporales: $cleaned archivos ($totalSize bytes)" -LogFile $config.paths.log_file

    Pause
}

function New-LegacyRecoveryKey {
    param([string]$OutputFile)

    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $entropy = New-Object byte[] 16
    $rng.GetBytes($entropy)

    $wordCount = 24
    $words = @()
    for ($i = 0; $i -lt $wordCount; $i++) {
        $idx = [BitConverter]::ToUInt16($entropy, ($i * 2) % 14) % 2048
        $words += "word-$idx"
    }

    $phrase = $words -join ' '

    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    $phraseBytes = [System.Text.Encoding]::UTF8.GetBytes($phrase)
    $phraseHash = [Convert]::ToHexString($sha256.ComputeHash($phraseBytes)).ToLowerInvariant()

    $dir = Split-Path $OutputFile -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

    $entry = @{
        timestamp = (Get-Date -Format "yyyy-MM-ddTHH:mm:ss")
        hash = $phraseHash
        word_count = $wordCount
    } | ConvertTo-Json -Compress

    Set-Content -Path $OutputFile -Value $entry

    return @{
        success = $true
        key = $phrase
        hash = $phraseHash
    }
}

function New-RecoveryKey {
    param(
        [string]$OutputFile
    )

    $wordListPath = "$SCRIPT_DIR\bip39_wordlist.txt"
    if (-not (Test-Path $wordListPath)) {
        Write-Warning "BIP-39 wordlist not found. Falling back to legacy recovery key."
        return New-LegacyRecoveryKey -OutputFile $OutputFile
    }

    $wordList = Get-Content $wordListPath
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $entropy = New-Object byte[] 16
    $rng.GetBytes($entropy)

    $wordCount = 24
    $words = @()
    for ($i = 0; $i -lt $wordCount; $i++) {
        $idx = [BitConverter]::ToUInt16($entropy, ($i * 2) % 14) % $wordList.Count
        $words += $wordList[$idx]
    }

    $phrase = $words -join ' '

    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    $phraseBytes = [System.Text.Encoding]::UTF8.GetBytes($phrase)
    $phraseHash = [Convert]::ToHexString($sha256.ComputeHash($phraseBytes)).ToLowerInvariant()

    $dir = Split-Path $OutputFile -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }

    $entry = @{
        timestamp = (Get-Date -Format "yyyy-MM-ddTHH:mm:ss")
        hash = $phraseHash
        word_count = $wordCount
    } | ConvertTo-Json -Compress

    Set-Content -Path $OutputFile -Value $entry

    return @{
        success = $true
        key = $phrase
        hash = $phraseHash
    }
}

function Test-RecoveryKey {
    param(
        [string]$RecoveryFile,
        [string]$Phrase
    )

    if (-not (Test-Path $RecoveryFile)) {
        return $false
    }

    $entry = Get-Content $RecoveryFile -Raw | ConvertFrom-Json
    $sha256 = [System.Security.Cryptography.SHA256]::Create()
    $phraseBytes = [System.Text.Encoding]::UTF8.GetBytes($Phrase.Trim())
    $phraseHash = [Convert]::ToHexString($sha256.ComputeHash($phraseBytes)).ToLowerInvariant()

    return $entry.hash -eq $phraseHash
}

function Export-AuditReport {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Exportar Reporte de Auditoria" -ForegroundColor Cyan
    Write-Host ""

    $logFile = $Config.paths.log_file
    if (-not (Test-Path $logFile)) {
        Write-Host "    No hay datos para exportar." -ForegroundColor Yellow
        Pause; return
    }

    $entries = Get-Content $logFile
    $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $csvFile = "$PSScriptRoot\audit_$timestamp.csv"
    $htmlFile = "$PSScriptRoot\audit_$timestamp.html"

    $csvLines = @("Timestamp,User,Action,Details")
    $htmlRows = @()
    $allText = ""

    $prevHash = "GENESIS"
    foreach ($entry in $entries) {
        $allText += "$prevHash|$entry`n"
        $sha256 = [System.Security.Cryptography.SHA256]::Create()
        $combinedBytes = [System.Text.Encoding]::UTF8.GetBytes("$prevHash|$entry")
        $chainHash = [Convert]::ToHexString($sha256.ComputeHash($combinedBytes)).ToLowerInvariant()

        $escaped = $entry -replace '"', '""'
        $csvLines += '"' + $escaped + '","' + $chainHash + '"'

        $cleanEntry = $entry -replace '<', '&lt;' -replace '>', '&gt;'
        $htmlRows += @"
        <tr>
            <td>$cleanEntry</td>
            <td><code>$chainHash</code></td>
        </tr>
"@
        $prevHash = $chainHash
    }

    $finalHash = $prevHash

    Set-Content -Path $csvFile -Value ($csvLines -join "`r`n")
    Write-Host "    [OK] CSV exportado: $csvFile" -ForegroundColor Green

    $htmlTemplate = @"
<!DOCTYPE html>
<html lang="es">
<head>
    <meta charset="UTF-8">
    <title>Reporte de Auditoria - Zeus Security</title>
    <style>
        body { font-family: 'Consolas', monospace; background: #0a0a0a; color: #d4d4d4; margin: 40px; }
        h1 { color: #00ff41; border-bottom: 1px solid #333; padding-bottom: 10px; }
        table { width: 100%; border-collapse: collapse; margin-top: 20px; font-size: 12px; }
        th { background: #1a1a1a; color: #00ff41; text-align: left; padding: 8px; border: 1px solid #333; }
        td { padding: 6px 8px; border: 1px solid #222; }
        tr:nth-child(even) { background: #111; }
        tr:hover { background: #1a1a1a; }
        .hash { color: #888; font-size: 10px; }
        .footer { margin-top: 30px; padding: 15px; background: #111; border: 1px solid #333; }
        .footer h3 { color: #00ff41; margin: 0 0 10px 0; }
        .footer p { margin: 4px 0; color: #888; }
    </style>
</head>
<body>
    <h1>Zeus Security - Reporte de Auditoria</h1>
    <p>Generado: $timestamp | Sesion: $SESSION_ID | Equipo: $env:COMPUTERNAME</p>
    <p>Total de entradas: $($entries.Count)</p>

    <table>
        <thead>
            <tr>
                <th>Entrada</th>
                <th>Hash de Verificacion</th>
            </tr>
        </thead>
        <tbody>
$($htmlRows -join "`n")
        </tbody>
    </table>

    <div class="footer">
        <h3>Verificacion de Integridad</h3>
        <p>Hash final de la cadena: <code>$finalHash</code></p>
        <p>Para verificar la autenticidad, compare este hash con el ultimo valor CHAIN del archivo de log.</p>
        <p>Si coincide, el reporte no ha sido alterado desde su generacion.</p>
    </div>
</body>
</html>
"@

    Set-Content -Path $htmlFile -Value $htmlTemplate
    Write-Host "    [OK] HTML exportado: $htmlFile" -ForegroundColor Green

    Write-ActivityLog -Message "Reporte de auditoria exportado" -LogFile $config.paths.log_file

    Pause
}

function Close-Zeus {
    param([hashtable]$Config)

    $logFile = $Config.paths.log_file
    Write-ActivityLog -Message "=== Cerrando Zeus Security v5.0 [$SESSION_ID] desde $env:COMPUTERNAME ===" -LogFile $logFile

    Clear-TempFiles -SessionId $SESSION_ID

    Write-Host "`n    [!] Sesion cerrada de forma segura." -ForegroundColor Green
    Start-Sleep -Seconds 1
}

$config = Load-Config -Path $ConfigFile

Test-HostileEnvironment

Initialize-Zeus -Config $config

Test-AuthorizedUser -AuthorizedUser $config.security.authorized_user -LogFile $config.paths.log_file

if (Show-LoginScreen -MaxAttempts $config.security.max_login_attempts -LockoutSeconds $config.security.lockout_duration_seconds -HashFile $config.paths.hash_file -RecoveryFile $config.paths.recovery_key_file) {
    Show-MainMenu -Config $config
}
