function Start-Zeus {
    param(
        [string]$ConfigFile = "$PSScriptRoot\zeus_config.json"
    )

    $config = Load-Config -Path $ConfigFile

    Test-HostileEnvironment

    Initialize-Zeus -Config $config -ConfigFile $ConfigFile

    Test-AuthorizedUser -AuthorizedUser $config.security.authorized_user -LogFile $config.paths.log_file

    if (Show-LoginScreen -MaxAttempts $config.security.max_login_attempts -LockoutSeconds $config.security.lockout_duration_seconds -HashFile $config.paths.hash_file -RecoveryFile $config.paths.recovery_key_file -Config $config) {
        Show-MainMenu -Config $config
    }
}
