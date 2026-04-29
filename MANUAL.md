# Manual de Usuario — Zeus Security Utilities

**Versión:** 5.0.2  
**Autor:** Skydope  
**Licencia:** MIT

---

## Índice

1. [Introducción](#1-introducción)
2. [Requisitos e Instalación](#2-requisitos-e-instalación)
3. [Autenticación](#3-autenticación)
4. [Encriptación de Archivos](#4-encriptación-de-archivos-aes-256--hmac)
5. [Protección de Carpetas](#5-protección-de-carpetas)
6. [Administración del Sistema](#6-administración-del-sistema)
7. [Seguridad](#7-seguridad)
8. [Configuración](#8-configuración)
9. [Troubleshooting](#9-troubleshooting)
10. [Preguntas Frecuentes](#10-preguntas-frecuentes)
11. [Changelog](#11-changelog)

---

## 1. Introducción

Zeus Security Utilities es una herramienta de seguridad para Windows que corre en terminal. Proporciona:

- **Encriptación de archivos** con AES-256-CBC autenticado con HMAC-SHA256
- **Protección de carpetas** mediante atributos del sistema y ACLs
- **Autenticación** con PBKDF2-SHA256 y lockout progresivo
- **Log forense** con hash chain (detección de manipulación)
- **Recuperación de acceso** mediante frase BIP-39 de 24 palabras
- **Reportes de auditoría** exportables en CSV y HTML

Diseñada para usuarios que necesitan una capa adicional de seguridad en sus archivos sin depender de servicios cloud ni software privativo.

### Filosofía

- La contraseña maestra **nunca** se almacena en texto plano
- Los archivos encriptados incluyen verificación de integridad (HMAC)
- Los logs encadenan hashes SHA-256 — cualquier modificación es detectable
- Todo el código sensible corre en PowerShell, no en Batch

---

## 2. Requisitos e Instalación

### Requisitos del sistema

| Componente | Requisito |
|---|---|
| Sistema operativo | Windows 10 / Windows 11 |
| PowerShell | 5.1 o superior |
| Privilegios | Administrador (para bloqueo de carpetas con ICACLS) |

### Instalación

```powershell
git clone https://github.com/Skydope/zeus
cd zeus
.\zeus_launcher.bat
```

También podés descargar el ZIP de la última versión desde [GitHub Releases](https://github.com/Skydope/zeus/releases), extraerlo y ejecutar `zeus_launcher.bat`.

### Instalación mediante install.ps1

```powershell
# Instalación para el usuario actual (no requiere admin)
.\install.ps1

# Instalación para todos los usuarios (requiere admin)
.\install.ps1 -MachineWide
```

El instalador copia los archivos, agrega el directorio al PATH, registra el módulo PowerShell y crea un acceso directo en el escritorio. Después de instalado podés ejecutar `zeus` desde cualquier terminal.

```powershell
# Uso post-instalación
zeus                                  # Via shim zeus.cmd
Import-Module Zeus; Start-Zeus        # Via módulo PowerShell
```

Para desinstalar:
```powershell
.\install.ps1 -Uninstall
```

**Nota:** La desinstalación remueve PATH, shim y módulo, pero preserva tus datos en `%APPDATA%\Zeus\`.

### Primera ejecución

Al ejecutar Zeus por primera vez:

1. Se crea la carpeta `%APPDATA%\Zeus\` con los archivos de configuración
2. Se te pedirá establecer una **contraseña maestra** (ingresala dos veces para confirmar)
3. Se generará una **clave de recuperación BIP-39** de 24 palabras
   - **IMPORTANTE:** Guardala en un lugar seguro offline. No se mostrará nuevamente.
4. Se crea una carpeta protegida por defecto en `%APPDATA%\Global`
5. El sistema está listo para usar

### Estructura de archivos

```
zeus/                        ← Repositorio / directorio de instalación
├── zeus_launcher.bat       ← Entry point (lanzador)
├── zeus_core.ps1           ← Script principal standalone
├── Zeus.psd1               ← Manifiesto del módulo PowerShell
├── Zeus.psm1               ← Entry point del módulo
├── zeus_config.json        ← Configuración centralizada
├── folders_registry.json   ← Registro de carpetas protegidas
├── verify_integrity.ps1    ← Verificación de integridad SHA-256
├── install.ps1             ← Instalador (per-user / -MachineWide)
├── bip39_wordlist.txt      ← Wordlist BIP-39 (2048 palabras)
├── Private/
│   ├── CryptoUtils.ps1     ← Primitivas criptográficas
│   └── Include.ps1         ← Funciones core (UI, auth, lógica)
├── Public/
│   └── Start-Zeus.ps1      ← Entry point del módulo
└── Tests/
    ├── CryptoUtils.Tests.ps1
    ├── Auth.Tests.ps1
    └── FolderProtection.Tests.ps1

%APPDATA%\Zeus\              ← Creado en primera ejecución
├── auth.hash               ← Hash PBKDF2 de la contraseña maestra
├── recovery.key            ← Hash SHA-256 de la frase de recuperación
├── Logs\
│   └── activity.log        ← Log con hash chain
└── integrity.sha256        ← Hashes de integridad de scripts
```

---

## 3. Autenticación

### Pantalla de login

Al iniciar Zeus, se muestra la pantalla de autenticación con tres opciones:

```
[I]ngresar contraseña
[R]ecuperar acceso con frase BIP-39    (si hay recovery configurado)
[S]alir
```

### Lockout progresivo

Zeus implementa un sistema de bloqueo progresivo para prevenir fuerza bruta:

| Intento | Acción |
|---|---|
| 1-2 | Delay de `2^intentos` segundos |
| 3-4 | Delay de `4 * intento` segundos |
| 5 | Bloqueo de 300 segundos (configurable) |

El contador se **resetea** automáticamente después del tiempo de bloqueo o al iniciar sesión exitosamente. Cada intento fallido queda registrado en el log.

### Recuperación de acceso (BIP-39)

Si configuraste la clave de recuperación durante el setup inicial:

1. En la pantalla de login, seleccioná `[R]`
2. Ingresá tu frase de 24 palabras exactamente como fue generada
3. Si la frase es válida, se te pedirá establecer una **nueva contraseña maestra**
4. Se generará automáticamente una **nueva frase de recuperación**

**Importante:** La frase de recuperación solo se muestra **una vez** durante el setup o después de cambiar la contraseña. Si la perdés, no hay forma de recuperar el acceso.

### Cambiar contraseña

Desde el menú principal, opción **7**. El flujo es:

1. Ingresá la contraseña actual (validación contra el hash PBKDF2)
2. Ingresá la nueva contraseña dos veces
3. Si hay recovery habilitado, se genera una **nueva clave de recuperación**
   - Anotá la nueva frase — la anterior queda inválida

---

## 4. Encriptación de Archivos (AES-256 + HMAC)

Zeus usa **AES-256-CBC** con **HMAC-SHA256** para encriptación autenticada. Esto significa que los archivos no solo están cifrados, sino que también incluyen un código de verificación que detecta cualquier manipulación.

### Formato ZEUS5

Los archivos encriptados usan el formato `ZEUS5`:

```
┌──────────────────────────────────────────────────────────────────────┐
│ MAGIC  │ SALT      │ IV        │ HMAC      │ CIPHERTEXT             │
│ 5 bytes │ 32 bytes  │ 16 bytes  │ 32 bytes  │ variable               │
├─────────┼───────────┼───────────┼───────────┼────────────────────────┤
│ "ZEUS5" │ key salt  │ AES-CBC   │ HMAC-     │ AES-256-CBC ciphertext │
│         │           │ random IV │ SHA256    │                        │
└──────────────────────────────────────────────────────────────────────┘
```

**Proceso de encriptación:**
1. Se genera un salt aleatorio (32 bytes)
2. Se deriva clave de encriptación: `PBKDF2(password, salt, 100000, SHA256)` → 32 bytes
3. Se deriva clave HMAC: `PBKDF2(password + "_mac", salt, 100000, SHA256)` → 32 bytes
4. Se genera IV aleatorio (16 bytes)
5. Se encripta con AES-256-CBC + PKCS7
6. Se calcula HMAC-SHA256 sobre `salt + iv + ciphertext`
7. Se escribe `ZEUS5 + salt + iv + hmac + ciphertext`

**Proceso de desencriptación:**
1. Se verifica el magic `ZEUS5`
2. Se extraen salt, iv, hmac, ciphertext
3. Se derivan las mismas claves
4. Se verifica HMAC **antes de descifrar** (si falla → archivo manipulado)
5. Se descifra con AES-256-CBC
6. Se retorna el contenido original

### Opción 1 — Encriptar archivo

1. Ingresá la ruta del archivo a encriptar
2. Ingresá una contraseña de encriptación (puede ser distinta de la maestra)
3. Zeus genera `archivo.aes`
4. Opcional: podés eliminar el original de forma segura (sobrescritura + delete)

### Opción 2 — Desencriptar archivo

1. Ingresá la ruta del archivo `.aes`
2. Zeus verifica el magic `ZEUS5` y extrae los componentes
3. Ingresá la contraseña de desencriptación
4. Zeus verifica HMAC — si falla, el archivo está corrupto o manipulado
5. Si HMAC coincide, se descifra y guarda el archivo original
6. Opcional: podés eliminar el archivo encriptado de forma segura

### Eliminación segura

Zeus puede eliminar archivos sobrescribiéndolos con datos aleatorios antes de borrarlos (3 pasadas por defecto). Esto previene la recuperación del contenido mediante software forense.

---

## 5. Protección de Carpetas

Zeus protege carpetas combinando tres mecanismos:

- **Atributos del sistema**: oculta la carpeta (`+h +s +r`)
- **Permisos NTFS (ICACLS)**: deniega acceso a usuarios no autorizados
- **EFS (Encrypting File System)**: encriptación a nivel de filesystem NTFS (opcional)

**Requerimiento:** Administrador para `ICACLS /deny` y EFS.

### Opción 3 — Bloquear carpeta

1. Seleccioná una carpeta del registro
2. Zeus aplica `attrib +h +s +r` y `icacls /deny`
3. Se guarda un respaldo de los permisos originales (`folder_perms_<id>.acl`)
4. La carpeta queda oculta y con acceso restringido

### Opción 4 — Desbloquear carpeta

1. Seleccioná una carpeta bloqueada del registro
2. Ingresá la contraseña maestra (validación contra hash)
3. Zeus restaura los permisos originales desde el respaldo
4. Si no hay respaldo, restaura permisos por defecto
5. Remueve atributos `+h +s +r`

### Opción 5 — Estado de carpeta

Muestra información detallada de una carpeta registrada:

- Ruta completa
- Estado (bloqueada/desbloqueada)
- Atributos actuales
- Estado EFS (activa / inactiva)
- Certificado EFS (thumbprint)
- Permisos NTFS
- Existencia del respaldo de ACL

### Opción 6 — Administrar carpetas

Submenú para gestionar el registro de carpetas protegidas:

- **[A]gregar carpeta**: nombre, etiqueta, ruta (podés usar `%APPDATA%\...`)
- **[E]liminar carpeta**: la saca del registro (no borra la carpeta física)
- **[V]olver**: al menú principal

Cada carpeta en el registro tiene:
- `id` único
- `name` y `tag` para identificarla
- `path` (soporta variables de entorno como `%APPDATA%`)
- `state` (locked / unlocked)
- `permissions_backup` (ruta al respaldo de ACL)
- `efs_cert_hash` (thumbprint del certificado EFS, si aplica)

### Encriptación EFS (NTFS) — Opcional

EFS es una función de Windows que encripta carpetas a nivel de filesystem NTFS. Incluso si alguien accede al disco físicamente, los datos son ilegibles sin el certificado EFS del usuario.

**Activación:** En `zeus_config.json`, cambiar `features.efs_enabled` a `true`:

```json
"features": { "efs_enabled": true }
```

Al bloquear una carpeta con EFS activo:

1. Zeus aplica `attrib +h +s +r` (oculta la carpeta)
2. Zeus aplica `icacls /deny` (restringe permisos)
3. Zeus ejecuta `Encrypt()` sobre la carpeta — se marca como encriptada NTFS
4. Todos los archivos nuevos dentro de la carpeta se encriptan automáticamente

Al desbloquear, Zeus ejecuta `Decrypt()` para revertir la encriptación antes de restaurar permisos y atributos.

**Visualización:** La opción **5. Estado de carpeta** muestra si EFS está activo y el thumbprint del certificado utilizado.

**⚠️ Importante — Respaldo del certificado EFS:**
El certificado EFS está atado a tu usuario de Windows. Si perdés acceso a tu cuenta o reinstalás Windows sin respaldarlo, **los datos encriptados no se pueden recuperar**. La frase de recuperación BIP-39 de Zeus **no cubre** la encriptación EFS.

Para respaldar tu certificado EFS:
```powershell
certlm.msc              # Abrir administrador de certificados
→ Personal → Certificados → Buscar "Encrypting File System"
→ Botón derecho → Exportar → Sí, exportar la clave privada
```

---

## 6. Administración del Sistema

### Opción 8 — Ver logs de actividad

Muestra las últimas 20 entradas del log de actividad. Cada entrada incluye:

```
[2026-04-28 14:30:00] Archivo encriptado: documento.pdf | CHAIN:a1b2c3d4...
```

El `CHAIN` es el hash SHA-256 de la entrada actual encadenada con la anterior. Esto permite detectar si alguien modificó o eliminó entradas del log.

### Opción 9 — Estado del sistema

Muestra información de diagnóstico:

- Computadora, usuario, fecha, ID de sesión
- Versión de PowerShell
- Privilegios de administrador
- Estado de autenticación (configurada / no configurada)
- Estado de logs (entradas, tamaño)
- Carpetas registradas con su estado

### Opción 10 — Mantenimiento de logs

- Si el log excede el tamaño máximo configurado, ofrece truncarlo a las últimas 50 entradas (con backup)
- Opción de limpieza total con backup previo

### Opción 11 — Exportar reporte de auditoría

Genera dos archivos en el directorio del proyecto:

- **CSV** (`audit_<timestamp>.csv`): cada entrada con su hash de verificación
- **HTML** (`audit_<timestamp>.html`): tabla estilizada con hash chain y sección de verificación final

El HTML incluye:
- Navegación visual de todas las entradas
- Hash individual por entrada
- Hash final de la cadena para verificación global
- Útil para presentar evidencia en contextos de auditoría

---

## 7. Seguridad

### PBKDF2-SHA256 (hash de contraseñas)

| Parámetro | Valor |
|---|---|
| Algoritmo | PBKDF2-SHA256 |
| Salt | 32 bytes aleatorios por contraseña |
| Iteraciones | 100,000 (configurable) |
| Formato almacenado | `PBKDF2$SHA256$100000$<salt>$<hash>` |
| Comparación | Tiempo constante (previene timing attacks) |

La contraseña maestra **nunca** se almacena en texto plano. El archivo `auth.hash` contiene solo el hash derivado con PBKDF2.

### AES-256-CBC + HMAC-SHA256

| Capa | Propósito |
|---|---|
| AES-256-CBC | Cifrado del contenido |
| PKCS7 | Padding del bloque |
| HMAC-SHA256 | Verificación de integridad (autenticación) |
| PBKDF2 | Derivación de claves desde la contraseña |

Se derivan **dos claves independientes**: una para encriptar y otra para el HMAC. Esto previene ataques de padding oracle.

### Hash chain en logs

Cada entrada del log incluye el hash SHA-256 de sí misma más el hash de la entrada anterior:

```
[ENTRADA_1] contenido | CHAIN:HASH1
[ENTRADA_2] contenido | CHAIN:SHA256(HASH1 + entrada2)
```

Si alguien modifica una entrada, el hash de todas las entradas siguientes se rompe, haciendo la manipulación detectable.

### Verificación de integridad de scripts

Al iniciar, Zeus calcula SHA-256 de:
- `Private/CryptoUtils.ps1`
- `zeus_core.ps1`
- `zeus_config.json`

Los compara contra el último registro en `%APPDATA%\Zeus\integrity.sha256`. Si algún archivo fue modificado, se muestra una alerta roja y se registra en el log.

**Para registrar/actualizar los hashes:**
```powershell
.\verify_integrity.ps1 -Action register
.\verify_integrity.ps1 -Action refresh   # equivalente
```

### Restricción por usuario

Podés limitar qué usuario de Windows puede ejecutar Zeus. En `zeus_config.json`:

```json
"authorized_user": "sirius"
```

Si el `%USERNAME%` no coincide, Zeus muestra un mensaje de acceso denegado y termina.

### Detección de entorno hostil

Al iniciar, Zeus detecta:
- Máquinas virtuales (VirtualBox, VMware, Hyper-V, QEMU, KVM)
- Posibles debuggers adjuntos

Muestra advertencias pero continúa ejecutándose en modo monitoreo.

### Limpieza de memoria

- Las contraseñas se manejan como `SecureString` y se limpian con `ZeroFreeBSTR`
- Se fuerza `[GC]::Collect()` después de operaciones sensibles
- `Close-Zeus` ejecuta limpieza de archivos temporales al salir
- Sin exposición por `CommandLine` (todo via stdin)

---

## 8. Configuración

### zeus_config.json

Archivo central de configuración en la raíz del proyecto:

```json
{
  "version": "5.0",
  "security": {
    "max_login_attempts": 5,
    "lockout_duration_seconds": 300,
    "pbkdf2_iterations": 100000,
    "log_max_size_bytes": 1048576,
    "log_retention_days": 90,
    "execution_policy": "Bypass",
    "authorized_user": ""
  },
  "paths": {
    "hash_file": "%APPDATA%\\Zeus\\auth.hash",
    "log_file": "%APPDATA%\\Zeus\\Logs\\activity.log",
    "integrity_file": "%APPDATA%\\Zeus\\integrity.sha256",
    "recovery_key_file": "%APPDATA%\\Zeus\\recovery.key"
  },
  "folder": {
    "name": "Global",
    "tag": "Info"
  },
  "features": {
    "efs_enabled": false
  },
  "recovery": {
    "enabled": true,
    "word_count": 24,
    "language": "en"
  }
}
```

| Campo | Descripción | Default |
|---|---|---|
| `security.max_login_attempts` | Intentos antes del bloqueo | 5 |
| `security.lockout_duration_seconds` | Duración del bloqueo | 300 (5 min) |
| `security.pbkdf2_iterations` | Iteraciones PBKDF2 | 100000 |
| `security.log_max_size_bytes` | Tamaño máximo del log | 1048576 (1 MB) |
| `security.log_retention_days` | Días de retención | 90 |
| `security.authorized_user` | Usuario permitido (vacío = todos) | "" |
| `features.efs_enabled` | Habilitar encriptación EFS en carpetas protegidas | false |
| `recovery.enabled` | Habilitar recuperación BIP-39 | true |

### folders_registry.json

Registro de carpetas protegidas:

```json
{
  "version": 1,
  "folders": [
    {
      "id": "a1b2c3d4",
      "name": "Global",
      "tag": "Info",
      "path": "%APPDATA%\\Global",
      "state": "unlocked",
      "created_at": "2026-04-28T12:00:00",
      "locked_at": null,
      "permissions_backup": null
    }
  ]
}
```

### Archivos en %APPDATA%\Zeus\

| Archivo | Propósito |
|---|---|
| `auth.hash` | Hash PBKDF2 de la contraseña maestra |
| `recovery.key` | Hash SHA-256 de la frase de recuperación |
| `Logs\activity.log` | Log de actividad con hash chain |
| `integrity.sha256` | Registro de hashes de integridad |

---

## 9. Troubleshooting

### "No se reconoce como comando interno o externo"

```powershell
# Ejecutar directamente con PowerShell
powershell -ExecutionPolicy Bypass -File ".\zeus_core.ps1"
```

Asegurate de estar en el directorio correcto donde extrajiste Zeus.

### Error de integridad al iniciar

```
[!] ADVERTENCIA DE INTEGRIDAD:
    Los archivos del sistema han sido modificados.
```

**Causa:** Cambiaste alguno de los scripts (CryptoUtils.ps1, zeus_core.ps1, zeus_config.json).

**Solución:** Registrá los nuevos hashes:
```powershell
.\verify_integrity.ps1 -Action refresh
```

### "HMAC verification failed — file corrupted or tampered"

**Causa:** El archivo `.aes` fue modificado después de encriptarse, o la contraseña es incorrecta.

**Solución:** Si modificaste el archivo intencionalmente, no se puede desencriptar. Usá una copia de respaldo del archivo original encriptado.

**Importante:** Esto es una **característica de seguridad**, no un error. El HMAC protege contra manipulación.

### Lockout — cómo esperar

Si llegaste al máximo de intentos:
- Esperá 5 minutos (por defecto) hasta que el contador se reseteé
- O usá la opción `[R]ecuperar` si configuraste la frase BIP-39

### PowerShell ExecutionPolicy

Si ves este error:
```
File zeus_core.ps1 cannot be loaded because running scripts is disabled on this system.
```

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

O usá el launcher batch que ya incluye `-ExecutionPolicy Bypass`.

### "Acceso denegado" al bloquear carpeta

ICACLS requiere privilegios de administrador. Ejecutá Zeus como Administrador.

### El log no muestra entradas

El log se crea automáticamente en `%APPDATA%\Zeus\Logs\activity.log`. Si no hay entradas, puede que no se haya realizado ninguna operación aún, o que la carpeta no tenga permisos de escritura.

---

## 10. Preguntas Frecuentes

### ¿Puedo usar la misma contraseña para encriptar archivos y para el login?

Sí, pero no es necesario. Zeus no valida que la contraseña de encriptación sea la misma que la maestra. Cada operación de encriptar/desencriptar pide su propia contraseña.

### ¿Qué pasa si pierdo la contraseña maestra?

Si configuraste la frase de recuperación BIP-39 durante el setup:
1. En la pantalla de login, usá `[R]ecuperar`
2. Ingresá tu frase de 24 palabras
3. Establecé una nueva contraseña

Si **también** perdiste la frase de recuperación, no hay forma de recuperar el acceso. Tampoco hay backdoor.

### ¿Puedo compartir archivos encriptados con alguien?

Sí. El archivo `.aes` se puede compartir por cualquier medio. La otra persona necesita Zeus (o cualquier herramienta compatible con el formato) y la contraseña que usaste para encriptar.

**Recomendación:** No compartas la contraseña por el mismo medio que el archivo.

### ¿Zeus es seguro?

Zeus usa algoritmos estándar de la industria:
- PBKDF2-SHA256 para hash de contraseñas (NIST recomendado)
- AES-256-CBC para encriptación (FIPS 197)
- HMAC-SHA256 para autenticación (FIPS 198)
- SHA-256 para integridad (FIPS 180-4)

El diseño sigue el principio de **defense in depth**: múltiples capas de seguridad que se refuerzan mutuamente.

### ¿Qué pasa si pierdo el certificado EFS?

Si habilitaste EFS (`features.efs_enabled: true`) y perdés el certificado EFS de Windows (por reinstalación del SO o cambio de usuario), las carpetas que encriptaste con EFS **no se pueden recuperar**. Ni Zeus ni la frase BIP-39 pueden desencriptarlas.

**Solución:** Antes de activar EFS, exportá el certificado:
1. Ejecutá `certlm.msc`
2. Personal → Certificados → Buscar "Encrypting File System"
3. Botón derecho → Exportar → Incluir clave privada
4. Guardalo en un lugar seguro (USB offline, gestor de contraseñas)

Sin el certificado respaldado, no uses EFS para datos críticos.

### ¿Zeus recolecta telemetría?

No. Zeus no tiene conexión a internet, no recolecta datos, no envía nada a ningún servidor. Todo corre localmente.

### ¿Puedo tener más de una carpeta protegida?

Sí. Usá la opción **6. Administrar carpetas** para agregar todas las que necesites. Cada carpeta tiene su propio respaldo de permisos y estado independiente.

### ¿Qué pasa si el archivo encriptado es muy grande?

Zeus advierte si el archivo supera los 100 MB. El proceso puede tomar varios minutos dependiendo del hardware, pero no hay límite máximo de tamaño teórico.

### ¿Cómo verifico que el log no fue manipulado?

Cada entrada tiene un hash `CHAIN` que depende de la entrada anterior. Para verificar:
1. Tomá el primer hash CHAIN del log
2. Calculá SHA-256 de `GENESIS|primera_entrada`
3. Verificá que coincida con el CHAIN de la primera entrada
4. Repetí para cada entrada siguiente
5. El hash final debería coincidir con el reporte de auditoría exportado

---

## 11. Changelog

### 5.0.2 (2026-04-29)

- Corrección: Banner Unicode — UTF-8 BOM + `[Console]::OutputEncoding` para box-drawing chars
- Corrección: `icacls` silent failure — verifica `$LASTEXITCODE` en folder lock/unlock
- Corrección: `icacls` unlock — si `/restore` falla, no borra el backup y cae a reset manual
- Corrección: `ConvertTo-SecureStringFromPlain` — función pure .NET sin dependencia de módulo
- Corrección: Class wrappers reemplazados por llamadas directas a funciones
- Corrección: Shorthand types reemplazados por fully qualified names en `CryptoUtils.ps1`
- Seguridad: icacls reporta error real en vez de `[OK]` cuando los permisos fallan
- Seguridad: Backup de ACLs ya no se elimina si `/restore` falla
- Tests: 30/30 tests Pester 5 pasando

### 5.0.1 (2026-04-28)

- Corrección: `Clear-TempFiles` ahora usa parámetro explícito `$config`
- Corrección: Compatibilidad con PowerShell 5.1 (JSON sin comentarios, tiempo constante manual)
- Corrección: Off-by-one en parseo de magic bytes ZEUS5
- Corrección: Búsqueda correcta de `bip39_wordlist.txt`
- Tests: 30/30 tests Pester 5 pasando

### 5.0.0 (2025)

- Migración completa de Batch a PowerShell
- PBKDF2-SHA256 con salt de 32 bytes
- Encriptación autenticada AES-256-CBC + HMAC-SHA256
- Lockout progresivo con backoff exponencial
- Hash chain en logs
- Verificación de integridad SHA-256 de scripts
- Clave de recuperación BIP-39 de 24 palabras
- Reporte de auditoría exportable (CSV + HTML)
- Soporte multi-carpeta
- Detección de entorno hostil
- Windows Event Log
- Restricción por usuario

### 4.0.0 (2025)

- Release inicial
- Arquitectura Batch + PowerShell
- Encriptación AES-256 básica
- Protección de carpetas con ATTRIB + ICACLS

---

*Documento generado para Zeus Security Utilities v5.0.2*
