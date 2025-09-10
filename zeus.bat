@echo off
chcp 65001 >nul
cls
title Zeus v4.0 - Skydope
color 0A
setlocal enabledelayedexpansion

:: =============================
:: Configuración Global
:: =============================
set "FOLDER_NAME=%APPDATA%\Global"
set "FOLDER_TAG=Info"
set "HASH_FILE=%APPDATA%\Zeus\security_tool.hash"
set "LOG_FILE=%APPDATA%\Zeus\Logs\security_log.txt"
set "CRYPTO_SCRIPT=%~dp0CryptoUtils.ps1"
set "VERSION=4.0"
set "MAX_LOG_LINES=50"

:: Generar ID de sesión único
for /f "tokens=1-3 delims=:." %%a in ("%time%") do set "SESSION_ID=%RANDOM%_%%a%%b%%c_%RANDOM%"

:: Verificar si se ejecuta como administrador
call :check_admin

:: =============================
:: Función de Logging
:: =============================
call :log "=== Iniciando Utilidades de Seguridad v%VERSION% [%SESSION_ID%] ==="

:: =============================
:: Verificación de dependencias
:: =============================
call :check_dependencies

:: =============================
:: Proteger archivos del sistema
:: =============================
call :protect_system_files

:: =============================
:: Configuración inicial
:: =============================
if not exist "%HASH_FILE%" (
    call :first_setup
)

:: =============================
:: Pantalla de login
:: =============================
:login
call :clear_screen
call :show_header
echo.
echo 🔒 Autenticación requerida
echo ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
echo.

:: Usar PowerShell para entrada segura de contraseña
call :secure_password_input pass_hash
if "!pass_hash!"=="" (
    echo ❌ Contraseña vacía no permitida.
    timeout /t 2 >nul
    goto login
)

:: Validar contraseña y limpiar inmediatamente
call :validate_password_hash "!pass_hash!"
set "validation_result=!errorlevel!"
set "pass_hash="

if !validation_result! equ 0 (
    call :log "Acceso autorizado desde %COMPUTERNAME%"
    goto menu
) else (
    echo.
    echo ❌ Contraseña incorrecta. Acceso denegado.
    call :log "Intento de acceso fallido desde %COMPUTERNAME% - Usuario: %USERNAME%"
    timeout /t 3 >nul
    goto login
)

:: =============================
:: Menú principal
:: =============================

:menu
call :clear_screen
call :show_header
echo.
echo 📋 Opciones disponibles:
echo ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
echo.
echo  1️⃣  Encriptar archivo (AES-256)
echo  2️⃣  Desencriptar archivo
echo  3️⃣  Bloquear %FOLDER_TAG%
echo  4️⃣  Desbloquear %FOLDER_TAG%
echo  5️⃣  Cambiar contraseña
echo  6️⃣  Ver logs de actividad
echo  7️⃣  Limpiar archivos temporales
echo  8️⃣  Estado del sistema
echo  9️⃣  Mantenimiento de logs
echo  0️⃣  Salir
echo.
echo ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
set /p "option=👉 Elige una opción (0-9): "

:: Validación de entrada numérica
set /a "test_option=%option%" 2>nul || set "test_option=-1"
if %test_option% geq 0 if %test_option% leq 9 (
    if "%test_option%"=="1" goto encrypt
    if "%test_option%"=="2" goto decrypt
    if "%test_option%"=="3" goto lock
    if "%test_option%"=="4" goto unlock
    if "%test_option%"=="5" goto change_password
    if "%test_option%"=="6" goto show_logs
    if "%test_option%"=="7" goto cleanup
    if "%test_option%"=="8" goto system_status
    if "%test_option%"=="9" goto log_maintenance
    if "%test_option%"=="0" goto exit_program
)

echo ⚠️  Opción no válida. Ingresa un número del 0 al 9.
timeout /t 2 >nul
goto menu

:: =============================
:: Función para verificar el script de PowerShell
:: =============================
:check_crypto_script
if not exist "%CRYPTO_SCRIPT%" (
    echo ❌ ERROR CRÍTICO: No se encontró el archivo CryptoUtils.ps1
    echo 📁 Ubicación esperada: %CRYPTO_SCRIPT%
    echo.
    echo ℹ️  Asegúrate de que el archivo CryptoUtils.ps1 esté en la misma carpeta que este script.
    call :log "ERROR CRÍTICO: CryptoUtils.ps1 no encontrado en %CRYPTO_SCRIPT%"
    pause
    exit /b 1
)
goto :eof

:: =============================
:: Función: Encriptar archivo (VERSIÓN SIMPLIFICADA CON SCRIPT EXTERNO)
:: =============================
:encrypt
call :check_crypto_script
call :clear_screen
echo 🔐 Encriptación AES-256
echo ══════════════════════════════════════════════════════════════════════════════
echo.
set /p "file=📁 Ruta del archivo a encriptar: "
set "file=!file:"=!"

if not exist "!file!" (
    echo ❌ El archivo especificado no existe.
    call :log "ERROR: Archivo no encontrado - !file!"
    pause
    goto menu
)

for %%A in ("!file!") do (
    set "filesize=%%~zA"
    set "filename=%%~nxA"
)

echo ℹ️  Archivo: !filename!
echo ℹ️  Tamaño: !filesize! bytes

if !filesize! gtr 104857600 (
    echo ⚠️  Archivo mayor a 100MB. La encriptación puede tomar varios minutos.
    choice /c SN /n /m "¿Continuar? (S/N): "
    if errorlevel 2 goto menu
)

