<div align="center">

# Zeus Security Utilities

> Cifrado de archivos, protección de carpetas y logging forense para Windows.

[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Version](https://img.shields.io/badge/version-5.0.2-green.svg)]()
[![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-blue.svg)]()
[![CI](https://img.shields.io/github/actions/workflow/status/Skydope/zeus/test.yml?branch=main)]()
[![PRs Welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)]()

</div>

<details>
<summary>🇬🇧 View in English</summary>

**Zeus Security Utilities** — Windows security tool with AES-256 authenticated encryption, folder protection via ATTRIB + ICACLS, forensic audit logging with hash chain integrity, and PBKDF2-based authentication with progressive lockout.

**Quick install (recommended):**
```powershell
scoop bucket add skydope https://github.com/Skydope/scoop-bucket
scoop install zeus
zeus
```

Or use the standalone installer: `.\install.ps1`

Once running, the main menu offers 12 options: file encryption/decryption, folder lock/unlock, password change, activity logs, audit reports, and more.

Full documentation in Spanish below. Issues and PRs in English are also welcome.

</details>

---

## Tabla de Contenidos

- [Descripción General](#descripción-general)
- [Características](#características)
- [Stack Tecnológico](#stack-tecnológico)
- [Comenzando](#comenzando)
- [Uso](#uso)
- [Tests](#tests)
- [Arquitectura](#arquitectura)
- [Contribuir](#contribuir)
- [Licencia](#licencia)

---

## Descripción General

Zeus es una herramienta de seguridad para Windows que combina **cifrado autenticado AES-256**, **protección de carpetas** mediante ACLs + atributos NTFS, y **logging forense** con cadena de hash para detectar manipulación. Está pensada para usuarios técnicos que necesitan proteger archivos sensibles en sus propios equipos sin depender de servicios en la nube.

El proyecto nació como un script batch y evolucionó a un **módulo PowerShell** completo con 75 tests, firma de código, detección de entornos hostiles (VM/debuggers) y distribución vía Scoop.

---

## Características

- 🔒 **Cifrado autenticado** — AES-256-CBC + HMAC-SHA256 con dos claves independientes (enc y mac), derivadas via PBKDF2 con 100k iteraciones.
- 🔑 **Hash de contraseñas** — PBKDF2-SHA256 con salt de 32 bytes, comparación en tiempo constante y migración automática desde hashes legacy.
- 🛡️ **Protección de carpetas** — ATTRIB (`+h +s +r`) + ICACLS con respaldo de ACLs, verificación de `$LASTEXITCODE` y restauración atómica.
- 🗂️ **Soporte EFS opcional** — Cifrado via Encrypting File System con detección automática de capacidad y certificado.
- 📋 **Logging forense** — Hash chain SHA-256 por entrada para detectar manipulación, más Windows Event Log integrado.
- 🚫 **Lockout progresivo** — Backoff exponencial (`2^intentos`) con bloqueo permanente al alcanzar el máximo.
- 🔐 **Recuperación BIP-39** — Frase de 24 palabras de la wordlist oficial (2048 palabras) para restablecer acceso.
- 🧪 **Verificación de integridad** — SHA-256 de scripts críticos al iniciar, con firma de código en todos los archivos.
- 👤 **Restricción por usuario** — Control de acceso por cuenta de Windows (`security.authorized_user` en config).
- 🖥️ **Detección de entorno hostil** — Identifica VMs (VirtualBox, VMware, Hyper-V, QEMU, KVM) y debuggers antes de ejecutar.
- 🧩 **Uso como módulo** — `Import-Module Zeus; Start-Zeus` para integrar en pipelines de PowerShell.
- 🧹 **Limpieza segura de memoria** — ZeroFreeBSTR + GC forzado + sobrescritura de archivos en 3 pasadas.

---

## Stack Tecnológico

| Capa | Tecnología | Notas |
|------|-----------|-------|
| Runtime | PowerShell 5.1+ | Full language mode, execution policy Bypass |
| Cifrado | AES-256-CBC + HMAC-SHA256 | Via `System.Security.Cryptography` |
| Hash | PBKDF2-SHA256 | Salt 32 bytes, 100k iteraciones |
| Folder Lock | ATTRIB + ICACLS | Con respaldo y restauración de ACLs |
| EFS | `System.Security.Cryptography.ProtectData` | Opcional, detecta soporte automáticamente |
| Testing | Pester 5 | 75 tests, mocks con NSubstitute |
| CI/CD | GitHub Actions | Push/PR triggers + release automático |

---

## Comenzando

### Prerrequisitos

- Windows 10/11
- PowerShell 5.1+
- Privilegios de administrador (para funciones de bloqueo de carpeta)
- [Scoop](https://scoop.sh) (para el método recomendado)

### Instalación

#### 1. Scoop (recomendado)

```powershell
scoop bucket add skydope https://github.com/Skydope/scoop-bucket
scoop install zeus
zeus
```

> [!NOTE]
> Scoop mantiene Zeus actualizado automáticamente. Corré `scoop update zeus` para obtener la última versión.

#### 2. Instalador PowerShell

```powershell
# Descargar y ejecutar el instalador
Invoke-WebRequest -Uri https://raw.githubusercontent.com/Skydope/zeus/main/install.ps1 -OutFile install.ps1
.\install.ps1

# Flags disponibles:
#   -MachineWide    Instalación para todos los usuarios
#   -NoPath         No agregar al PATH
#   -NoModule       No instalar el módulo PowerShell
#   -NoShortcut     No crear acceso directo
#   -Uninstall      Desinstalar Zeus
#   -Force          Sobrescribir sin confirmar
```

#### 3. Clonar el repositorio

```powershell
git clone https://github.com/Skydope/zeus.git
cd zeus
.\zeus_launcher.bat
```

En la primera ejecución te pedirá establecer una contraseña maestra.

### Verificación

```powershell
# Como módulo
Import-Module Zeus
Get-Command -Module Zeus

# Con el launcher
.\zeus_launcher.bat
# → Opción 9: Estado del sistema
```

---

## Uso

### Launcher tradicional

```powershell
.\zeus_launcher.bat
```

### Como módulo PowerShell

```powershell
Import-Module Zeus
Start-Zeus
```

### Menú principal

```
 1.  Encriptar archivo (AES-256 + HMAC)
 2.  Desencriptar archivo
 3.  Bloquear carpeta
 4.  Desbloquear carpeta
 5.  Estado de carpeta
 6.  Administrar carpetas
 7.  Cambiar contraseña
 8.  Ver logs de actividad
 9.  Estado del sistema
10.  Mantenimiento de logs
11.  Exportar reporte de auditoría
12.  Ver manual de usuario
 0.  Salir
```

> [!TIP]
> Tenés el manual completo en [MANUAL.md](MANUAL.md) con explicación detallada de cada opción.

---

## Tests

Zeus tiene una suite de **75 tests** con [Pester 5](https://pester.dev/) que se ejecutan en CI via GitHub Actions:

| Archivo | Tests | Cobertura |
|---------|-------|-----------|
| `Tests/CryptoUtils.Tests.ps1` | 19 | RNG, PBKDF2 round-trip, AES encrypt/decrypt, HMAC, secure delete |
| `Tests/Auth.Tests.ps1` | 15 | Login validation, hash chain, recovery key BIP-39, EFS |
| `Tests/FolderProtection.Tests.ps1` | 41 | Registry CRUD, attrib/icacls, Lock/Unlock/Show-FolderStatus |

```powershell
# Ejecutar tests localmente
Import-Module Pester
Invoke-Pester ./Tests
```

---

## Arquitectura

```
zeus/
├── zeus_launcher.bat           → Launcher batch (orquesta)
├── zeus_core.ps1               → Script standalone
├── Zeus.psd1                   → Manifest del módulo (v5.0.2)
├── Zeus.psm1                   → Loader del módulo
├── Public/
│   └── Start-Zeus.ps1          → Entry point exportado
├── Private/
│   ├── Include.ps1             → UI, auth, folder mgmt, logs, recovery
│   └── CryptoUtils.ps1         → Primitivas criptográficas
├── install.ps1                 → Instalador
├── verify_integrity.ps1        → Verificación SHA-256
├── bip39_wordlist.txt          → Wordlist BIP-39 (2048 palabras)
├── zeus_config.json            → Configuración centralizada
├── folders_registry.json       → Registro de carpetas protegidas
├── Tests/
│   ├── CryptoUtils.Tests.ps1
│   ├── Auth.Tests.ps1
│   └── FolderProtection.Tests.ps1
├── CHANGELOG.md                → Historial de versiones
├── MANUAL.md                   → Manual de usuario
└── LICENSE                     → MIT
```

El flujo de ejecución empieza en el launcher o módulo, carga las funciones de `Private/`, ejecuta `Test-HostileEnvironment` para detectar VMs/debuggers, corre `Initialize-Zeus` para el primer setup o migración legacy, valida el usuario con `Test-AuthorizedUser`, presenta la pantalla de login con PBKDF2 y lockout progresivo, y finalmente muestra el menú principal.

---

## Contribuir

Las contribuciones son bienvenidas. Seguí estos pasos:

1. Hacé un fork del repositorio
2. Creá una branch (`git checkout -b feat/mi-feature`)
3. Commiteá tus cambios siguiendo [Conventional Commits](https://www.conventionalcommits.org/)
4. Hacé push y abrí un Pull Request

> [!NOTE]
> Los issues y PRs en español son bienvenidos 🙌

Consultá el [CHANGELOG.md](CHANGELOG.md) para ver el historial de versiones.

---

## Licencia

Distribuido bajo la [Licencia MIT](LICENSE).
