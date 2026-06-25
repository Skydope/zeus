$bytes = [System.IO.File]::ReadAllBytes("$PSScriptRoot\..\Private\TUI.ps1")
Write-Host "TUI.ps1 bytes:"
for ($i = 0; $i -lt 20 -and $i -lt $bytes.Length; $i++) {
    Write-Host ("0x{0:X2} " -f $bytes[$i]) -NoNewline
}
Write-Host ""

$bytes2 = [System.IO.File]::ReadAllBytes("$PSScriptRoot\..\Private\ConsoleUI.ps1")
Write-Host "ConsoleUI.ps1 bytes:"
for ($i = 0; $i -lt 20 -and $i -lt $bytes2.Length; $i++) {
    Write-Host ("0x{0:X2} " -f $bytes2[$i]) -NoNewline
}
Write-Host ""

$cmd = @"
. "$PSScriptRoot\..\Private\CryptoUtils.ps1"
. "$PSScriptRoot\..\Private\Include.ps1"
Write-Host "=== Functions ==="
Get-Command Show-TUILogin -ErrorAction SilentlyContinue | ForEach-Object { Write-Host ("Name: {0}" -f $_.Name) }
Get-Command Test-TUIAvailable -ErrorAction SilentlyContinue | ForEach-Object { Write-Host ("Name: {0}" -f $_.Name) }
Write-Host "=== Test ==="
$result = Test-TUIAvailable
Write-Host ("TUI available: {0}" -f $result)
"@
Invoke-Expression $cmd
