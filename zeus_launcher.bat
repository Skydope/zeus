@echo off
chcp 65001 >nul
set "SCRIPT_DIR=%~dp0"
set "CORE_SCRIPT=%SCRIPT_DIR%zeus_core.ps1"
set "CONFIG_FILE=%SCRIPT_DIR%zeus_config.json"
if not exist "%CORE_SCRIPT%" (
    echo Error: zeus_core.ps1 not found in %SCRIPT_DIR%
    pause
    exit /b 1
)
powershell -ExecutionPolicy Bypass -File "%CORE_SCRIPT%" -ConfigFile "%CONFIG_FILE%"
exit /b %errorlevel%