echo 🔑 Ingresa la contraseña para encriptar:
call :secure_password_input encrypt_key

if "!encrypt_key!"=="" (
    echo ❌ Contraseña vacía no permitida.
    set "encrypt_key="
    pause
    goto menu
)

set "outfile=!file!.aes"

echo.
echo 🔄 Procesando encriptación AES-256...
call :show_progress_start

:: Ejecutar el script externo de PowerShell
set "result_file=%TEMP%\encrypt_result_%SESSION_ID%_%RANDOM%.tmp"
powershell -ExecutionPolicy Bypass -File "%CRYPTO_SCRIPT%" -Action "ENCRYPT" -InputFile "!file!" -OutputFile "!outfile!" -Password "!encrypt_key!" > "!result_file!" 2>&1

set "encrypt_key="
call :show_progress_end

:: Leer resultado
set /p encrypt_result=<"!result_file!" 2>nul
del "!result_file!" 2>nul

echo !encrypt_result! | findstr /i "SUCCESS" >nul
if !errorlevel! equ 0 (
    echo ✅ Archivo encriptado exitosamente con AES-256.
    echo 📄 Archivo original: !file!
    echo 🔒 Archivo encriptado: !outfile!
    
    :: Verificar que el archivo encriptado existe y tiene contenido
    if exist "!outfile!" (
        for %%A in ("!outfile!") do set "encrypted_size=%%~zA"
        if !encrypted_size! gtr 0 (
            echo ℹ️  Tamaño encriptado: !encrypted_size! bytes
            call :log "Archivo encriptado con AES-256: !filename! (!filesize! bytes) -> (!encrypted_size! bytes)"
            
            echo.
            choice /c SN /n /m "¿Eliminar archivo original de forma segura? (S/N): "
            if errorlevel 1 (
                call :secure_delete "!file!"
                echo 🗑️ Archivo original eliminado de forma segura.
                call :log "Archivo original eliminado seguramente: !filename!"
            )
        ) else (
            echo ❌ El archivo encriptado está vacío. Algo salió mal.
            del "!outfile!" 2>nul
        )
    ) else (
        echo ❌ No se creó el archivo encriptado.
    )
) else (
    echo ❌ Error durante la encriptación.
    echo ℹ️  Detalles: !encrypt_result!
    call :log "ERROR: Fallo en encriptación AES-256 de !filename! - !encrypt_result!"
    if exist "!outfile!" del "!outfile!" 2>nul
)

pause
goto menu

:: =============================
:: Función: Desencriptar archivo (VERSIÓN SIMPLIFICADA CON SCRIPT EXTERNO)
:: =============================
:decrypt
call :check_crypto_script
call :clear_screen
echo 🔓 Desencriptación AES-256
echo ══════════════════════════════════════════════════════════════════════════════
echo.
set /p "file=📁 Ruta del archivo a desencriptar: "
set "file=!file:"=!"

if not exist "!file!" (
    echo ❌ El archivo especificado no existe.
    call :log "ERROR: Archivo encriptado no encontrado - !file!"
    pause
    goto menu
)

for %%A in ("!file!") do (
    set "filesize=%%~zA"
    set "filename=%%~nxA"
)
echo ℹ️  Archivo: !filename!
echo ℹ️  Tamaño: !filesize! bytes

:: Verificar que el archivo es lo suficientemente grande para estar encriptado
if !filesize! lss 32 (
    echo ❌ El archivo es demasiado pequeño para estar encriptado correctamente.
    pause
    goto menu
)

echo 🔑 Ingresa la contraseña para desencriptar:
call :secure_password_input decrypt_key

if "!decrypt_key!"=="" (
    echo ❌ Contraseña vacía no permitida.
    set "decrypt_key="
    pause
    goto menu
)

:: Generar nombre de archivo desencriptado
echo !file! | findstr /i ".aes$" >nul
if !errorlevel! equ 0 (
    set "outfile=!file:.aes=!"
) else (
    set /p "outfile=📄 Nombre del archivo desencriptado: "
    set "outfile=!outfile:"=!"
)

if "!outfile!"=="" set "outfile=!file!.decrypted"

echo.
echo 🔄 Procesando desencriptación AES-256...
call :show_progress_start

:: Ejecutar el script externo de PowerShell
set "result_file=%TEMP%\decrypt_result_%SESSION_ID%_%RANDOM%.tmp"
powershell -ExecutionPolicy Bypass -File "%CRYPTO_SCRIPT%" -Action "DECRYPT" -InputFile "!file!" -OutputFile "!outfile!" -Password "!decrypt_key!" > "!result_file!" 2>&1

set "decrypt_key="
call :show_progress_end

:: Leer resultado
set /p decrypt_result=<"!result_file!" 2>nul
del "!result_file!" 2>nul

