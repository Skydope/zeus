BeforeAll {
    $scriptRoot = Split-Path -Parent $PSScriptRoot
    . "$scriptRoot\CryptoUtils.ps1"
    . "$scriptRoot\zeus_core.ps1"
}

Describe 'Test-LoginAttempt' {
    It 'validates correct password via class wrapper' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            $securePass = ConvertTo-SecureString 'AuthTestPass' -AsPlainText -Force
            [CryptoUtils.PasswordHasher]::Save($securePass, $tempFile)
            $valid = Test-LoginAttempt -Password $securePass -HashFile $tempFile
            $valid | Should -Be $true
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'rejects incorrect password' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            $correct = ConvertTo-SecureString 'CorrectPass' -AsPlainText -Force
            [CryptoUtils.PasswordHasher]::Save($correct, $tempFile)
            $wrong = ConvertTo-SecureString 'WrongPass' -AsPlainText -Force
            $valid = Test-LoginAttempt -Password $wrong -HashFile $tempFile
            $valid | Should -Be $false
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Write-ActivityLog' {
    It 'creates a log file and writes entries' {
        $tempLog = [System.IO.Path]::GetTempFileName()
        try {
            Write-ActivityLog -Message 'Test entry 1' -LogFile $tempLog
            $content = Get-Content $tempLog
            $content.Count | Should -Be 1
            $content[0] | Should -Match 'Test entry 1'
            $content[0] | Should -Match 'CHAIN:'

            Write-ActivityLog -Message 'Test entry 2' -LogFile $tempLog
            $content = Get-Content $tempLog
            $content.Count | Should -Be 2
        } finally {
            Remove-Item $tempLog -Force -ErrorAction SilentlyContinue
        }
    }

    It 'chains hashes between entries' {
        $tempLog = [System.IO.Path]::GetTempFileName()
        try {
            Write-ActivityLog -Message 'First' -LogFile $tempLog
            Write-ActivityLog -Message 'Second' -LogFile $tempLog

            $entries = Get-Content $tempLog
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
        $resolved | Should -Match [regex]::Escape($env:APPDATA)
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
        $wordListPath = "$(Split-Path -Parent $PSScriptRoot)\bip39_wordlist.txt"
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
