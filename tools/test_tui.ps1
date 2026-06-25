$P = Split-Path $MyInvocation.MyCommand.Path -Parent
$Root = Join-Path $P ".." -Resolve

. (Join-Path $Root "Private\CryptoUtils.ps1")
. (Join-Path $Root "Private\Include.ps1")

$result = Test-TUIAvailable
Write-Host ("Result: {0}" -f $result)

$cmd = Get-Command Show-TUILogin -ErrorAction SilentlyContinue
if ($cmd) {
    Write-Host ("Show-TUILogin FOUND: {0}" -f $cmd.Name)
} else {
    Write-Host "Show-TUILogin NOT FOUND"
}