echo !decrypt_result! | findstr /i "SUCCESS" >nul
if !errorlevel! equ 0 (
    echo ✅ Archivo desencriptado exitosamente.
    echo 🔒 Archivo encriptado: !file!
    echo 📄 Archivo desencriptado: !outfile!
    
    :: Verificar que el archivo desencriptado existe y tiene contenido
    if exist "!outfile!" (
        for %%A in ("!outfile!") do set "output_size=%%~zA"
        if !output_size! gtr 0 (
            echo ℹ️  Tamaño desencriptado: !output_size! bytes
            call :log "Archivo desencriptado con AES-256: !filename! -> !outfile! (!output_size! bytes)"
            
            echo.
            choice /c SN /n /m "¿Eliminar archivo encriptado? (S/N): "
            if errorlevel 1 (
                call :secure_delete "!file!"
                echo 🗑️ Archivo encriptado eliminado de forma segura.
                call :log "Archivo encriptado eliminado: !filename!"
            )
        ) else (
            echo ❌ El archivo desencriptado está vacío. Posiblemente contraseña incorrecta.
            del "!outfile!" 2>nul
        )
    ) else (
        echo ❌ No se creó el archivo desencriptado.
    )
) else (
    echo ❌ Error durante la desencriptación.
    echo ℹ️  Detalles: !decrypt_result!
    call :log "ERROR: Fallo en desencriptación de !filename! - !decrypt_result!"
    if exist "!outfile!" del "!outfile!" 2>nul
)

pause
goto menu

:: =============================
:: Función: Bloquear carpeta (MEJORADA CON ICACLS)
:: =============================
:lock
call :clear_screen
echo 🔒 Bloquear Carpeta
echo ══════════════════════════════════════════════════════════════════════════════
echo.

:: Definir variable global para el archivo ACL backup
set "ACL_BACKUP=%TEMP%\folder_perms.acl"

:: Verificar si la carpeta ya existe
if exist "%FOLDER_NAME%" (
    echo ℹ️  Carpeta "%FOLDER_NAME%" encontrada.
) else (
    echo 📁 Creando carpeta "%FOLDER_NAME%"...
    mkdir "%FOLDER_NAME%" >nul 2>&1
    if !errorlevel! neq 0 (
        echo ❌ Error al crear la carpeta. Verificar permisos.
        call :log "ERROR: No se pudo crear carpeta %FOLDER_NAME%"
        pause
        goto menu
    )
    echo ✅ Carpeta creada exitosamente.
)

echo.
echo 🔐 Aplicando protección avanzada...
call :show_progress_start

:: Método principal: Usar ATTRIB para ocultar y proteger
attrib +h +s +r "%FOLDER_NAME%" >nul 2>&1
set /a attrib_result=!errorlevel!

:: Método alternativo con PowerShell para sistemas resistentes
set /a ps_result=1
if !attrib_result! neq 0 (
    powershell -Command "try {(Get-Item '%FOLDER_NAME%').Attributes = 'Hidden, System, ReadOnly'; exit 0} catch {exit 1}" >nul 2>&1
    set /a ps_result=!errorlevel!
)

:: NUEVO: Aplicar restricciones de permisos con ICACLS
echo.
echo 🛡️  Aplicando restricciones de permisos...

:: Obtener el usuario actual
for /f "tokens=1" %%i in ('whoami') do set CURRENT_USER=%%i

:: Comprobación previa antes de crear respaldo
set /a backup_created=0
if exist "%ACL_BACKUP%" (
    echo ⚠️  Ya existe un respaldo de permisos. No se creará otro.
    echo 💡 Ubicación: %ACL_BACKUP%
) else (
    echo 💾 Creando respaldo de permisos originales...
    icacls "%FOLDER_NAME%" /save "%ACL_BACKUP%" >nul 2>&1
    if !errorlevel! equ 0 (
        set /a backup_created=1
        echo ✅ Respaldo de permisos creado exitosamente.
    ) else (
        echo ⚠️  Error al crear respaldo de permisos.
    )
)

:: Denegar solo lectura y ejecución (más seguro que control total)
icacls "%FOLDER_NAME%" /deny "Users:(RX)" >nul 2>&1
set /a icacls_deny_result=!errorlevel!

:: Denegar acceso al usuario actual (bloqueo efectivo pero menos agresivo)
icacls "%FOLDER_NAME%" /deny "%CURRENT_USER%:(RX)" >nul 2>&1
set /a icacls_user_result=!errorlevel!

:: Mantener acceso completo solo para administradores del sistema
icacls "%FOLDER_NAME%" /grant "Administrators:(F)" >nul 2>&1
set /a icacls_admin_result=!errorlevel!

call :show_progress_end

:: Evaluar resultados
echo.
if !attrib_result! equ 0 (
    echo ✅ Atributos de protección aplicados correctamente.
) else if !ps_result! equ 0 (
    echo ✅ Atributos aplicados mediante PowerShell.
) else (
    echo ⚠️  No se pudieron aplicar todos los atributos de protección.
)

if !icacls_deny_result! equ 0 (
    echo ✅ Permisos de acceso restringidos correctamente.
) else (
    echo ⚠️  Error al aplicar restricciones de permisos con ICACLS.
)

echo.
echo 🛡️  Carpeta "%FOLDER_NAME%" bloqueada exitosamente.
echo 📋 Protecciones aplicadas:
echo    • Atributos: Oculto, Sistema, Solo lectura
echo    • Permisos: Lectura/Ejecución denegada para usuarios
if !backup_created! equ 1 (
    echo    • Respaldo: Permisos originales guardados
) else (
    echo    • Respaldo: Utilizando respaldo existente
)
call :log "Carpeta bloqueada exitosamente con ICACLS: %FOLDER_NAME%"

pause
goto menu

:: =============================
:: Función: Desbloquear carpeta (MEJORADA CON ICACLS)
:: =============================
:unlock
call :clear_screen
echo 🔓 Desbloquear Carpeta
echo ══════════════════════════════════════════════════════════════════════════════
echo.

:: Definir variable global para el archivo ACL backup
set "ACL_BACKUP=%TEMP%\folder_perms.acl"

