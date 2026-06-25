$P = Split-Path $MyInvocation.MyCommand.Path -Parent
$Root = Join-Path $P ".." -Resolve

. (Join-Path $Root "Private\CryptoUtils.ps1")
. (Join-Path $Root "Private\Include.ps1")

Write-Host ("IsOutputRedirected: {0}" -f [Console]::IsOutputRedirected)
Write-Host ("Host.Name: {0}" -f $Host.Name)
Write-Host ("Host ISE: {0}" -f ($Host.Name -match 'Windows PowerShell ISE'))
try {
    $size = $Host.UI.RawUI.WindowSize
    Write-Host ("WindowSize: W={0} H={1}" -f $size.Width, $size.Height)
    Write-Host ("MinSize: {0}" -f ($size.Width -lt 60 -or $size.Height -lt 12))
} catch {
    Write-Host ("WindowSize ERROR: {0}" -f $_.Exception.Message)
}
