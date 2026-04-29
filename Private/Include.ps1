# Zeus v5.0 — Private/Include.ps1
# All core functions (dot-sourced by module and standalone script)

$SCRIPT_DIR = $PSScriptRoot
if (-not $SCRIPT_DIR) { $SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Path }

$INTEGRITY_SCRIPT = "$SCRIPT_DIR\verify_integrity.ps1"

$SESSION_ID = [System.IO.Path]::GetRandomFileName()
$loginAttempts = 0
$global:zeus_running = $true
$global:zeus_eventLogAvailable = $false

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

    $obj = Get-Content $Path -Raw | ConvertFrom-Json

    $obj.paths.hash_file = Resolve-PathVariables $obj.paths.hash_file
    $obj.paths.log_file = Resolve-PathVariables $obj.paths.log_file
    $obj.paths.integrity_file = Resolve-PathVariables $obj.paths.integrity_file
    if ($obj.paths.recovery_key_file) {
        $obj.paths.recovery_key_file = Resolve-PathVariables $obj.paths.recovery_key_file
    }

    $logDir = Split-Path $obj.paths.log_file -Parent
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

    $config = @{
        version   = $obj.version
        security  = $obj.security
        paths     = $obj.paths
        folder    = $obj.folder
        recovery  = $obj.recovery
        session_id = $SESSION_ID
    }
    return $config
}

$FOLDER_REGISTRY_PATH = "$SCRIPT_DIR\folders_registry.json"

function Get-FolderRegistryPath {
    return $FOLDER_REGISTRY_PATH
}

function Load-FolderRegistry {
    $path = Get-FolderRegistryPath
    if (-not (Test-Path $path)) {
        return @{ version = 1; folders = @() }
    }
    return Get-Content $path -Raw | ConvertFrom-Json
}

function Save-FolderRegistry {
    param($Registry)
    $path = Get-FolderRegistryPath
    $Registry | ConvertTo-Json -Depth 5 | Set-Content $path
}

function Select-FolderFromRegistry {
    param([string]$Action)

    $registry = Load-FolderRegistry
    if ($registry.folders.Count -eq 0) {
        Write-Host "    No hay carpetas registradas. Use 'Administrar carpetas' para agregar una." -ForegroundColor Yellow
        return $null
    }

    Write-Host "`n    Carpetas registradas:" -ForegroundColor White
    for ($i = 0; $i -lt $registry.folders.Count; $i++) {
        $f = $registry.folders[$i]
        $stateSymbol = if ($f.state -eq 'locked') { '[L]' } else { '[U]' }
        Write-Host "    $($i+1). $stateSymbol $($f.name) [$($f.tag)]" -ForegroundColor Gray
    }
    Write-Host ""

    do {
        $sel = Read-Host "    Seleccione carpeta para $Action (1-$($registry.folders.Count))"
        $parsed = [int]::TryParse($sel, [ref]$null)
        if ($parsed) { $idx = [int]$sel - 1 } else { $idx = -1 }
    } while ($idx -lt 0 -or $idx -ge $registry.folders.Count)

    return $registry.folders[$idx]
}

function Initialize-EventLog {
    try {
        $source = "Zeus Security"
        if (-not [System.Diagnostics.EventLog]::SourceExists($source)) {
            [System.Diagnostics.EventLog]::CreateEventSource($source, 'Application')
        }
        $global:zeus_eventLogAvailable = $true
    } catch {
        $global:zeus_eventLogAvailable = $false
    }
}

function Write-EventLogEntry {
    param(
        [string]$Message,
        [string]$EntryType = 'Information'
    )

    if (-not $global:zeus_eventLogAvailable) { return }

    try {
        $type = [System.Diagnostics.EventLogEntryType]::$EntryType
        Write-EventLog -LogName 'Application' -Source 'Zeus Security' -EntryType $type -EventId 1000 -Message $Message -ErrorAction SilentlyContinue
    } catch {}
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
    Write-EventLogEntry -Message "ACCESO DENEGADO: Usuario no autorizado $env:USERNAME@$env:COMPUTERNAME" -EntryType 'Error'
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
    $chainHash = [System.BitConverter]::ToString($sha256.ComputeHash($combinedBytes)).Replace('-', '').ToLowerInvariant()

    Add-Content -Path $LogFile -Value "$entry | CHAIN:$chainHash"
}