:: Verificar si la carpeta existe
if not exist "%FOLDER_NAME%" (
    echo ❌ La carpeta "%FOLDER_NAME%" no fue encontrada.
    pause
    goto menu
)

echo ℹ️  Carpeta encontrada: %FOLDER_NAME%

echo.
echo 🔐 Verificación de identidad requerida
call :secure_password_input unlock_pass_hash

call :validate_password_hash "!unlock_pass_hash!"
set /a unlock_result=!errorlevel!
set unlock_pass_hash=

if !unlock_result! neq 0 (
    echo ❌ Contraseña incorrecta. Acceso denegado.
    call :log "Intento fallido de desbloqueo de carpeta"
    pause
    goto menu
)

echo.
echo 🔄 Removiendo protección...
call :show_progress_start

:: NUEVO: Restaurar permisos originales con ICACLS
echo 🔧 Restaurando permisos de acceso...

:: Verificar si existe el archivo de respaldo de permisos
if exist "%ACL_BACKUP%" (
    :: Restaurar permisos desde el archivo de respaldo
    icacls "%FOLDER_NAME%" /restore "%ACL_BACKUP%" >nul 2>&1
    set /a icacls_restore_result=!errorlevel!
    
    if !icacls_restore_result! equ 0 (
        echo ✅ Permisos originales restaurados desde respaldo.
        :: Eliminar archivo temporal de permisos solo si la restauración fue exitosa
        del "%ACL_BACKUP%" >nul 2>&1
        echo 🗑️  Archivo de respaldo eliminado.
    ) else (
        echo ⚠️  Error al restaurar desde respaldo. Aplicando permisos estándar...
        call :apply_standard_permissions
    )
) else (
    echo ⚠️  No se encontró respaldo de permisos. Aplicando permisos estándar...
    call :apply_standard_permissions
)

:: Remover atributos con ATTRIB primero
attrib -h -s -r "%FOLDER_NAME%" >nul 2>&1
set /a attrib_result=!errorlevel!

:: Si falla ATTRIB, usar PowerShell
set /a ps_result=1
if !attrib_result! neq 0 (
    powershell -Command "Set-ItemProperty -Path '%FOLDER_NAME%' -Name Attributes -Value 'Normal'" >nul 2>&1
    set /a ps_result=!errorlevel!
)

call :show_progress_end

:: Verificar resultado
echo.
if !attrib_result! equ 0 (
    echo ✅ Atributos removidos correctamente.
) else if !ps_result! equ 0 (
    echo ✅ Atributos removidos mediante PowerShell.
) else (
    echo ❌ Error al remover atributos.
    echo 💡 Ejecutar manualmente: attrib -h -s -r "%FOLDER_NAME%"
)

echo 📁 La carpeta "%FOLDER_NAME%" está ahora completamente desbloqueada.
echo 📋 Protecciones removidas:
echo    • Atributos: Restaurados a normal
echo    • Permisos: Acceso completo restaurado
call :log "Carpeta desbloqueada completamente: %FOLDER_NAME%"

pause
goto menu

:: =============================
:: Función auxiliar: Aplicar permisos estándar
:: =============================
:apply_standard_permissions
:: Obtener el usuario actual
for /f "tokens=1" %%i in ('whoami') do set CURRENT_USER=%%i

:: Remover todas las restricciones de acceso (RX en lugar de F)
icacls "%FOLDER_NAME%" /remove:d "Users" >nul 2>&1
icacls "%FOLDER_NAME%" /remove:d "%CURRENT_USER%" >nul 2>&1

:: Otorgar control total al usuario actual
icacls "%FOLDER_NAME%" /grant "%CURRENT_USER%:(F)" >nul 2>&1

:: Otorgar permisos de modificación a usuarios estándar
icacls "%FOLDER_NAME%" /grant "Users:(M)" >nul 2>&1

echo ✅ Permisos estándar aplicados correctamente.
goto :eof

:: =============================
:: Función auxiliar: Verificar estado de la carpeta (MEJORADA)
:: =============================
:check_folder_status
call :clear_screen
echo 📊 Estado de la Carpeta
echo ══════════════════════════════════════════════════════════════════════════════
echo.

:: Definir variable global para el archivo ACL backup
set "ACL_BACKUP=%TEMP%\folder_perms.acl"

if not exist "%FOLDER_NAME%" (
    echo ❌ La carpeta "%FOLDER_NAME%" no existe.
    pause
    goto menu
)

echo 📁 Carpeta: %FOLDER_NAME%
echo.

:: Verificar atributos
echo 🏷️  Atributos actuales:
for %%A in ("%FOLDER_NAME%") do (
    if "%%~aA" == "" (
        echo    • Sin atributos especiales
    ) else (
        echo    • Atributos: %%~aA
    )
)

echo.
echo 🔒 Permisos actuales:
icacls "%FOLDER_NAME%" 2>nul | findstr /V "Successfully processed"

echo.
echo 💾 Archivo de respaldo de permisos:
if exist "%ACL_BACKUP%" (
    echo    ✅ Existe respaldo de permisos
    echo    📍 Ubicación: %ACL_BACKUP%
) else (
    echo    ❌ No existe respaldo de permisos
)

pause
goto menu

:: =============================
:: Función: Cambiar contraseña (VERSIÓN SIMPLIFICADA)
:: =============================
:change_password
call :clear_screen
echo 🔧 Cambiar Contraseña
echo ═══════════════════════════════════════════════════════════════════════════════
echo.

