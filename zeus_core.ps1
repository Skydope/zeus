# Zeus v5.0 — zeus_core.ps1
# Standalone entry point (thin wrapper around Private/ functions)

param(
    [Parameter()]
    [string]$ConfigFile = "$PSScriptRoot\zeus_config.json"
)

. "$PSScriptRoot\Private\CryptoUtils.ps1"
. "$PSScriptRoot\Private\Include.ps1"

$config = Load-Config -Path $ConfigFile

Test-HostileEnvironment

Initialize-Zeus -Config $config -ConfigFile $ConfigFile

Test-AuthorizedUser -AuthorizedUser $config.security.authorized_user -LogFile $config.paths.log_file

if (Show-LoginScreen -MaxAttempts $config.security.max_login_attempts -LockoutSeconds $config.security.lockout_duration_seconds -HashFile $config.paths.hash_file -RecoveryFile $config.paths.recovery_key_file -Config $config) {
    Show-MainMenu -Config $config
}