function Show-ProgressBar {
    param(
        [int]$Current,
        [int]$Total,
        [string]$Message = "",
        [int]$BarSize = 30
    )

    if ($Total -le 0) { return }

    $percent = [math]::Min(100, [math]::Max(0, ($Current / $Total) * 100))
    $filled = [math]::Floor(($Current / $Total) * $BarSize)
    $empty = $BarSize - $filled

    $bar = "█" * $filled + "░" * $empty
    $msg = if ($Message) { " $Message" } else { "" }

    Write-Host "`r    [$bar] $($percent.ToString('0'))%$msg" -NoNewline

    if ($Current -ge $Total) { Write-Host "" }
}

function Show-Header {
    Clear-Host
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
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

function Invoke-RecoveryFlow {
    param(
        [string]$RecoveryFile,
        [string]$HashFile,
        [string]$LogFile
    )

    $phrase = Read-Host "`n    Ingrese su frase de recuperacion BIP-39"
    $valid = Test-RecoveryKey -RecoveryFile $RecoveryFile -Phrase $phrase
    if (-not $valid) {
        Write-Host "    Frase de recuperacion incorrecta." -ForegroundColor Red
        Write-ActivityLog -Message "Intento fallido de recuperacion de acceso" -LogFile $LogFile
        return $false
    }

    Write-Host "`n    Frase valida. Establezca una nueva contrasena maestra." -ForegroundColor Green

    do {
        $new1 = Get-SecureInput -Prompt "    Nueva contrasena maestra"
        if (-not $new1) { Write-Host "    La contrasena no puede estar vacia." -ForegroundColor Red; continue }

        $new2 = Get-SecureInput -Prompt "    Confirme la nueva contrasena"
        if ($new1 -ne $new2) {
            Write-Host "    Las contrasenas no coinciden." -ForegroundColor Red
            $new1 = $null; $new2 = $null
            continue
        }

        $secureNew = ConvertTo-SecureStringFromPlain $new1
        Save-PasswordHash -Password $secureNew -HashFile $HashFile
        $new1 = $null; $new2 = $null
        [GC]::Collect()
        break
    } while ($true)

    Write-Host "`n    [OK] Contrasena restablecida." -ForegroundColor Green
    Write-ActivityLog -Message "Acceso recuperado via frase BIP-39" -LogFile $LogFile

    Write-Host "`n    Generando nueva clave de recuperacion..." -ForegroundColor Yellow
    $result = New-RecoveryKey -OutputFile $RecoveryFile
    if ($result.success) {
        Write-Host "    $($result.key)" -ForegroundColor Cyan
        Write-Host "    Guardela offline. No se mostrara nuevamente." -ForegroundColor Yellow
        Read-Host "`n    Presione Enter cuando la haya guardado" | Out-Null
    }

    return $true
}

function Show-LoginScreen {
    param(
        [int]$MaxAttempts,
        [int]$LockoutSeconds,
        [string]$HashFile,
        [string]$RecoveryFile,
        [hashtable]$Config
    )

    $recoveryAvailable = $Config.recovery.enabled -and (Test-Path $RecoveryFile)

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
        Write-Host "    [I]ngresar contrasena" -ForegroundColor Cyan
        if ($recoveryAvailable) {
            Write-Host "    [R]ecuperar acceso con frase BIP-39" -ForegroundColor Cyan
        }
        Write-Host "    [S]alir" -ForegroundColor Cyan
        Write-Host ""
        $choice = Read-Host "    Elija una opcion"

        switch ($choice.ToUpper()) {
            'I' {
                $password = Get-SecureString -Prompt "    Ingrese su contrasena"
                if (-not $password) { continue }

                $valid = Test-LoginAttempt -Password $password -HashFile $HashFile
                $password = $null
                [GC]::Collect()

                if ($valid) {
                    $loginAttempts = 0
                    Write-ActivityLog -Message "Acceso autorizado desde $env:COMPUTERNAME" -LogFile $config.paths.log_file
                    Write-EventLogEntry -Message "Acceso autorizado: $env:USERNAME@$env:COMPUTERNAME"
                    return $true
                } else {
                    $loginAttempts++
                    Write-Host "`n    [!] Contrasena incorrecta." -ForegroundColor Red
                    Write-ActivityLog -Message "Intento de acceso fallido desde $env:COMPUTERNAME - Usuario: $env:USERNAME" -LogFile $config.paths.log_file
                    Write-EventLogEntry -Message "Intento de acceso fallido: $env:USERNAME@$env:COMPUTERNAME" -EntryType 'Warning'
                    Start-Sleep -Seconds 1
                }
            }
            'R' {
                if (-not $recoveryAvailable) { continue }
                $recovered = Invoke-RecoveryFlow -RecoveryFile $RecoveryFile -HashFile $HashFile -LogFile $config.paths.log_file
                if ($recovered) {
                    Write-Host "`n    Ahora puede iniciar sesion con su nueva contrasena." -ForegroundColor Green
                } else {
                    $loginAttempts++
                }
                Start-Sleep -Seconds 2
            }
            'S' {
                $global:zeus_running = $false
                return $false
            }
            default {
                Write-Host "    Opcion no valida." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    } while ($global:zeus_running)

    return $false
}

function Test-LoginAttempt {
    param(
        [System.Security.SecureString]$Password,
        [string]$HashFile
    )

    return Test-PasswordHash -Password $Password -HashFile $HashFile
}

function Initialize-Zeus {
    param(
        [hashtable]$Config,
        [string]$ConfigFile
    )

    $hashFile = $Config.paths.hash_file
    $integrityFile = $Config.paths.integrity_file
    $logFile = $Config.paths.log_file
    $recoveryFile = $Config.paths.recovery_key_file

    $logDir = Split-Path $logFile -Parent
    if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

    $hashDir = Split-Path $hashFile -Parent
    if (-not (Test-Path $hashDir)) { New-Item -ItemType Directory -Path $hashDir -Force | Out-Null }

    Initialize-EventLog
    if ($global:zeus_eventLogAvailable) {
        Write-EventLogEntry -Message "Zeus Security v5.0 initialized [Session: $SESSION_ID]"
    }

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

    $registry = Load-FolderRegistry
    if ($registry.folders.Count -eq 0) {
        $defaultId = [System.IO.Path]::GetRandomFileName().Replace('.', '')
        $defaultFolder = @{
            id = $defaultId
            name = $Config.folder.name
            tag = $Config.folder.tag
            path = "%APPDATA%\\$($Config.folder.name)"
            state = 'unlocked'
            created_at = (Get-Date -Format "yyyy-MM-ddTHH:mm:ss")
            locked_at = $null
            permissions_backup = $null
        }
        $registry.folders += $defaultFolder
        Save-FolderRegistry -Registry $registry
        Write-Host "    [OK] Registro de carpetas inicializado con carpeta por defecto." -ForegroundColor Green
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

        $securePass = ConvertTo-SecureStringFromPlain $pass1
        Save-PasswordHash -Password $securePass -HashFile $hashFile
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
        $securePass = ConvertTo-SecureStringFromPlain $currentPass
        Save-PasswordHash -Password $securePass -HashFile $HashFile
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
    6.  Administrar carpetas
    7.  Cambiar contrasena
    8.  Ver logs de actividad
    9.  Estado del sistema
    10. Mantenimiento de logs
    11. Exportar reporte de auditoria
    12.  Ver manual de usuario
    0.  Salir

"@ -ForegroundColor Cyan

        $option = Read-Host "    Elija una opcion (0-12)"
        Write-Host ""

        switch ($option) {
            '1' { Invoke-EncryptFile -Config $Config }
            '2' { Invoke-DecryptFile -Config $Config }
            '3' { Lock-ProtectedFolder -Config $Config }
            '4' { Unlock-ProtectedFolder -Config $Config }
            '5' { Show-FolderStatus -Config $Config }
            '6' { Show-FolderManagement -Config $Config }
            '7' { Set-NewPassword -Config $Config }
            '8' { Show-ActivityLogs -Config $Config }
            '9' { Show-SystemStatus -Config $Config }
            '10' { Invoke-LogMaintenance -Config $Config }
            '11' { Export-AuditReport -Config $Config }
            '12' { Show-Manual -Config $Config }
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
        $result = Encrypt-FileAuth -InputFile $inputFile -OutputFile $outputFile -Password $password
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
                Remove-SecureFile -FilePath $inputFile -Passes 3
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
        $result = Decrypt-FileAuth -InputFile $inputFile -OutputFile $outputFile -Password $password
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
                Remove-SecureFile -FilePath $inputFile -Passes 3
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

function Test-EFSCapability {
    param([string]$FolderPath)
    try {
        $drive = (Get-Item $FolderPath -Force).PSDrive
        $driveInfo = Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='${drive}:'" -ErrorAction Stop
        if ($driveInfo.FileSystem -ne 'NTFS') { return $false }
        $efsCerts = Get-ChildItem Cert:\CurrentUser\My |
            Where-Object { $_.EnhancedKeyUsageList -match 'Encrypting File System' }
        return ($efsCerts.Count -gt 0)
    } catch { return $false }
}

function Get-EFSCertInfo {
    $cert = Get-ChildItem Cert:\CurrentUser\My |
        Where-Object { $_.EnhancedKeyUsageList -match 'Encrypting File System' } |
        Select-Object -First 1
    if ($cert) {
        return @{ Thumbprint = $cert.Thumbprint; Subject = $cert.Subject; NotAfter = $cert.NotAfter }
    }
    return $null
}

function Invoke-ApplyFolderProtection {
    param([string]$FolderPath, [string]$FolderTag, [string]$FolderId, [string]$LogFile, [hashtable]$Config = $null)

    $aclBackup = "$env:TEMP\folder_perms_${FolderId}.acl"

    Write-Host "    Protegiendo carpeta: $FolderPath" -ForegroundColor Gray

    $attribOk = $false
    try {
        & attrib +h +s +r $FolderPath 2>$null
        $attribOk = $LASTEXITCODE -eq 0
    } catch {}

    if (-not $attribOk) {
        try {
            $item = Get-Item $FolderPath -Force
            $item.Attributes = 'Hidden, System, ReadOnly'
            $attribOk = $true
        } catch {}
    }

    $currentUser = whoami 2>$null
    if (-not $currentUser) { $currentUser = $env:USERNAME }

    $icaclsOk = $true
    try {
        if (-not (Test-Path $aclBackup)) {
            & icacls $FolderPath /save $aclBackup 2>$null
            if ($LASTEXITCODE -ne 0) { $icaclsOk = $false }
        }
        if ($icaclsOk) {
            & icacls $FolderPath /deny "Users:(RX)" 2>$null
            if ($LASTEXITCODE -ne 0) { $icaclsOk = $false }
        }
        if ($icaclsOk) {
            & icacls $FolderPath /deny "${currentUser}:(RX)" 2>$null
            if ($LASTEXITCODE -ne 0) { $icaclsOk = $false }
        }
        if ($icaclsOk) {
            & icacls $FolderPath /grant "Administrators:(F)" 2>$null
            if ($LASTEXITCODE -ne 0) { $icaclsOk = $false }
        }
    } catch { $icaclsOk = $false }

    $efsOk = $true
    if ($attribOk -and $icaclsOk -and $Config -and $Config.features.efs_enabled) {
        try {
            $folderItem = Get-Item $FolderPath -Force
            $isEncrypted = $folderItem.Attributes -band [System.IO.FileAttributes]::Encrypted
            $isCompressed = $folderItem.Attributes -band [System.IO.FileAttributes]::Compressed
            if (-not $isEncrypted) {
                if ($isCompressed) { & compact /u $FolderPath 2>$null }
                $folderItem.Encrypt()
                Write-Host "    EFS: Encriptacion activada" -ForegroundColor Green
                Write-ActivityLog -Message "EFS activado en carpeta: $FolderTag" -LogFile $LogFile
            }
        } catch {
            $efsOk = $false
            Write-Host "    EFS: No se pudo activar ($($_.Exception.Message))" -ForegroundColor Yellow
        }
    }

    if ($attribOk -and $icaclsOk) {
        Write-Host "`n    [OK] Carpeta bloqueada." -ForegroundColor Green
        Write-Host "    Atributos: Oculto, Sistema, Solo lectura" -ForegroundColor Gray
        Write-Host "    Permisos: Acceso restringido" -ForegroundColor Gray
        if ($efsOk -and $Config -and $Config.features.efs_enabled) { Write-Host "    EFS: Encriptacion de carpeta activa" -ForegroundColor Green }
        if (Test-Path $aclBackup) { Write-Host "    Respaldo: Permisos guardados" -ForegroundColor Gray }
        Write-ActivityLog -Message "Carpeta bloqueada: $FolderTag" -LogFile $LogFile
    } else {
        Write-Host "`n    [!] Error al bloquear carpeta." -ForegroundColor Red
        if (-not $attribOk) { Write-Host "    Atributos: Fallaron" -ForegroundColor Red }
        if (-not $icaclsOk) { Write-Host "    Permisos: Fallaron (verifique permisos de administrador)" -ForegroundColor Red }
        Write-ActivityLog -Message "ERROR: Carpeta NO bloqueada: $FolderTag - attrib:$attribOk icacls:$icaclsOk" -LogFile $LogFile
    }
}

function Invoke-RemoveFolderProtection {
    param([string]$FolderPath, [string]$FolderId, [string]$LogFile)

    $aclBackup = "$env:TEMP\folder_perms_${FolderId}.acl"
    $currentUser = whoami 2>$null
    if (-not $currentUser) { $currentUser = $env:USERNAME }

    try {
        try {
            $folderItem = Get-Item $FolderPath -Force
            if ($folderItem.Attributes -band [System.IO.FileAttributes]::Encrypted) {
                $folderItem.Decrypt()
                Write-Host "    EFS: Encriptacion desactivada" -ForegroundColor Green
            }
        } catch {
            Write-Host "    EFS: No se pudo desactivar ($($_.Exception.Message))" -ForegroundColor Yellow
        }

        $restoreOk = $true
        if (Test-Path $aclBackup) {
            & icacls $FolderPath /restore $aclBackup 2>$null
            if ($LASTEXITCODE -eq 0) {
                Remove-Item $aclBackup -Force -ErrorAction SilentlyContinue
            } else {
                $restoreOk = $false
                Write-Host "    [!] Restore de ACL fallo, intentando reset manual..." -ForegroundColor Yellow
            }
        } else {
            $restoreOk = $false
        }

        if (-not $restoreOk) {
            & icacls $FolderPath /remove:d "Users" 2>$null
            & icacls $FolderPath /remove:d $currentUser 2>$null
            & icacls $FolderPath /grant "${currentUser}:(F)" 2>$null
            & icacls $FolderPath /grant "Users:(M)" 2>$null
        }

        & attrib -h -s -r $FolderPath 2>$null
        if ($LASTEXITCODE -ne 0) {
            $item = Get-Item $FolderPath -Force
            $item.Attributes = 'Normal'
        }
    } catch {
        Write-Host "    Error al desbloquear: $_" -ForegroundColor Red
        Pause; return
    }
}

function Update-FolderState {
    param([string]$FolderId, [string]$State, [string]$Tag, [string]$EfsCertHash)

    $registry = Load-FolderRegistry
    for ($i = 0; $i -lt $registry.folders.Count; $i++) {
        if ($registry.folders[$i].id -eq $FolderId) {
            $registry.folders[$i].state = $State
            if ($State -eq 'locked') {
                $registry.folders[$i].locked_at = (Get-Date -Format "yyyy-MM-ddTHH:mm:ss")
            } else {
                $registry.folders[$i].locked_at = $null
            }
            if ($EfsCertHash) {
                $registry.folders[$i].efs_cert_hash = $EfsCertHash
            } else {
                $registry.folders[$i].efs_cert_hash = $null
            }
            break
        }
    }
    Save-FolderRegistry -Registry $registry
}

function Lock-ProtectedFolder {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Bloquear Carpeta" -ForegroundColor Cyan
    Write-Host ""

    $folder = Select-FolderFromRegistry -Action "bloquear"
    if (-not $folder) { Pause; return }

    $folderPath = Resolve-PathVariables $folder.path
    $folderTag = $folder.tag
    $folderId = $folder.id

    if ($folder.state -eq 'locked') {
        Write-Host "    La carpeta ya esta bloqueada." -ForegroundColor Yellow
        Pause; return
    }

    if (-not (Test-Path $folderPath)) {
        Write-Host "    Creando carpeta $folderPath..." -ForegroundColor Yellow
        New-Item -ItemType Directory -Path $folderPath -Force | Out-Null
    }

    Invoke-ApplyFolderProtection -FolderPath $folderPath -FolderTag $folderTag -FolderId $folderId -LogFile $Config.paths.log_file -Config $Config

    $efsHash = $null
    if ($Config.features.efs_enabled) {
        $certInfo = Get-EFSCertInfo
        if ($certInfo) { $efsHash = $certInfo.Thumbprint }
    }
    Update-FolderState -FolderId $folderId -State 'locked' -Tag $folderTag -EfsCertHash $efsHash

    Pause
}

function Unlock-ProtectedFolder {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Desbloquear Carpeta" -ForegroundColor Cyan
    Write-Host ""

    $folder = Select-FolderFromRegistry -Action "desbloquear"
    if (-not $folder) { Pause; return }

    $folderPath = Resolve-PathVariables $folder.path
    $folderId = $folder.id

    if (-not (Test-Path $folderPath)) {
        Write-Host "    La carpeta no existe." -ForegroundColor Red
        Pause; return
    }

    if ($folder.state -ne 'locked') {
        Write-Host "    La carpeta ya esta desbloqueada." -ForegroundColor Yellow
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
    Invoke-RemoveFolderProtection -FolderPath $folderPath -FolderId $folderId -LogFile $Config.paths.log_file
    Update-FolderState -FolderId $folderId -State 'unlocked'

    Write-Host "    [OK] Carpeta desbloqueada." -ForegroundColor Green
    Write-ActivityLog -Message "Carpeta desbloqueada: $($folder.name)" -LogFile $Config.paths.log_file

    Pause
}

function Show-FolderStatus {
    param([hashtable]$Config)

    Clear-Host
    Write-Host "[!] Estado de Carpeta Protegida" -ForegroundColor Cyan
    Write-Host ""

    $folder = Select-FolderFromRegistry -Action "consultar"
    if (-not $folder) { Pause; return }

    $folderPath = Resolve-PathVariables $folder.path
    $folderId = $folder.id

    if (-not (Test-Path $folderPath)) {
        Write-Host "    La carpeta no existe." -ForegroundColor Yellow
        Pause; return
    }

    $item = Get-Item $folderPath -Force
    Write-Host "    Carpeta: $($folder.name) [$($folder.tag)]" -ForegroundColor White
    Write-Host "    Ruta: $folderPath" -ForegroundColor Gray
    Write-Host "    Estado: $($folder.state)" -ForegroundColor $(if ($folder.state -eq 'locked') { 'Red' } else { 'Green' })

    $attribStr = ($item.Attributes).ToString()
    Write-Host "    Atributos: $attribStr" -ForegroundColor Gray

    $efsActive = $item.Attributes -band [System.IO.FileAttributes]::Encrypted
    Write-Host "    EFS: $(if ($efsActive) { 'Activa' } else { 'Inactiva' })" -ForegroundColor $(if ($efsActive) { 'Green' } else { 'Gray' })
    if ($folder.efs_cert_hash) {
        Write-Host "    Cert EFS: $($folder.efs_cert_hash)" -ForegroundColor Gray
    }

    try {
        $permInfo = & icacls $folderPath 2>$null | Where-Object { $_ -notmatch 'Successfully' }
        Write-Host "`n    Permisos:" -ForegroundColor White
        foreach ($line in $permInfo) { Write-Host "    $line" -ForegroundColor Gray }
    } catch {
        Write-Host "    Permisos: No se pudieron leer" -ForegroundColor Yellow
    }

    $aclBackup = "$env:TEMP\folder_perms_${folderId}.acl"
    if (Test-Path $aclBackup) {
        Write-Host "`n    Respaldo de permisos: Existe" -ForegroundColor Green
    } else {
        Write-Host "`n    Respaldo de permisos: No existe" -ForegroundColor Yellow
    }

    Pause
}

function Show-FolderManagement {
    param([hashtable]$Config)

    do {
        Clear-Host
        Write-Host "[!] Administrar Carpetas" -ForegroundColor Cyan
        Write-Host ""

        $registry = Load-FolderRegistry
        if ($registry.folders.Count -gt 0) {
            Write-Host "    Carpetas registradas:" -ForegroundColor White
            for ($i = 0; $i -lt $registry.folders.Count; $i++) {
                $f = $registry.folders[$i]
                $stateSymbol = if ($f.state -eq 'locked') { '[L]' } else { '[U]' }
                Write-Host "    $($i+1). $stateSymbol $($f.name) [$($f.tag)] -> $($f.path)" -ForegroundColor Gray
            }
        } else {
            Write-Host "    No hay carpetas registradas." -ForegroundColor Yellow
        }

        Write-Host ""
        Write-Host "    [A]gregar carpeta" -ForegroundColor Cyan
        if ($registry.folders.Count -gt 0) {
            Write-Host "    [E]liminar carpeta" -ForegroundColor Cyan
        }
        Write-Host "    [V]olver al menu principal" -ForegroundColor Cyan
        Write-Host ""
        $choice = Read-Host "    Elija una opcion"

        switch ($choice.ToUpper()) {
            'A' {
                Write-Host "`n    Nueva carpeta:" -ForegroundColor White
                $newName = Read-Host "    Nombre"
                if (-not $newName) { continue }
                $newTag = Read-Host "    Etiqueta"
                if (-not $newTag) { $newTag = "Custom" }
                $newPath = Read-Host "    Ruta (use %%APPDATA%%\\<nombre> o ruta absoluta)"
                if (-not $newPath) {
                    $newPath = "%APPDATA%\\$newName"
                }

                $newId = [System.IO.Path]::GetRandomFileName().Replace('.', '')
                $newFolder = @{
                    id = $newId
                    name = $newName
                    tag = $newTag
                    path = $newPath
                    state = 'unlocked'
                    created_at = (Get-Date -Format "yyyy-MM-ddTHH:mm:ss")
                    locked_at = $null
                    permissions_backup = $null
                }

                $registry.folders += $newFolder
                Save-FolderRegistry -Registry $registry
                Write-Host "    [OK] Carpeta '$newName' agregada." -ForegroundColor Green
                Write-ActivityLog -Message "Carpeta registrada: $newName" -LogFile $Config.paths.log_file
                Start-Sleep -Seconds 1
            }
            'E' {
                if ($registry.folders.Count -eq 0) { continue }
                $removeIdx = -1
                do {
                    $sel = Read-Host "    Numero de carpeta a eliminar (1-$($registry.folders.Count))"
                    $parsed = [int]::TryParse($sel, [ref]$null)
                    if ($parsed) { $removeIdx = [int]$sel - 1 } else { $removeIdx = -1 }
                } while ($removeIdx -lt 0 -or $removeIdx -ge $registry.folders.Count)

                $removedName = $registry.folders[$removeIdx].name
                $registry.folders = $registry.folders | Where-Object { $_.id -ne $registry.folders[$removeIdx].id }
                Save-FolderRegistry -Registry $registry
                Write-Host "    [OK] Carpeta '$removedName' eliminada." -ForegroundColor Green
                Write-ActivityLog -Message "Carpeta eliminada del registro: $removedName" -LogFile $Config.paths.log_file
                Start-Sleep -Seconds 1
            }
            'V' { return }
            default {
                Write-Host "    Opcion no valida." -ForegroundColor Red
                Start-Sleep -Seconds 1
            }
        }
    } while ($true)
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

    $secureNew = ConvertTo-SecureStringFromPlain $new1
    Save-PasswordHash -Password $secureNew -HashFile $Config.paths.hash_file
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

    $registry = Load-FolderRegistry
    Write-Host "`n    Carpetas protegidas:" -ForegroundColor White
    if ($registry.folders.Count -gt 0) {
        foreach ($f in $registry.folders) {
            $fp = Resolve-PathVariables $f.path
            $stateSymbol = if ($f.state -eq 'locked') { '[L]' } else { '[U]' }
            $exists = Test-Path $fp
            $existsStr = if ($exists) { "Existe" } else { "No existe" }
            Write-Host "    $stateSymbol $($f.name) [$($f.tag)] - $existsStr" -ForegroundColor Gray
        }
    } else {
        Write-Host "    No hay carpetas registradas." -ForegroundColor Yellow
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
    param(
        [string]$SessionId,
        [hashtable]$Config
    )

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
        "$env:TEMP\folder_perms_*.acl"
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
    Write-ActivityLog -Message "Limpieza de temporales: $cleaned archivos ($totalSize bytes)" -LogFile $Config.paths.log_file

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
    $phraseHash = [System.BitConverter]::ToString($sha256.ComputeHash($phraseBytes)).Replace('-', '').ToLowerInvariant()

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

    $rootDir = Split-Path $SCRIPT_DIR -Parent
    $wordListPath = "$rootDir\bip39_wordlist.txt"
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
    $phraseHash = [System.BitConverter]::ToString($sha256.ComputeHash($phraseBytes)).Replace('-', '').ToLowerInvariant()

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
    $phraseHash = [System.BitConverter]::ToString($sha256.ComputeHash($phraseBytes)).Replace('-', '').ToLowerInvariant()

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
        $chainHash = [System.BitConverter]::ToString($sha256.ComputeHash($combinedBytes)).Replace('-', '').ToLowerInvariant()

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

function Show-Manual {
    param([hashtable]$Config)

    $manualPath = "$PSScriptRoot\..\MANUAL.md"
    $resolved = Resolve-PathVariables $manualPath

    if (-not (Test-Path $resolved)) {
        Write-Host "    No se encontro el manual en $resolved" -ForegroundColor Red
        Pause
        return
    }

    Clear-Host
    Write-Host "[!] Manual de Usuario" -ForegroundColor Cyan
    Write-Host ""
    Write-Host "    Abriendo MANUAL.md..." -ForegroundColor Yellow
    Write-Host "    El manual se abrira en su editor predeterminado." -ForegroundColor Gray
    Write-Host "    Si no se abre, puede acceder directamente en:" -ForegroundColor Gray
    Write-Host "    $resolved" -ForegroundColor Cyan
    Write-Host ""

    try {
        Start-Process $resolved
        Write-Host "    [OK] Manual abierto." -ForegroundColor Green
    } catch {
        Write-Host "    No se pudo abrir el manual automaticamente." -ForegroundColor Yellow
        Write-Host "    Abra el archivo manualmente: $resolved" -ForegroundColor Cyan
    }

    Write-ActivityLog -Message "Manual de usuario abierto" -LogFile $config.paths.log_file
    Pause
}

function Close-Zeus {
    param([hashtable]$Config)

    $logFile = $Config.paths.log_file
    Write-ActivityLog -Message "=== Cerrando Zeus Security v5.0 [$SESSION_ID] desde $env:COMPUTERNAME ===" -LogFile $logFile

    Clear-TempFiles -SessionId $SESSION_ID -Config $Config

    Write-Host "`n    [!] Sesion cerrada de forma segura." -ForegroundColor Green
    Start-Sleep -Seconds 1
}


# SIG # Begin signature block
# MIIFwgYJKoZIhvcNAQcCoIIFszCCBa8CAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCCEdWO+NYh1xA9/
# wOgDEWUdxW5Vh8fmSNVURzUkVqBCmqCCAygwggMkMIICDKADAgECAhAYpaLSdtV3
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
# ARUwLwYJKoZIhvcNAQkEMSIEIGFNPuAHC+AL6FUF18SNd/EzcgZt3RN8/SZYChX6
# mdimMA0GCSqGSIb3DQEBAQUABIIBAAkJmbplWdujqSotvSU5glfWJn0o8h94/JFS
# Y8MYZ9gUsk/BlOqqcV0rCcU8e8WA7xLhqcEyN0KkVVHW0qNol02l7vSmg4iiepk5
# kHCPJPaxq5el3xbBPwrPV+VReb+64WUfRXCM6oS7hYLtE+TMiOjjnegtqXPOszNG
# FAd7DxmZbYPJaZ+EfiVJczatNn/Io3pCflqtF9qCCWa02cLgsijPbPU7k5ix+Gbx
# btL1ZL6AP5174GrBRru9A+I8AgBtpQ1DKH1nidCSKEDxNazcyqU5cutoC9g5c8Or
# 7kiEuzEy/UDfKh/Do1sLgN/s3DjgMXfltsPt/XjTm0MxmpFVrxg=
# SIG # End signature block