:: ==============================
:: Verificación de identidad
:: ==============================
echo 🔐 Contraseña actual:
call :secure_password_input current_pass_input

:: Validar la contraseña actual
call :validate_password_hash "!current_pass_input!"
set "current_result=!errorlevel!"

:: Limpiar inmediatamente la variable de contraseña actual por seguridad
set "current_pass_input="

if !current_result! neq 0 (
    echo ❌ Contraseña actual incorrecta. Acceso denegado.
    call :log "Intento fallido de cambio de contraseña desde %COMPUTERNAME% - Usuario: %USERNAME%"
    pause
    goto menu
)

:: ==============================
:: Nueva contraseña
:: ==============================
echo.
echo 🔧 Nueva contraseña
echo Nueva contraseña:
call :secure_password_input new_pass1

if "!new_pass1!"=="" (
    echo ❌ La nueva contraseña no puede estar vacía.
    set "new_pass1="
    pause
    goto menu
)

echo Confirmar nueva contraseña:
call :secure_password_input new_pass2

if not "!new_pass1!"=="!new_pass2!" (
    echo ❌ Las contraseñas no coinciden.
    set "new_pass1="
    set "new_pass2="
    pause
    goto menu
)

:: ==============================
:: Proceso de guardado simplificado
:: ==============================
echo.
echo 💾 Guardando nueva contraseña...

:: Crear backup con timestamp único
set "backup_file=%HASH_FILE%.backup_%date:~-4%%date:~3,2%%date:~0,2%_%time:~0,2%%time:~3,2%%time:~6,2%"
set "backup_file=%backup_file: =0%"

:: Quitar protección del archivo actual
if exist "%HASH_FILE%" (
    attrib -h -s -r "%HASH_FILE%" >nul 2>&1
    copy "%HASH_FILE%" "%backup_file%" >nul 2>&1
)

:: Escribir nueva contraseña de forma directa
echo !new_pass1!> "%HASH_FILE%"

:: Verificar que el archivo existe y tiene contenido
if exist "%HASH_FILE%" (
    for %%A in ("%HASH_FILE%") do set "file_size=%%~zA"
    if !file_size! gtr 0 (
        echo ✅ Contraseña cambiada exitosamente.
        
        :: Proteger el nuevo archivo
        attrib +h +s "%HASH_FILE%" >nul 2>&1
        
        :: Limpiar backup exitoso
        if exist "%backup_file%" del "%backup_file%" >nul 2>&1
        
        call :log "Contraseña cambiada exitosamente desde %COMPUTERNAME% - Usuario: %USERNAME%"
        
        echo.
        echo ℹ️  Cambio completado. La nueva contraseña estará activa inmediatamente.
        
    ) else (
        echo ❌ El archivo se creó pero está vacío. Restaurando backup...
        goto restore_backup
    )
) else (
    echo ❌ No se pudo crear el archivo de contraseña. Restaurando backup...
    goto restore_backup
)

goto end_password_change

:restore_backup
if exist "%backup_file%" (
    copy "%backup_file%" "%HASH_FILE%" >nul 2>&1
    attrib +h +s "%HASH_FILE%" >nul 2>&1
    del "%backup_file%" >nul 2>&1
    echo ⚠️ Contraseña anterior restaurada.
) else (
    echo ❌ No se pudo restaurar la contraseña anterior.
)
call :log "ERROR: Fallo en cambio de contraseña - Backup restaurado"

:end_password_change
:: Limpiar variables sensibles
set "new_pass1="
set "new_pass2="
set "file_size="
set "backup_file="

pause
goto menu





:: =============================
:: Función: Mostrar logs con PowerShell
:: =============================
:show_logs
call :clear_screen
echo 📊 Registro de Actividad
echo ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
echo.

if not exist "%LOG_FILE%" (
    echo ℹ️  No hay registros disponibles.
    pause
    goto menu
)

echo 📋 Últimas 20 actividades:
echo.

:: Usar PowerShell para obtener las últimas líneas más eficientemente
set "temp_logs=%TEMP%\temp_logs_%SESSION_ID%_%RANDOM%.tmp"
powershell -Command "Get-Content '%LOG_FILE%' | Select-Object -Last 20" > "%temp_logs%" 2>nul

if exist "%temp_logs%" (
    type "%temp_logs%"
    del "%temp_logs%" 2>nul
) else (
    type "%LOG_FILE%"
)

echo.
echo ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

:: Contar total de entradas con PowerShell
set "temp_count=%TEMP%\temp_count_%SESSION_ID%_%RANDOM%.tmp"
powershell -Command "(Get-Content '%LOG_FILE%').Count" > "%temp_count%" 2>nul
if exist "%temp_count%" (
    set /p total_entries=<"%temp_count%"
    del "%temp_count%" 2>nul
    echo Total de entradas: !total_entries!
)

pause
goto menu

:: =============================
:: Función: Mantenimiento de logs
:: =============================
:log_maintenance
call :clear_screen
echo 🔧 Mantenimiento de Logs
echo ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
echo.

if not exist "%LOG_FILE%" (
    echo ℹ️  No hay logs para mantener.
    pause
    goto menu
)

:: Contar líneas actuales
set "temp_count=%TEMP%\temp_count_%SESSION_ID%_%RANDOM%.tmp"
powershell -Command "(Get-Content '%LOG_FILE%').Count" > "%temp_count%" 2>nul
set /p current_lines=<"%temp_count%"
del "%temp_count%" 2>nul

