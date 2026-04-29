# Changelog

## [5.0.2] - 2026-04-29

### Fixed
- Banner Unicode: UTF-8 BOM en `.ps1` + `[Console]::OutputEncoding` para renderizado correcto de box-drawing chars y emoji
- `icacls` silent failure: verifica `$LASTEXITCODE` en folder lock/unlock; `[OK]` solo si ambas operaciones (attrib + icacls) tienen éxito
- `icacls` unlock: si `/restore` falla, no borra el backup y cae a reset manual en vez de dejar la carpeta en estado inconsistente
- `ConvertTo-SecureStringFromPlain`: función pure .NET que elimina dependencia del módulo `Microsoft.PowerShell.Security`
- Reemplazados class wrappers (`PasswordHasher`, `FileEncryptor`, etc.) por llamadas directas a funciones (`Save-PasswordHash`, `Encrypt-FileAuth`, ...)
- Reemplazados shorthand types (`[Marshal]`, `[File]`, `[Aes]`, etc.) por fully qualified names en `CryptoUtils.ps1`

### Security
- `icacls`: ahora reporta `[!] Error al bloquear carpeta` en vez de `[OK]` cuando los permisos no se aplicaron realmente
- Backup de ACLs ya no se elimina si `/restore` falla (evita pérdida irreversible de permisos)

### Added
- EFS (Encrypting File System) opcional para carpetas protegidas (MED-01): encriptación NTFS vía `[System.IO.FileSystemInfo]::Encrypt()` al bloquear y `::Decrypt()` al desbloquear
- `Test-EFSCapability`: verifica NTFS y existencia de cert EFS antes de aplicar
- `Get-EFSCertInfo`: obtiene thumbprint del certificado EFS actual
- Flag `features.efs_enabled` en `zeus_config.json` (default `false`)

### Tests
- 59/59 tests Pester 5 pasando (19 CryptoUtils + 15 Auth + 25 FolderProtection)
- Nuevo `Tests\FolderProtection.Tests.ps1`: registry (Load/Save/Update-FolderState), attrib layer (Invoke-Apply/Remove), ACL backup, EFS edge cases, icacls (condicional, skip si no admin)

## [5.0.1] - 2026-04-28

### Fixed
- `Clear-TempFiles`: scope frágil de `$config` reemplazado por parámetro explícito
- `Clear-TempFiles`: limpia ACLs multi-folder (`folder_perms_*.acl`)
- `folders_registry.json`: comentarios inválidos removidos (PS 5.1 no soporta JSON con comentarios)
- Off-by-one en parseo de magic bytes ZEUS5 (5 bytes, no 6) — decrypt y tests corregidos
- `[CryptographicOperations]::FixedTimeEquals` reemplazado por implementación manual constant-time (compatibilidad .NET Framework)
- Emojis `🔒🔓` reemplazados por `[L]`/`[U]` (PowerShell 5.1 no los parsea en scripts)
- `New-RecoveryKey`: buscaba `bip39_wordlist.txt` en `Private/` en vez de la raíz
- `Test-LoginAttempt`: ya no depende de class wrapper `[CryptoUtils.PasswordValidator]`
- `Tests/*`: paths, class wrappers, type resolution, y Get-Content scalar en PS 5.1
- `.gitignore`: `folder_perms.acl` → `folder_perms_*.acl`
- `README.md`: menú actualizado con opción 6 Administrar carpetas

### Tests
- 30/30 tests Pester 5 pasando (19 CryptoUtils + 11 Auth)

## [5.0.0] - 2025

### Added
- Migración completa de Batch a PowerShell
- PBKDF2-SHA256 con salt de 32 bytes para hashing de contraseñas
- Comparación en tiempo constante (FixedTimeEquals) contra timing attacks
- Lockout progresivo con backoff exponencial y bloqueo permanente
- Encriptación autenticada AES-256-CBC + HMAC-SHA256
- Hash chain en logs (append-only, detectable si se modifica)
- Script de verificación de integridad SHA-256 de archivos críticos
- Sistema de configuración centralizado (zeus_config.json)
- Clave de recuperación BIP-39 de 24 palabras
- Reporte de auditoría exportable (CSV + HTML)
- Soporte para múltiples carpetas protegidas (schema)
- Detección de entorno hostil (VM, debuggers)
- Restricción de ejecución por usuario de Windows
- Limpieza segura de memoria con ZeroFreeBSTR
- Rotación automática de logs

### Security
- Eliminada la vulnerabilidad de contraseña en texto plano (CRIT-01)
- Eliminada la vulnerabilidad de comparación directa (CRIT-02)
- Eliminado el bucle infinito de login sin límite (CRIT-03)
- Eliminados archivos temporales con datos sensibles (CRIT-04)
- Eliminada la exposición de contraseñas por CommandLine (MED-04)

### Changed
- `zeus_launcher.bat` reemplaza a `zeus.bat` como entry point
- Toda la lógica sensible migrada a PowerShell
- Formato de archivo encriptado: ZEUS5 (MAGIC + SALT + IV + HMAC + CIPHERTEXT)

## [4.0.0] - 2025

### Added
- Release inicial con arquitectura Batch + PowerShell
- Encriptación AES-256 básica
- Protección de carpetas con ATTRIB + ICACLS
- Sistema de autenticación básico
- Logging de actividad
