<div align="center">

# Zeus Security Utilities (Python Edition)

> Cifrado de archivos, protección de carpetas y logging forense multiplataforma.

</div>

---

## Descripción General

Zeus es una herramienta de seguridad que combina **cifrado autenticado AES-256**, **protección de carpetas** y **logging forense** con cadena de hash para detectar manipulación. Está pensada para usuarios técnicos que necesitan proteger archivos sensibles en sus propios equipos sin depender de servicios en la nube.

Esta versión ha sido completamente migrada a **Python**, lo que permite ejecutarla tanto en Windows como en Linux y macOS. Además, incorpora una TUI (Interfaz de Terminal Interactiva) moderna y soporte para comandos directos (CLI).

---

## Características

- 🔒 **Cifrado autenticado** — AES-256-CBC + HMAC-SHA256 con derivación PBKDF2 (100k iteraciones).
- 🛡️ **Protección de carpetas** — Multiplataforma (ATTRIB+ICACLS en Windows, chmod en POSIX).
- 📋 **Logging forense** — Hash chain SHA-256 por entrada para detectar manipulación.
- 🚫 **Lockout progresivo** — Backoff exponencial (`2^intentos`) para prevenir fuerza bruta.
- 🧰 **CLI + TUI** — Úsalo de forma interactiva o intégralo en tus propios scripts.

---

## Comenzando

### Prerrequisitos

- Python 3.10+

### Instalación

```bash
git clone https://github.com/Skydope/zeus.git
cd zeus
git checkout migration-python
pip install -r requirements.txt
```

---

## Uso

### Modo Interactivo (TUI)

```bash
python zeus.py interactive
```

En la primera ejecución, se te pedirá establecer una contraseña maestra.

### Modo Comandos (CLI)

Puedes encriptar y desencriptar archivos rápidamente sin abrir el menú:

```bash
# Encriptar un archivo
python zeus.py encrypt -f mi_archivo.pdf

# Desencriptar un archivo
python zeus.py decrypt -f mi_archivo.pdf.aes
```

---

## Empaquetado (Binarios Independientes)

Puedes compilar Zeus en un archivo ejecutable `.exe` (o binario en POSIX) que no requiere que Python esté instalado en la máquina de destino.

**En Windows:**
```powershell
.\build.ps1
# El ejecutable se creará en dist/zeus.exe
```

---

## Tests

El proyecto cuenta con una suite de pruebas automatizadas con **Pytest** para verificar la integridad criptográfica:

```bash
pytest tests/
```

---

## Licencia

Distribuido bajo la Licencia MIT.