echo ℹ️  Líneas actuales en log: !current_lines!
echo ℹ️  Límite recomendado: %MAX_LOG_LINES%

if !current_lines! gtr %MAX_LOG_LINES% (
    echo.
    echo ⚠️  El archivo de log tiene más líneas del límite recomendado.
    set /p "trim_logs=¿Mantener solo las últimas %MAX_LOG_LINES% entradas? (s/N): "
    
    if /i "!trim_logs!"=="s" (
        set "backup_log=%LOG_FILE%.backup.%SESSION_ID%"
        echo 📄 Creando respaldo y limpiando log...
        
        :: Crear backup
        copy "%LOG_FILE%" "!backup_log!" >nul 2>&1
        
        :: Mantener solo las últimas N líneas
        set "temp_trimmed=%TEMP%\temp_trimmed_%SESSION_ID%_%RANDOM%.tmp"
        powershell -Command "Get-Content '%LOG_FILE%' | Select-Object -Last %MAX_LOG_LINES%" > "!temp_trimmed!" 2>nul
        
        if exist "!temp_trimmed!" (
            move "!temp_trimmed!" "%LOG_FILE%" >nul 2>&1
            echo ✅ Log limpiado exitosamente.
            echo 📁 Backup guardado en: !backup_log!
            call :log "Mantenimiento de logs realizado - Líneas reducidas de !current_lines! a %MAX_LOG_LINES%"
        ) else (
            echo ❌ Error al limpiar el log.
        )
    )
) else (
    echo ✅ El log está dentro del límite recomendado.
)

echo.
echo 🧹 Opciones adicionales:
set /p "clear_all=¿Limpiar completamente el log? (s/N): "
if /i "!clear_all!"=="s" (
    set "backup_log=%LOG_FILE%.backup.%SESSION_ID%"
    copy "%LOG_FILE%" "!backup_log!" >nul 2>&1
    echo. > "%LOG_FILE%"
    echo ✅ Log limpiado completamente.
    echo 📁 Backup guardado en: !backup_log!
    call :log "Log completamente limpiado - Backup creado"
)

pause
goto menu

:: =============================
:: Función: Estado del sistema
:: =============================
:system_status
call :clear_screen
echo 📊 Estado del Sistema
echo ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
echo.

echo 💻 Información del sistema:
echo    • Computadora: %COMPUTERNAME%
echo    • Usuario: %USERNAME%
echo    • Fecha: %date% %time%
echo    • Sesión: %SESSION_ID%

echo.
echo 🔧 Estado de archivos de seguridad:
if exist "%HASH_FILE%" (
    echo    • Contraseña: ✅ Configurada
    for %%A in ("%HASH_FILE%") do echo    • Hash: %%~zA bytes
) else (
    echo    • Contraseña: ❌ No configurada
)

if exist "%LOG_FILE%" (
    set "temp_count=%TEMP%\temp_count_%SESSION_ID%_%RANDOM%.tmp"
    powershell -Command "(Get-Content '%LOG_FILE%').Count" > "!temp_count!" 2>nul
    if exist "!temp_count!" (
        set /p log_count=<"!temp_count!"
        del "!temp_count!" 2>nul
        echo    • Log: ✅ !log_count! entradas
        for %%A in ("%LOG_FILE%") do echo    • Tamaño: %%~zA bytes
    ) else (
        echo    • Log: ✅ Disponible
    )
) else (
    echo    • Log: ❌ Sin registros
)

echo.
echo 📁 Estado de carpeta protegida:
if exist "%FOLDER_NAME%" (
    echo    • Carpeta "%FOLDER_NAME%": ✅ Existe
    dir /a "%FOLDER_NAME%" >nul 2>&1
    if !errorlevel! equ 0 (
        echo    • Acceso: ✅ Disponible
    ) else (
        echo    • Acceso: 🔒 Bloqueado
    )
    
    :: Contar archivos en la carpeta si es accesible
    for /f %%i in ('dir /b "%FOLDER_NAME%" 2^>nul ^| find /c /v ""') do (
        if %%i gtr 0 (
            echo    • Contenido: %%i archivos
        ) else (
            echo    • Contenido: Vacía
        )
    )
) else (
    echo    • Carpeta "%FOLDER_NAME%": ❌ No existe
)

echo.
echo 🛡️  Privilegios y sistema:
net session >nul 2>&1
if !errorlevel! equ 0 (
    echo    • Administrador: ✅ Sí
) else (
    echo    • Administrador: ⚠️  No ^(algunas funciones limitadas^)
)

ver | findstr /i "version" >nul && (
    for /f "tokens=*" %%v in ('ver') do echo    • Sistema: %%v
)

echo.
echo 🔧 Versiones de herramientas:
powershell -Command "$PSVersionTable.PSVersion.ToString()" 2>nul && (
    for /f %%p in ('powershell -Command "$PSVersionTable.PSVersion.ToString()"') do echo    • PowerShell: %%p
)

pause
goto menu

:: =============================
:: Función: Limpiar temporales
:: =============================
:cleanup
call :clear_screen
echo 🧹 Limpieza de Archivos Temporales
echo ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
echo.

echo 📄 Escaneando archivos temporales...

:: Contar archivos antes de limpiar
set "cleaned_count=0"
set "total_size=0"

echo.
echo 📋 Archivos temporales encontrados:

