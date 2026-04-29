BeforeAll {
    $scriptRoot = Split-Path -Parent $PSScriptRoot
    . "$scriptRoot\Private\CryptoUtils.ps1"
    . "$scriptRoot\Private\Include.ps1"
}

Describe 'Test-LoginAttempt' {
    It 'validates correct password via class wrapper' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            $securePass = ConvertTo-SecureStringFromPlain 'AuthTestPass'
            Save-PasswordHash -Password $securePass -HashFile $tempFile
            $valid = Test-LoginAttempt -Password $securePass -HashFile $tempFile
            $valid | Should -Be $true
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'rejects incorrect password' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            $correct = ConvertTo-SecureStringFromPlain 'CorrectPass'
            Save-PasswordHash -Password $correct -HashFile $tempFile
            $wrong = ConvertTo-SecureStringFromPlain 'WrongPass'
            $valid = Test-LoginAttempt -Password $wrong -HashFile $tempFile
            $valid | Should -Be $false
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Write-ActivityLog' {
    It 'creates a log file and writes entries' {
        $tempLog = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), [System.IO.Path]::GetRandomFileName())
        try {
            Write-ActivityLog -Message 'Test entry 1' -LogFile $tempLog
            $content = @(Get-Content $tempLog)
            $content.Count | Should -Be 1
            $content[0] | Should -Match 'Test entry 1'
            $content[0] | Should -Match 'CHAIN:'

            Write-ActivityLog -Message 'Test entry 2' -LogFile $tempLog
            $content = @(Get-Content $tempLog)
            $content.Count | Should -Be 2
        } finally {
            Remove-Item $tempLog -Force -ErrorAction SilentlyContinue
        }
    }

    It 'chains hashes between entries' {
        $tempLog = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), [System.IO.Path]::GetRandomFileName())
        try {
            Write-ActivityLog -Message 'First' -LogFile $tempLog
            Write-ActivityLog -Message 'Second' -LogFile $tempLog

            $entries = @(Get-Content $tempLog)
            $entries.Count | Should -Be 2

            $firstHash = if ($entries[0] -match 'CHAIN:([a-f0-9]+)') { $Matches[1] } else { $null }
            $firstHash | Should -Not -BeNullOrEmpty

            $secondHash = if ($entries[1] -match 'CHAIN:([a-f0-9]+)') { $Matches[1] } else { $null }
            $secondHash | Should -Not -BeNullOrEmpty

            $firstHash | Should -Not -Be $secondHash
        } finally {
            Remove-Item $tempLog -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Resolve-PathVariables' {
    It 'expands %APPDATA% correctly' {
        $resolved = Resolve-PathVariables -Path '%APPDATA%\Zeus\test'
        $resolved | Should -BeExactly "$env:APPDATA\Zeus\test"
    }

    It 'expands %USERNAME% correctly' {
        $resolved = Resolve-PathVariables -Path '%USERNAME%\docs'
        $resolved | Should -BeExactly "$env:USERNAME\docs"
    }

    It 'returns unchanged path if no variables' {
        $resolved = Resolve-PathVariables -Path 'C:\Users\test\file.txt'
        $resolved | Should -BeExactly 'C:\Users\test\file.txt'
    }
}

Describe 'Test-RecoveryKey' {
    It 'returns true for a valid recovery phrase' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            $result = New-RecoveryKey -OutputFile $tempFile
            $result.success | Should -Be $true
            $result.key | Should -Not -BeNullOrEmpty

            $valid = Test-RecoveryKey -RecoveryFile $tempFile -Phrase $result.key
            $valid | Should -Be $true
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'returns false for an invalid phrase' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            $result = New-RecoveryKey -OutputFile $tempFile
            $result.success | Should -Be $true

            $valid = Test-RecoveryKey -RecoveryFile $tempFile -Phrase 'fake invalid phrase'
            $valid | Should -Be $false
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'returns false for missing recovery file' {
        $valid = Test-RecoveryKey -RecoveryFile 'Z:\nonexistent\recovery.key' -Phrase 'anything'
        $valid | Should -Be $false
    }

    It 'generates BIP-39 words when wordlist exists' {
        $rootDir = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
        $wordListPath = "$rootDir\bip39_wordlist.txt"
        if (Test-Path $wordListPath) {
            $tempFile = [System.IO.Path]::GetTempFileName()
            try {
                $result = New-RecoveryKey -OutputFile $tempFile
                $result.success | Should -Be $true
                $words = $result.key -split ' '
                $words.Count | Should -Be 24

                $wordList = Get-Content $wordListPath
                foreach ($word in $words) {
                    $wordList -contains $word | Should -Be $true
                }
            } finally {
                Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Describe 'Test-EFSCapability' {
    It 'returns a boolean value' {
        $tempDir = [System.IO.Path]::GetTempPath()
        $result = Test-EFSCapability -FolderPath $tempDir
        $result -is [bool] | Should -Be $true
    }
}

Describe 'Get-EFSCertInfo' {
    It 'returns a hashtable or null' {
        $info = Get-EFSCertInfo
        if ($info) {
            $info.Keys -contains 'Thumbprint' | Should -Be $true
            $info.Keys -contains 'Subject' | Should -Be $true
            $info.Keys -contains 'NotAfter' | Should -Be $true
        } else {
            $info | Should -Be $null
        }
    }
}

Describe 'EFS integration in folder protection functions' {
    It 'EFS functions exist and are callable' {
        { Test-EFSCapability -FolderPath $env:TEMP } | Should -Not -Throw
        { Get-EFSCertInfo } | Should -Not -Throw
    }

    It 'Update-FolderState can be called without EfsCertHash' {
        { Update-FolderState -FolderId 'nonexistent' -State 'locked' -Tag 'Test' } | Should -Not -Throw
    }
}
