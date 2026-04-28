# Changelog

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
