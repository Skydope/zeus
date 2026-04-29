# Zeus Security Utilities

Herramienta de seguridad para Windows con encriptación AES-256, protección de carpetas, control de acceso y logging forense.

## Requisitos

- Windows 10/11
- PowerShell 5.1+
- Privilegios de administrador (para funciones de bloqueo de carpeta)

## Instalación

```powershell
git clone https://github.com/Skydope/zeus
cd zeus
.\zeus_launcher.bat
```

En la primera ejecución te pedirá establecer una contraseña maestra.

## Uso

```
Ejecutar:  .\zeus_launcher.bat

Menú principal:
  1.  Encriptar archivo (AES-256 + HMAC)
  2.  Desencriptar archivo
  3.  Bloquear carpeta
  4.  Desbloquear carpeta
  5.  Estado de carpeta
  6.  Administrar carpetas
  7.  Cambiar contraseña
  8.  Ver logs de actividad
  9.  Estado del sistema
  10. Mantenimiento de logs
   11. Exportar reporte de auditoría
   12. Ver manual de usuario
   0.  Salir
```

## Características

- **Encriptación autenticada**: AES-256-CBC + HMAC-SHA256 con PBKDF2
- **Hash de contraseñas**: PBKDF2-SHA256 con salt de 32 bytes y 100k iteraciones
- **Protección de carpetas**: ATTRIB + ICACLS con respaldo de permisos y verificación `$LASTEXITCODE`
- **Lockout progresivo**: Backoff exponencial con bloqueo permanente
- **Logs con hash chain**: Cadena de hash SHA-256 para detección de manipulación
- **Recuperación**: Clave BIP-39 de 24 palabras
- **Verificación de integridad**: SHA-256 de scripts críticos al inicio
- **Restricción por usuario**: Control de acceso por cuenta de Windows

## Arquitectura

```
zeus_launcher.bat     → Launcher mínimo (solo orquesta)
zeus_core.ps1        → UI, auth, lógica de negocio
Private\Include.ps1  → Funciones de UI, menús, folder mgmt
Private\CryptoUtils.ps1 → Primitivas criptográficas
zeus_config.json     → Configuración centralizada
verify_integrity.ps1 → Verificación SHA-256 de integridad
```

## Licencia

MIT
