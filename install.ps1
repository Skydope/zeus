param(
    [string]$InstallDir,
    [switch]$MachineWide,
    [switch]$NoPath,
    [switch]$NoModule,
    [switch]$NoShortcut,
    [switch]$Uninstall,
    [switch]$Force
)

$sourceDir = $PSScriptRoot
if (-not $sourceDir) { $sourceDir = Get-Location }

$requiredFiles = @(
    'Zeus.psd1', 'Zeus.psm1', 'zeus_core.ps1', 'zeus_config.json',
    'zeus_launcher.bat', 'verify_integrity.ps1', 'folders_registry.json',
    'bip39_wordlist.txt', 'LICENSE', 'README.md', 'CHANGELOG.md',
    'Private\CryptoUtils.ps1', 'Private\Include.ps1', 'Public\Start-Zeus.ps1'
)

function Write-Step { param([string]$Msg) Write-Host "  [$([char]0x2714)] $Msg" -ForegroundColor Green }
function Write-Warn { param([string]$Msg) Write-Host "  [!] $Msg" -ForegroundColor Yellow }
function Write-Err  { param([string]$Msg) Write-Host "  [x] $Msg" -ForegroundColor Red }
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

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    $p = [Security.Principal.WindowsPrincipal] $id
    return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Add-ToPath {
    param([string]$Path, [string]$Scope)
    $current = [Environment]::GetEnvironmentVariable('Path', $Scope)
    if ($current -notlike "*$Path*") {
        $new = "$Path;$current"
        [Environment]::SetEnvironmentVariable('Path', $new, $Scope)
        $env:Path = "$Path;$env:Path"
        return $true
    }
    return $false
}

function Remove-FromPath {
    param([string]$Path, [string]$Scope)
    $current = [Environment]::GetEnvironmentVariable('Path', $Scope)
    if ($current -like "*$Path*") {
        $new = ($current -split ';' | Where-Object { $_ -ne $Path }) -join ';'
        [Environment]::SetEnvironmentVariable('Path', $new, $Scope)
        return $true
    }
    return $false
}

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
                    🔐 UTILIDADES DE SEGURIDAD v5.0 — Instalador 🔐      z$"
                         Desarrollado por Skydope                       zP
"@ -ForegroundColor Green

if (-not $InstallDir) {
    $InstallDir = if ($MachineWide) { "$env:ProgramFiles\Zeus" } else { "$env:LOCALAPPDATA\Zeus" }
}

if ($MachineWide -and -not (Test-Admin)) {
    Write-Err "Instalacion machine-wide requiere permisos de administrador."
    Write-Host "    Ejecuta PowerShell como Administrador y volve a intentar." -ForegroundColor Yellow
    exit 1
}

$scope = if ($MachineWide) { 'Machine' } else { 'User' }

# --- UNINSTALL ---
if ($Uninstall) {
    Write-Host "`n[!] Desinstalando Zeus..." -ForegroundColor Yellow

    $removedPath = Remove-FromPath -Path $InstallDir -Scope $scope
    if ($removedPath) { Write-Step "PATH actualizado" }

    $shim = "$InstallDir\zeus.cmd"
    if (Test-Path $shim) { Remove-Item $shim -Force; Write-Step "Shim zeus.cmd eliminado" }

    $moduleLink = "$([Environment]::GetFolderPath('MyDocuments'))\WindowsPowerShell\Modules\Zeus"
    if (Test-Path $moduleLink) {
        $item = Get-Item $moduleLink -Force
        if ($item.LinkType -eq 'Junction') { Remove-Item $moduleLink -Force }
        elseif (-not (Get-ChildItem $moduleLink | Where-Object { $_.Name -ne $InstallDir })) { Remove-Item $moduleLink -Recurse -Force }
        Write-Step "Modulo PowerShell removido"
    }

    $desktop = [Environment]::GetFolderPath('Desktop')
    $lnk = "$desktop\Zeus Security Utilities.lnk"
    if (Test-Path $lnk) { Remove-Item $lnk -Force; Write-Step "Acceso directo eliminado" }

    Write-Host ""
    Write-Host "[OK] Componentes de Zeus desinstalados." -ForegroundColor Green
    Write-Host ""

    $resp = Read-Host "    ?Eliminar tambien los directorios de instalacion y datos de usuario? (s/N)"
    if ($resp -match '^(s|S|y|Y)$') {
        if (Test-Path $InstallDir) {
            Remove-Item $InstallDir -Recurse -Force
            Write-Step "Directorio de instalacion eliminado: $InstallDir"
        }
        $userDataDir = "$env:APPDATA\Zeus"
        if (Test-Path $userDataDir) {
            Remove-Item $userDataDir -Recurse -Force
            Write-Step "Datos de usuario eliminados: $userDataDir"
        }
        Write-Host ""
        Write-Host "[OK] Zeus eliminado por completo." -ForegroundColor Green
    } else {
        Write-Host "    Los archivos en $InstallDir se pueden eliminar manualmente." -ForegroundColor Gray
        Write-Host "    Los datos de usuario en %APPDATA%\Zeus\ NO se modificaron." -ForegroundColor Gray
    }

    exit 0
}

