# build.ps1
# Script para empaquetar Zeus Security en un único ejecutable usando PyInstaller

Write-Host "Iniciando proceso de build para Zeus Security (Python)..." -ForegroundColor Cyan

# Verifica si pyinstaller está instalado
if (-Not (Get-Command pyinstaller -ErrorAction SilentlyContinue)) {
    Write-Host "PyInstaller no encontrado. Instalando dependencias..." -ForegroundColor Yellow
    pip install -r requirements.txt
}

Write-Host "Limpiando compilaciones anteriores..." -ForegroundColor Gray
if (Test-Path "build") { Remove-Item -Recurse -Force "build" }
if (Test-Path "dist") { Remove-Item -Recurse -Force "dist" }
if (Test-Path "zeus.spec") { Remove-Item "zeus.spec" }

Write-Host "Compilando zeus.exe..." -ForegroundColor Green
# Compilar como único archivo
pyinstaller --onefile --name zeus --clean zeus.py

if ($LASTEXITCODE -eq 0) {
    Write-Host ""
    Write-Host "¡Build completado exitosamente!" -ForegroundColor Green
    Write-Host "El ejecutable se encuentra en: .\dist\zeus.exe" -ForegroundColor White
} else {
    Write-Host ""
    Write-Host "Error durante el build." -ForegroundColor Red
}