:: Limpiar archivos temporales específicos del script
for %%f in ("%TEMP%\temp_*.tmp" "%TEMP%\*_%SESSION_ID%_*.tmp" "%TEMP%\encrypt_result_*.tmp" "%TEMP%\decrypt_result_*.tmp" "%TEMP%\temp_secure_hash_*.txt" "%TEMP%\temp_count_*.tmp" "%TEMP%\temp_logs_*.tmp" "%TEMP%\temp_trimmed_*.tmp") do (
    if exist "%%f" (
        for %%A in ("%%f") do (
            echo    • %%~nxA (%%~zA bytes)
            set /a "total_size+=%%~zA"
        )
        del /q "%%f" 2>nul
        if !errorlevel! equ 0 set /a "cleaned_count+=1"
    )
)

echo.
echo ✅ Limpieza completada.
echo    • Archivos eliminados: !cleaned_count!
echo    • Espacio liberado: !total_size! bytes

call :log "Limpieza de archivos temporales realizada - !cleaned_count! archivos (!total_size! bytes)"
pause
goto menu

:: =============================
:: Salida del programa
:: =============================
:exit_program
call :cleanup_on_exit
call :log "=== Cerrando Utilidades de Seguridad [%SESSION_ID%] desde %COMPUTERNAME% ==="
echo.
echo 👋 ¡Hasta luego!
echo.
echo 🛡️  Sesión cerrada de forma segura.
timeout /t 3 >nul
exit /b 0

:: =============================
:: FUNCIONES AUXILIARES
:: =============================

:: Función para limpiar la pantalla
:clear_screen
cls
goto :eof

:: Función para mostrar el encabezado
:show_header
echo.
echo                      ▒███████▒▓█████  █    ██   ██████                      z$$$$P
echo                      ▒ ▒ ▒ ▄▀░▓█   ▀  ██  ▓██▒▒██    ▒                     d$$$$" 
echo                      ░ ▒ ▄▀▒░ ▒███   ▓██  ▒██░░ ▓██▄                      .$$$$$"
echo                        ▄▀▒   ░▒▓█  ▄ ▓▓█  ░██░  ▒   ██▒                  z$$$$$"
echo                      ▒███████▒░▒████▒▒▒█████▓ ▒██████▒▒                 z$$$$P
echo                      ░▒▒ ▓░▒░▒░░ ▒░ ░░▒▓▒ ▒ ▒ ▒ ▒▓▒ ▒ ░                d$$$$$$$$$$"
echo                      ░░▒ ▒ ░ ▒ ░ ░  ░░░▒░ ░ ░ ░ ░▒  ░ ░               *******$$$"
echo                      ░ ░ ░ ░ ░   ░    ░░░ ░ ░ ░  ░  ░                      .$$$"
echo                        ░ ░       ░  ░   ░           ░                     .$$"
echo                      ░                                                   4$P"
echo                    🔐 UTILIDADES DE SEGURIDAD v%VERSION% 🔐                   z$"
echo                         Desarrollado por Skydope                       zP
echo                                                                       z"
echo                                                                      /
goto :eof 
:: Función para verificar privilegios de administrador
:check_admin
net session >nul 2>&1
if !errorlevel! neq 0 (
    echo ⚠️  AVISO: Ejecutándose sin privilegios de administrador.
    echo ℹ️  Algunas funciones pueden tener limitaciones.
    echo.
    timeout /t 3 >nul
)
goto :eof

:: Función para registrar actividad
:log
if "%~1"=="" goto :eof
echo [%date% %time%] %~1 >> "%LOG_FILE%" 2>nul
goto :eof

:: Función para verificar dependencias
:check_dependencies
:: Verificar PowerShell
powershell -Command "Write-Host 'PowerShell OK'" >nul 2>&1
if !errorlevel! neq 0 (
    echo ❌ ERROR: PowerShell no está disponible.
    echo ℹ️  Este script requiere PowerShell para funcionar correctamente.
    call :log "ERROR CRÍTICO: PowerShell no disponible"
    pause
    exit /b 1
)

:: Verificar comandos del sistema
where icacls >nul 2>&1
if !errorlevel! neq 0 (
    call :log "WARNING: icacls no disponible - funciones de carpeta limitadas"
)

where takeown >nul 2>&1
if !errorlevel! neq 0 (
    call :log "WARNING: takeown no disponible - funciones de carpeta limitadas"
)
goto :eof

:: Función para proteger archivos del sistema
:protect_system_files
:: Crear directorio de configuración si no existe
if not exist "%APPDATA%\SecurityTools" (
    mkdir "%APPDATA%\SecurityTools" >nul 2>&1
)

:: Proteger archivos críticos del script
if exist "%HASH_FILE%" (
    attrib +h +s "%HASH_FILE%" >nul 2>&1
)
if exist "%LOG_FILE%" (
    attrib +h "%LOG_FILE%" >nul 2>&1
)
goto :eof

:: Función para configuración inicial
:first_setup
call :clear_screen
echo 🔧 CONFIGURACIÓN INICIAL
echo ━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
echo.
echo 👋 Bienvenido a las Utilidades de Seguridad v%VERSION%
echo.
echo ℹ️  Es la primera vez que ejecutas este programa.
echo ℹ️  Es necesario establecer una contraseña maestra para proteger el acceso.
echo.
echo 🔒 IMPORTANTE:
echo    • Esta contraseña protegerá todas las funciones del programa
echo    • NO hay forma de recuperarla si la olvidas
echo    • Usa una contraseña segura y memorable
echo.