# --- PREREQUISITES ---
Write-Host "[1/8] Verificando prerequisitos..." -ForegroundColor White
$errors = @()

if ($PSVersionTable.PSVersion.Major -lt 5) {
    $errors += "PowerShell 5.1+ requerido (version actual: $($PSVersionTable.PSVersion))"
}

$os = Get-WmiObject Win32_OperatingSystem
if ($os.Version -match '^(\d+)\.') {
    $majorVer = [int]$Matches[1]
    if ($majorVer -lt 10) { $errors += "Windows 10+ requerido" }
}

if ($errors.Count -gt 0) {
    foreach ($e in $errors) { Write-Err $e }
    exit 1
}
Write-Step "Sistema compatible (PS $($PSVersionTable.PSVersion), Windows $($os.Caption))"

# --- SOURCE FILES ---
Write-Host "[2/8] Verificando archivos fuente..." -ForegroundColor White
$missing = @()
foreach ($f in $requiredFiles) {
    $path = Join-Path $sourceDir $f
    if (-not (Test-Path $path)) { $missing += $f }
}
if ($missing.Count -gt 0) {
    Write-Err "Archivos faltantes en $sourceDir :"
    foreach ($m in $missing) { Write-Host "      - $m" -ForegroundColor Red }
    Write-Host "    Ejecuta install.ps1 desde el directorio raiz de Zeus." -ForegroundColor Yellow
    exit 1
}
Write-Step "$($requiredFiles.Count) archivos encontrados"

# --- BACKUP ---
Write-Host "[3/8] Preparando instalacion..." -ForegroundColor White
if (Test-Path $InstallDir) {
    if (-not $Force) {
        $resp = Read-Host "    Ya existe una instalacion en $InstallDir. $([char]0x00BF)Sobrescribir? (s/N)"
        if ($resp -notmatch '^(s|S|y|Y)$') { Write-Host "    Instalacion cancelada." -ForegroundColor Yellow; exit 0 }
    }
    $backupStamp = Get-Date -Format 'yyyyMMddHHmmss'
    $backupDir = "$InstallDir.backup.$backupStamp"
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
    Copy-Item "$InstallDir\zeus_config.json" "$backupDir\" -ErrorAction SilentlyContinue
    Copy-Item "$InstallDir\folders_registry.json" "$backupDir\" -ErrorAction SilentlyContinue
    Write-Step "Backup de configuracion en $backupDir"
} else {
    New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
}

# --- COPY FILES ---
Write-Host "[4/8] Copiando archivos..." -ForegroundColor White
$fileCount = $requiredFiles.Count
for ($idx = 0; $idx -lt $fileCount; $idx++) {
    $f = $requiredFiles[$idx]
    Show-ProgressBar -Current $idx -Total $fileCount -Message "Copiando $f"
    $src = Join-Path $sourceDir $f
    $dstDir = Split-Path (Join-Path $InstallDir $f) -Parent
    if (-not (Test-Path $dstDir)) { New-Item -ItemType Directory -Path $dstDir -Force | Out-Null }
    Copy-Item -Path $src -Destination (Join-Path $InstallDir $f) -Force
}
Show-ProgressBar -Current $fileCount -Total $fileCount
Write-Step "$fileCount archivos copiados a $InstallDir"

