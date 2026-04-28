@{
    ModuleVersion     = '5.0.0'
    GUID              = 'a1b2c3d4-e5f6-7890-abcd-ef1234567890'
    Author            = 'Skydope'
    CompanyName       = 'Skydope'
    Copyright         = '(c) 2025 Skydope. MIT license.'
    Description       = 'Zeus Security Utilities — File encryption, folder protection and audit logging for Windows'
    PowerShellVersion = '5.1'
    RootModule        = 'Zeus.psm1'
    FunctionsToExport = @(
        'Start-Zeus'
    )
    PrivateData = @{
        PSData = @{
            Tags       = @('Security', 'Encryption', 'AES256', 'Windows', 'Privacy')
            ProjectUri = 'https://github.com/Skydope/zeus'
            LicenseUri = 'https://github.com/Skydope/zeus/blob/main/LICENSE'
        }
    }
}