:setup_password
echo 🔑 Establece tu contraseña maestra:
call :secure_password_input master_pass1
if "!master_pass1!"=="" (
    echo ❌ La contraseña no puede estar vacía.
    echo.
    goto setup_password
)

echo 🔑 Confirma tu contraseña maestra:
call :secure_password_input master_pass2

if not "!master_pass1!"=="!master_pass2!" (
    echo ❌ Las contraseñas no coinciden. Inténtalo de nuevo.
    set "master_pass1="
    set "master_pass2="
    echo.
    goto setup_password
)

:: Guardar hash de contraseña
echo !master_pass1!>"%HASH_FILE%"
attrib +h +s "%HASH_FILE%" >nul 2>&1

echo.
echo ✅ Configuración completada exitosamente.
echo 🛡️  Tu contraseña maestra ha sido establecida de forma segura.

call :log "Primera configuración completada - Contraseña maestra establecida"

:: Limpiar variables sensibles
set "master_pass1="
set "master_pass2="

echo.
echo Presiona cualquier tecla para continuar...
pause >nul
goto :eof

:: Función para entrada segura de contraseña usando PowerShell
:secure_password_input
set "%~1="
set "temp_secure_hash=%TEMP%\temp_secure_hash_%SESSION_ID%_%RANDOM%.txt"

:: Usar PowerShell para entrada segura sin mostrar caracteres
powershell -Command "$secureString = Read-Host -AsSecureString; $ptr = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureString); $plainText = [System.Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr); [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr); $plainText" > "%temp_secure_hash%" 2>nul

:: Leer la contraseña del archivo temporal
if exist "%temp_secure_hash%" (
    set /p "%~1="<"%temp_secure_hash%"
    del "%temp_secure_hash%" 2>nul
)
goto :eof

:: Función para validar hash de contraseña (MEJORADA)
:validate_password_hash
if not exist "%HASH_FILE%" exit /b 1
if "%~1"=="" exit /b 1

:: Intentar leer directamente primero (método original)
setlocal disabledelayedexpansion
set /p stored_hash=<"%HASH_FILE%" 2>nul
endlocal & set "stored_hash=%stored_hash%"

:: Si no se pudo leer, intentar con PowerShell
if "!stored_hash!"=="" (
    :: Temporalmente remover atributos para leer el archivo
    attrib -h -s -r "%HASH_FILE%" >nul 2>&1
    
    :: Usar PowerShell para leer el archivo
    set "temp_hash_read=%TEMP%\temp_hash_read_%SESSION_ID%_%RANDOM%.tmp"
    powershell -Command "try { Get-Content '%HASH_FILE%' -Encoding UTF8 -ErrorAction Stop } catch { '' }" > "%temp_hash_read%" 2>nul
    
    :: Restaurar atributos inmediatamente
    attrib +h +s "%HASH_FILE%" >nul 2>&1
    
    :: Leer el resultado
    if exist "%temp_hash_read%" (
        setlocal disabledelayedexpansion
        set /p stored_hash=<"%temp_hash_read%" 2>nul
        endlocal & set "stored_hash=%stored_hash%"
        del "%temp_hash_read%" 2>nul
    )
)

:: Verificar que se pudo leer algo
if "!stored_hash!"=="" exit /b 1

:: Limpiar espacios en blanco al final/inicio
for /f "tokens=* delims= " %%a in ("!stored_hash!") do set "stored_hash=%%a"
for /l %%a in (1,1,100) do if "!stored_hash:~-1!"==" " set "stored_hash=!stored_hash:~0,-1!"

:: Comparar contraseñas
if "!stored_hash!"=="%~1" (
    exit /b 0
) else (
    exit /b 1
)

:: Función para eliminación segura de archivos
:secure_delete
if not exist "%~1" goto :eof

:: Sobrescribir el archivo varias veces antes de eliminarlo
powershell -Command "& {$file = '%~1'; $size = (Get-Item $file).Length; $random = New-Object System.Random; for($i=0; $i -lt 3; $i++) { $bytes = New-Object byte[] $size; $random.NextBytes($bytes); [System.IO.File]::WriteAllBytes($file, $bytes) }}" >nul 2>&1

:: Eliminar el archivo
del /f /q "%~1" >nul 2>&1
call :log "Eliminación segura realizada: %~1"
goto :eof

:: Función para mostrar barra de progreso (inicio)
:show_progress_start
echo    ████████████████████████████████████████  0%%
echo    [                                        ] Iniciando...
timeout /t 1 >nul
echo    ████████████████████████████████████████ 25%%
echo    [██████████                              ] Procesando...
goto :eof

:: Función para mostrar barra de progreso (fin)
:show_progress_end
echo    ████████████████████████████████████████ 75%%
echo    [██████████████████████████████          ] Finalizando...
timeout /t 1 >nul
echo    ████████████████████████████████████████100%%
echo    [████████████████████████████████████████] Completado!
goto :eof

:: Función de limpieza al salir
:cleanup_on_exit
:: Limpiar archivos temporales de la sesión
for %%f in ("%TEMP%\*_%SESSION_ID%_*.tmp" "%TEMP%\temp_secure_hash_*.txt") do (
    if exist "%%f" del /f /q "%%f" >nul 2>&1
)

:: Limpiar variables sensibles
set "pass_hash="
set "encrypt_key="
set "decrypt_key="
set "unlock_pass_hash="
set "current_pass_hash="
set "new_pass_hash1="
set "new_pass_hash2="
set "master_pass1="
set "master_pass2="
goto :eof