# --- SHIM ---
Write-Host "[5/8] Creando shim zeus.cmd..." -ForegroundColor White
$shimContent = @"
@echo off
"%~dp0zeus_launcher.bat" %*
"@
$shimPath = Join-Path $InstallDir 'zeus.cmd'
$shimContent | Set-Content $shimPath -Encoding ASCII
Write-Step "Shim creado: $shimPath"

# --- PATH ---
Write-Host "[6/8] Registrando en PATH..." -ForegroundColor White
if ($NoPath) {
    Write-Warn "Omitido (flag -NoPath)"
} else {
    $pathAdded = Add-ToPath -Path $InstallDir -Scope $scope
    if ($pathAdded) { Write-Step "Directorio agregado al PATH de $scope" }
    else { Write-Warn "Ya estaba en el PATH" }
}

# --- MODULE ---
Write-Host "[7/8] Registrando modulo PowerShell..." -ForegroundColor White
if ($NoModule) {
    Write-Warn "Omitido (flag -NoModule)"
} else {
    $docs = [Environment]::GetFolderPath('MyDocuments')
    $psModPath = if ($MachineWide) {
        "$env:ProgramFiles\WindowsPowerShell\Modules\Zeus"
    } else {
        "$docs\WindowsPowerShell\Modules\Zeus"
    }
    $modDir = Split-Path $psModPath -Parent
    if (-not (Test-Path $modDir)) { New-Item -ItemType Directory -Path $modDir -Force | Out-Null }

    if (Test-Path $psModPath) {
        $existing = Get-Item $psModPath -Force
        if ($existing.LinkType -eq 'Junction') {
            Remove-Item $psModPath -Force
        } else {
            Remove-Item $psModPath -Recurse -Force
        }
    }
    try {
        New-Item -ItemType Junction -Path $psModPath -Target $InstallDir -Force | Out-Null
        Write-Step "Modulo registrado en $psModPath"
    } catch {
        Write-Warn "No se pudo crear el junction point: $_"
        Write-Warn "Podes importar el modulo manualmente: Import-Module $InstallDir\Zeus.psd1"
    }
}

# --- SHORTCUT ---
Write-Host "[8/8] Creando acceso directo..." -ForegroundColor White
if ($NoShortcut) {
    Write-Warn "Omitido (flag -NoShortcut)"
} else {
    $desktop = [Environment]::GetFolderPath('Desktop')
    $lnkPath = "$desktop\Zeus Security Utilities.lnk"
    try {
        $wshell = New-Object -ComObject WScript.Shell
        $shortcut = $wshell.CreateShortcut($lnkPath)
        $shortcut.TargetPath = "$InstallDir\zeus.cmd"
        $shortcut.WorkingDirectory = $InstallDir
        $shortcut.Description = "Zeus Security Utilities - AES-256 encryption, folder protection, audit logging"
        $shortcut.Save()
        Write-Step "Acceso directo creado en el escritorio"
    } catch {
        Write-Warn "No se pudo crear el acceso directo: $_"
    }
}

# --- INTEGRITY ---
$integrityScript = Join-Path $InstallDir 'verify_integrity.ps1'
if (Test-Path $integrityScript) {
    try {
        & $integrityScript -Action register 2>$null
        Write-Step "Integridad de archivos registrada"
    } catch {}
}

# --- SUMMARY ---
Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host "  Zeus Security Utilities instalado!" -ForegroundColor Green
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  Directorio: $InstallDir" -ForegroundColor White
if (-not $NoPath) {
    Write-Host "  Uso desde terminal: zeus" -ForegroundColor Green
}
Write-Host "  Modulo PowerShell:  Import-Module Zeus; Start-Zeus" -ForegroundColor Gray
Write-Host "  Desktop shortcut:   Zeus Security Utilities.lnk" -ForegroundColor Gray
Write-Host ""
Write-Host "  Para desinstalar:" -ForegroundColor Gray
Write-Host "    .\install.ps1 -Uninstall" -ForegroundColor Gray
Write-Host ""

if (-not (Test-Admin)) {
    Write-Warn "Ejecutaste sin permisos de administrador."
    Write-Host "    Funciones de bloqueo de carpeta (ICACLS + EFS) requieren admin." -ForegroundColor Yellow
    Write-Host "    Si necesitas esas funciones, ejecuta Zeus como Administrador." -ForegroundColor Yellow
}
