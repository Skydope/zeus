$bytes = [System.IO.File]::ReadAllBytes("C:\Users\Sirius\Code\zeus\zeus_core.ps1")
Write-Host "zeus_core.ps1 first bytes:"
for ($i = 0; $i -lt 10 -and $i -lt $bytes.Length; $i++) {
    Write-Host ("0x{0:X2} " -f $bytes[$i]) -NoNewline
}
Write-Host ""

Write-Host ("Has BOM: {0}" -f ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF))
