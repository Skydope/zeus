BeforeAll {
    $scriptRoot = Split-Path -Parent $PSScriptRoot
    . "$scriptRoot\Private\CryptoUtils.ps1"
}

Describe 'Get-SecureRandomBytes' {
    It 'generates bytes of the requested length' {
        $bytes = Get-SecureRandomBytes -Length 32
        $bytes.Count | Should -Be 32
    }

    It 'generates different values on each call' {
        $a = Get-SecureRandomBytes -Length 16
        $b = Get-SecureRandomBytes -Length 16
        $combined = ($a + $b) | Select-Object -Unique
        $combined.Count | Should -BeGreaterThan 1
    }

    It 'rejects invalid lengths' {
        { Get-SecureRandomBytes -Length 0 } | Should -Throw
        { Get-SecureRandomBytes -Length 9999 } | Should -Throw
    }
}

Describe 'Save-PasswordHash / Test-PasswordHash' {
    It 'saves and validates a correct password' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            $securePass = ConvertTo-SecureString 'TestPassword123!' -AsPlainText -Force
            Save-PasswordHash -Password $securePass -HashFile $tempFile

            $content = Get-Content $tempFile -Raw
            $content | Should -Match '^PBKDF2\$SHA256\$100000\$'

            $valid = Test-PasswordHash -Password $securePass -HashFile $tempFile
            $valid | Should -Be $true
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'rejects an incorrect password' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            $securePass = ConvertTo-SecureString 'CorrectPassword' -AsPlainText -Force
            Save-PasswordHash -Password $securePass -HashFile $tempFile

            $wrongPass = ConvertTo-SecureString 'WrongPassword' -AsPlainText -Force
            $valid = Test-PasswordHash -Password $wrongPass -HashFile $tempFile
            $valid | Should -Be $false
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'returns false for non-existent hash file' {
        $securePass = ConvertTo-SecureString 'test' -AsPlainText -Force
        $valid = Test-PasswordHash -Password $securePass -HashFile 'Z:\nonexistent\hash'
        $valid | Should -Be $false
    }

    It 'uses custom iteration count' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            $securePass = ConvertTo-SecureString 'test' -AsPlainText -Force
            Save-PasswordHash -Password $securePass -HashFile $tempFile -Iterations 5000

            $content = Get-Content $tempFile -Raw
            $content | Should -Match 'PBKDF2\$SHA256\$5000\$'
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Encrypt-FileAuth / Decrypt-FileAuth' {
    It 'encrypts and decrypts a file round-trip' {
        $tempDir = [System.IO.Path]::GetTempPath()
        $originalFile = [System.IO.Path]::GetTempFileName()
        $encryptedFile = [System.IO.Path]::GetTempFileName()
        $decryptedFile = [System.IO.Path]::GetTempFileName()
        try {
            $plainText = 'Hello Zeus Security! AES-256 test content.'
            Set-Content -Path $originalFile -Value $plainText -NoNewline

            $securePass = ConvertTo-SecureString 'EncryptTestPass' -AsPlainText -Force
            Encrypt-FileAuth -InputFile $originalFile -OutputFile $encryptedFile -Password $securePass

            $encryptedBytes = [System.IO.File]::ReadAllBytes($encryptedFile)
            $magicStr = [System.Text.Encoding]::ASCII.GetString($encryptedBytes[0..4])
            $magicStr | Should -Be 'ZEUS5'
            $encryptedBytes.Length | Should -BeGreaterThan 86

            Decrypt-FileAuth -InputFile $encryptedFile -OutputFile $decryptedFile -Password $securePass

            $decryptedText = Get-Content $decryptedFile -Raw
            $decryptedText | Should -Be $plainText
        } finally {
            Remove-Item $originalFile -Force -ErrorAction SilentlyContinue
            Remove-Item $encryptedFile -Force -ErrorAction SilentlyContinue
            Remove-Item $decryptedFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'fails with wrong password' {
        $tempDir = [System.IO.Path]::GetTempPath()
        $originalFile = [System.IO.Path]::GetTempFileName()
        $encryptedFile = [System.IO.Path]::GetTempFileName()
        try {
            Set-Content -Path $originalFile -Value 'data' -NoNewline
            $correctPass = ConvertTo-SecureString 'CorrectPass' -AsPlainText -Force
            Encrypt-FileAuth -InputFile $originalFile -OutputFile $encryptedFile -Password $correctPass

            $wrongPass = ConvertTo-SecureString 'WrongPass' -AsPlainText -Force
            { Decrypt-FileAuth -InputFile $encryptedFile -OutputFile ([System.IO.Path]::GetTempFileName()) -Password $wrongPass } |
                Should -Throw '*HMAC verification failed*'
        } finally {
            Remove-Item $originalFile -Force -ErrorAction SilentlyContinue
            Remove-Item $encryptedFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'detects tampered file' {
        $tempDir = [System.IO.Path]::GetTempPath()
        $originalFile = [System.IO.Path]::GetTempFileName()
        $encryptedFile = [System.IO.Path]::GetTempFileName()
        try {
            Set-Content -Path $originalFile -Value 'data' -NoNewline
            $pass = ConvertTo-SecureString 'pass' -AsPlainText -Force
            Encrypt-FileAuth -InputFile $originalFile -OutputFile $encryptedFile -Password $pass

            $bytes = [System.IO.File]::ReadAllBytes($encryptedFile)
            $bytes[10] = ($bytes[10] + 1) -band 0xFF
            [System.IO.File]::WriteAllBytes($encryptedFile, $bytes)

            { Decrypt-FileAuth -InputFile $encryptedFile -OutputFile ([System.IO.Path]::GetTempFileName()) -Password $pass } |
                Should -Throw '*HMAC verification failed*'
        } finally {
            Remove-Item $originalFile -Force -ErrorAction SilentlyContinue
            Remove-Item $encryptedFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'rejects non-ZEUS5 format' {
        $fakeFile = [System.IO.Path]::GetTempFileName()
        try {
            $bytes = New-Object byte[] 100
            $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
            $rng.GetBytes($bytes)
            $bytes[0] = 0x41; $bytes[1] = 0x42; $bytes[2] = 0x43  # "ABC" not "ZEUS5"
            [System.IO.File]::WriteAllBytes($fakeFile, $bytes)

            $pass = ConvertTo-SecureString 'pass' -AsPlainText -Force
            { Decrypt-FileAuth -InputFile $fakeFile -OutputFile ([System.IO.Path]::GetTempFileName()) -Password $pass } |
                Should -Throw '*Invalid file format*'
        } finally {
            Remove-Item $fakeFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'rejects files too small to be ZEUS5' {
        $smallFile = [System.IO.Path]::GetTempFileName()
        try {
            Set-Content -Path $smallFile -Value 'ZEUS5' -NoNewline
            $pass = ConvertTo-SecureString 'pass' -AsPlainText -Force
            { Decrypt-FileAuth -InputFile $smallFile -OutputFile ([System.IO.Path]::GetTempFileName()) -Password $pass } |
                Should -Throw '*File too small*'
        } finally {
            Remove-Item $smallFile -Force -ErrorAction SilentlyContinue
        }
    }
}

Describe 'Remove-SecureFile' {
    It 'removes the file after shredding' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        Set-Content -Path $tempFile -Value 'sensitive data' -NoNewline
        $result = Remove-SecureFile -FilePath $tempFile
        $result | Should -Be $true
        Test-Path $tempFile | Should -Be $false
    }

    It 'returns false for non-existent file' {
        $result = Remove-SecureFile -FilePath 'Z:\nonexistent\file.tmp'
        $result | Should -Be $false
    }
}

Describe 'Get-FileHash256' {
    It 'computes SHA-256 correctly' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            Set-Content -Path $tempFile -Value 'test data' -NoNewline
            $expectedHash = [System.BitConverter]::ToString(
                [System.Security.Cryptography.SHA256]::Create().ComputeHash(
                    [System.Text.Encoding]::UTF8.GetBytes('test data')
                )
            ).Replace('-', '').ToLowerInvariant()

            $hash = Get-FileHash256 -FilePath $tempFile
            $hash | Should -Be $expectedHash
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'throws for non-existent file' {
        { Get-FileHash256 -FilePath 'Z:\nonexistent\file' } | Should -Throw
    }
}

Describe 'Class Wrappers' {
    It 'PasswordHasher::Save and PasswordValidator::Validate work' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        try {
            $securePass = ConvertTo-SecureString 'ClassTestPass' -AsPlainText -Force
            Save-PasswordHash -Password $securePass -HashFile $tempFile | Should -Be $true
            Test-PasswordHash -Password $securePass -HashFile $tempFile | Should -Be $true
        } finally {
            Remove-Item $tempFile -Force -ErrorAction SilentlyContinue
        }
    }

    It 'FileEncryptor and FileDecryptor round-trip' {
        $tempDir = [System.IO.Path]::GetTempPath()
        $src = [System.IO.Path]::GetTempFileName()
        $enc = [System.IO.Path]::GetTempFileName()
        $dec = [System.IO.Path]::GetTempFileName()
        try {
            Set-Content -Path $src -Value 'class wrapper test' -NoNewline
            $pass = ConvertTo-SecureString 'pass' -AsPlainText -Force
            Encrypt-FileAuth -InputFile $src -OutputFile $enc -Password $pass | Should -Be $true
            Decrypt-FileAuth -InputFile $enc -OutputFile $dec -Password $pass | Should -Be $true
            (Get-Content $dec -Raw) | Should -Be 'class wrapper test'
        } finally {
            Remove-Item $src, $enc, $dec -Force -ErrorAction SilentlyContinue
        }
    }

    It 'FileShredder deletes the file' {
        $tempFile = [System.IO.Path]::GetTempFileName()
        Set-Content -Path $tempFile -Value 'shred me' -NoNewline
        Remove-SecureFile -FilePath $tempFile | Should -Be $true
        Test-Path $tempFile | Should -Be $false
    }
}
