BeforeAll {
    $scriptRoot = Split-Path -Parent $PSScriptRoot
    . "$scriptRoot\Private\CryptoUtils.ps1"
    . "$scriptRoot\Private\Include.ps1"

    Mock Write-Host { }
    Mock Write-ActivityLog { }
    Mock Start-Sleep { }

    $script:testRegPath = Join-Path $env:TEMP "zeus_test_reg_$(Get-Random).json"

    $script:origRegPath = $FOLDER_REGISTRY_PATH
    $FOLDER_REGISTRY_PATH = $script:testRegPath

    $script:isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

AfterAll {
    $FOLDER_REGISTRY_PATH = $script:origRegPath
    Remove-Item $script:testRegPath -Force -ErrorAction SilentlyContinue
}

# ─── Registry Functions ─────────────────────────────────────────────

Describe 'Load-FolderRegistry' {
    AfterEach {
        Remove-Item $script:testRegPath -Force -ErrorAction SilentlyContinue
    }

    It 'returns empty schema when file does not exist' {
        $reg = Load-FolderRegistry
        $reg.version | Should -Be 1
        $reg.folders.Count | Should -Be 0
    }

    It 'returns data from valid JSON file' {
        $data = @{ version = 1; folders = @(@{ id = 'test1'; name = 'TestFolder'; state = 'unlocked'; tag = 'Info' }) }
        $data | ConvertTo-Json -Depth 5 | Set-Content $script:testRegPath
        $reg = Load-FolderRegistry
        $reg.folders.Count | Should -Be 1
        $reg.folders[0].id | Should -Be 'test1'
        $reg.folders[0].state | Should -Be 'unlocked'
    }

    It 'handles file with multiple folders' {
        $data = @{ version = 1; folders = @(
            @{ id = 'a'; name = 'Docs'; state = 'locked' }
            @{ id = 'b'; name = 'Backup'; state = 'unlocked' }
        )}
        $data | ConvertTo-Json -Depth 5 | Set-Content $script:testRegPath
        $reg = Load-FolderRegistry
        $reg.folders.Count | Should -Be 2
    }
}

Describe 'Save-FolderRegistry' {
    AfterEach {
        Remove-Item $script:testRegPath -Force -ErrorAction SilentlyContinue
    }

    It 'writes a file that Load-FolderRegistry can read back' {
        $inputReg = @{ version = 1; folders = @(@{ id = 'save1'; name = 'Saved'; state = 'locked' }) }
        $inputPsObj = $inputReg | ConvertTo-Json -Depth 5 | ConvertFrom-Json
        Save-FolderRegistry -Registry $inputPsObj
        $readBack = Load-FolderRegistry
        $readBack.folders[0].id | Should -Be 'save1'
        $readBack.folders[0].state | Should -Be 'locked'
    }

    It 'preserves folder order' {
        $names = @('Z', 'A', 'M')
        $folders = $names | ForEach-Object { @{ id = $_; name = $_; state = 'unlocked' } }
        $inputReg = @{ version = 1; folders = $folders }
        $inputPsObj = $inputReg | ConvertTo-Json -Depth 5 | ConvertFrom-Json
        Save-FolderRegistry -Registry $inputPsObj
        $readBack = Load-FolderRegistry
        $readBack.folders[0].name | Should -Be 'Z'
        $readBack.folders[1].name | Should -Be 'A'
        $readBack.folders[2].name | Should -Be 'M'
    }
}

# ─── Update-FolderState ─────────────────────────────────────────────

Describe 'Update-FolderState' {
    BeforeEach {
        $init = @{ version = 1; folders = @(
            @{ id = 'f1'; name = 'Folder1'; state = 'unlocked'; locked_at = $null; efs_cert_hash = $null }
        )}
        $init | ConvertTo-Json -Depth 5 | Set-Content $script:testRegPath
    }

    AfterEach {
        Remove-Item $script:testRegPath -Force -ErrorAction SilentlyContinue
    }

    It 'sets state to locked with timestamp' {
        Update-FolderState -FolderId 'f1' -State 'locked' -Tag 'Test'
        $reg = Load-FolderRegistry
        $reg.folders[0].state | Should -Be 'locked'
        $reg.folders[0].locked_at | Should -Not -BeNullOrEmpty
    }

    It 'clears locked_at on unlock' {
        Update-FolderState -FolderId 'f1' -State 'locked' -Tag 'Test'
        Update-FolderState -FolderId 'f1' -State 'unlocked'
        $reg = Load-FolderRegistry
        $reg.folders[0].state | Should -Be 'unlocked'
        $reg.folders[0].locked_at | Should -Be $null
    }

    It 'stores efs_cert_hash when provided' {
        Update-FolderState -FolderId 'f1' -State 'locked' -Tag 'Test' -EfsCertHash 'ABC123DEF'
        $reg = Load-FolderRegistry
        $reg.folders[0].efs_cert_hash | Should -Be 'ABC123DEF'
    }

    It 'clears efs_cert_hash when not provided on subsequent call' {
        Update-FolderState -FolderId 'f1' -State 'locked' -Tag 'Test' -EfsCertHash 'ABC123'
        Update-FolderState -FolderId 'f1' -State 'locked' -Tag 'Test'
        $reg = Load-FolderRegistry
        $reg.folders[0].efs_cert_hash | Should -Be $null
    }

    It 'does nothing for nonexistent FolderId' {
        { Update-FolderState -FolderId 'nonexistent' -State 'locked' -Tag 'Test' } | Should -Not -Throw
        $reg = Load-FolderRegistry
        $reg.folders.Count | Should -Be 1
        $reg.folders[0].state | Should -Be 'unlocked'
    }

    It 'accepts $Tag parameter' {
        { Update-FolderState -FolderId 'f1' -State 'locked' -Tag 'CustomTag' } | Should -Not -Throw
    }
}

# ─── Invoke-ApplyFolderProtection — attrib layer ──────────────────────

Describe 'Invoke-ApplyFolderProtection (attrib)' {
    BeforeEach {
        $script:testDir = Join-Path $env:TEMP "zeus_test_lock_$(Get-Random)"
        New-Item -ItemType Directory -Path $script:testDir -Force | Out-Null
        $script:testId = 'test_attrib'
    }

    AfterEach {
        try {
            if (Test-Path $script:testDir) {
                & attrib -h -s -r $script:testDir 2>$null
                $item = Get-Item $script:testDir -Force -ErrorAction SilentlyContinue
                if ($item) { try { $item.Attributes = 'Normal' } catch {} }
                Remove-Item $script:testDir -Force -Recurse -ErrorAction SilentlyContinue
            }
        } catch {}
    }

    It 'sets Hidden, System, ReadOnly attributes on folder' {
        Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'Test' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
        $item = Get-Item $script:testDir -Force
        $attrStr = $item.Attributes.ToString()
        $attrStr | Should -Match 'Hidden'
        $attrStr | Should -Match 'ReadOnly'
    }

    It 'uses .NET fallback when attrib.exe fails' {
        Mock attrib { cmd /c exit 1 }
        Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'Test' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
        $item = Get-Item $script:testDir -Force
        ($item.Attributes -band [System.IO.FileAttributes]::Hidden) -eq [System.IO.FileAttributes]::Hidden | Should -Be $true
    }

    It 'creates ACL backup file in TEMP' {
        $backupPath = "$env:TEMP\folder_perms_${script:testId}.acl"
        Remove-Item $backupPath -Force -ErrorAction SilentlyContinue
        Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'Test' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
        $backupExists = Test-Path $backupPath
        if ($script:isAdmin) {
            $backupExists | Should -Be $true
        }
        if (Test-Path $backupPath) { Remove-Item $backupPath -Force -ErrorAction SilentlyContinue }
    }

    It 'does not duplicate ACL backup on second call' {
        $backupPath = "$env:TEMP\folder_perms_${script:testId}.acl"
        Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'Test' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
        $firstWrite = (Get-Item $backupPath -Force -ErrorAction SilentlyContinue).LastWriteTime
        Start-Sleep -Milliseconds 100
        Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'Test' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
        $secondWrite = (Get-Item $backupPath -Force -ErrorAction SilentlyContinue).LastWriteTime
        $secondWrite | Should -Be $firstWrite
        if (Test-Path $backupPath) { Remove-Item $backupPath -Force -ErrorAction SilentlyContinue }
    }

    It 'skips EFS when Config is not provided' {
        { Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'Test' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log" } | Should -Not -Throw
    }

    It 'skips EFS when features.efs_enabled is false' {
        $config = @{ features = @{ efs_enabled = $false } }
        { Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'Test' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log" -Config $config } | Should -Not -Throw
    }
}

# ─── Invoke-RemoveFolderProtection — attrib layer ─────────────────────

Describe 'Invoke-RemoveFolderProtection (attrib)' {
    BeforeEach {
        $script:testDir = Join-Path $env:TEMP "zeus_test_unlock_$(Get-Random)"
        New-Item -ItemType Directory -Path $script:testDir -Force | Out-Null
        $script:testId = 'test_attrib_unlock'
        $item = Get-Item $script:testDir -Force
        $item.Attributes = 'Hidden, System, ReadOnly'
    }

    AfterEach {
        try {
            & attrib -h -s -r $script:testDir 2>$null
            $item = Get-Item $script:testDir -Force -ErrorAction SilentlyContinue
            if ($item) { try { $item.Attributes = 'Normal' } catch {} }
            Remove-Item $script:testDir -Force -Recurse -ErrorAction SilentlyContinue
        } catch {}
        Remove-Item "$env:TEMP\folder_perms_${script:testId}.acl" -Force -ErrorAction SilentlyContinue
    }

    It 'removes Hidden, System, ReadOnly attributes' {
        Invoke-RemoveFolderProtection -FolderPath $script:testDir -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
        $item = Get-Item $script:testDir -Force
        ($item.Attributes -band [System.IO.FileAttributes]::Hidden) | Should -Not -Be [System.IO.FileAttributes]::Hidden
    }

    It 'does not throw on folder without protection' {
        $item = Get-Item $script:testDir -Force
        $item.Attributes = 'Normal'
        { Invoke-RemoveFolderProtection -FolderPath $script:testDir -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log" } | Should -Not -Throw
    }

    It 'handles nonexistent ACL backup gracefully' {
        { Invoke-RemoveFolderProtection -FolderPath $script:testDir -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log" } | Should -Not -Throw
    }

    It 'decrypts EFS if folder is encrypted' {
        $item = Get-Item $script:testDir -Force
        $isEncrypted = $item.Attributes -band [System.IO.FileAttributes]::Encrypted
        if (-not $isEncrypted) {
            try { $item.Encrypt(); $isEncrypted = $true } catch {}
        }
        if ($isEncrypted) {
            Invoke-RemoveFolderProtection -FolderPath $script:testDir -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
            $item = Get-Item $script:testDir -Force
            ($item.Attributes -band [System.IO.FileAttributes]::Encrypted) | Should -Not -Be [System.IO.FileAttributes]::Encrypted
        }
    }
}

# ─── Invoke-ApplyFolderProtection — icacls (conditional) ──────────────

Describe 'Invoke-ApplyFolderProtection (icacls)' -Skip:(!$script:isAdmin) {
    BeforeEach {
        $script:testDir = Join-Path $env:TEMP "zeus_test_icacls_$(Get-Random)"
        New-Item -ItemType Directory -Path $script:testDir -Force | Out-Null
        $script:testId = 'test_icacls'
    }

    AfterEach {
        & attrib -h -s -r $script:testDir 2>$null
        $item = Get-Item $script:testDir -Force -ErrorAction SilentlyContinue
        if ($item) { try { $item.Attributes = 'Normal' } catch {} }
        Remove-Item $script:testDir -Force -Recurse -ErrorAction SilentlyContinue
        Remove-Item "$env:TEMP\folder_perms_${script:testId}.acl" -Force -ErrorAction SilentlyContinue
    }

    It 'denies Users group read/execute access' {
        Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'Test' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
        $permOutput = & icacls $script:testDir 2>$null | Out-String
        $permOutput | Should -Match 'Users.*\(DENY\)'
    }

    It 'grants Administrators full control' {
        $permOutput = & icacls $script:testDir 2>$null | Out-String
        $permOutput | Should -Match 'Administrators.*\(F\)'
    }

    It 'creates ACL backup successfully' {
        $backupPath = "$env:TEMP\folder_perms_${script:testId}.acl"
        Test-Path $backupPath | Should -Be $true
    }
}

# ─── Invoke-RemoveFolderProtection — icacls (conditional) ─────────────

Describe 'Invoke-RemoveFolderProtection (icacls)' -Skip:(!$script:isAdmin) {
    BeforeEach {
        $script:testDir = Join-Path $env:TEMP "zeus_test_rmicacls_$(Get-Random)"
        New-Item -ItemType Directory -Path $script:testDir -Force | Out-Null
        $script:testId = 'test_rmicacls'
        Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'Test' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
    }

    AfterEach {
        & attrib -h -s -r $script:testDir 2>$null
        $item = Get-Item $script:testDir -Force -ErrorAction SilentlyContinue
        if ($item) { try { $item.Attributes = 'Normal' } catch {} }
        Remove-Item $script:testDir -Force -Recurse -ErrorAction SilentlyContinue
        Remove-Item "$env:TEMP\folder_perms_${script:testId}.acl" -Force -ErrorAction SilentlyContinue
    }

    It 'restores access for Users group after unlock' {
        Invoke-RemoveFolderProtection -FolderPath $script:testDir -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
        $permOutput = & icacls $script:testDir 2>$null | Out-String
        $permOutput | Should -Not -Match 'Users.*\(DENY\)'
    }

    It 'removes ACL backup file after successful restore' {
        Invoke-RemoveFolderProtection -FolderPath $script:testDir -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
        $backupPath = "$env:TEMP\folder_perms_${script:testId}.acl"
        Test-Path $backupPath | Should -Be $false
    }

    It 'falls back to manual reset when ACL backup is missing' {
        $backupPath = "$env:TEMP\folder_perms_${script:testId}.acl"
        Remove-Item $backupPath -Force -ErrorAction SilentlyContinue
        { Invoke-RemoveFolderProtection -FolderPath $script:testDir -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log" } | Should -Not -Throw
    }
}

# ─── Test-EFSCapability (edge cases) ──────────────────────────────────

Describe 'Test-EFSCapability (edge cases)' {
    It 'returns false for nonexistent path' {
        $result = Test-EFSCapability -FolderPath 'Z:\nonexistent\path' 2>$null
        $result | Should -Be $false
    }

    It 'returns a boolean for existing valid path' {
        $result = Test-EFSCapability -FolderPath $env:TEMP
        $result -is [bool] | Should -Be $true
    }
}

# ─── Write-ActivityLog calls from folder protection ───────────────────

Describe 'Write-ActivityLog calls in folder protection' {
    BeforeEach {
        $script:testDir = Join-Path $env:TEMP "zeus_test_logcall_$(Get-Random)"
        New-Item -ItemType Directory -Path $script:testDir -Force | Out-Null
        $script:testId = 'test_logcall'
    }

    AfterEach {
        try {
            & attrib -h -s -r $script:testDir 2>$null
            $item = Get-Item $script:testDir -Force -ErrorAction SilentlyContinue
            if ($item) { try { $item.Attributes = 'Normal' } catch {} }
            Remove-Item $script:testDir -Force -Recurse -ErrorAction SilentlyContinue
        } catch {}
        Remove-Item "$env:TEMP\folder_perms_${script:testId}.acl" -Force -ErrorAction SilentlyContinue
    }

    It 'Invoke-ApplyFolderProtection does not throw with mocked log' {
        { Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'LogTest' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log" } | Should -Not -Throw
    }

    It 'Invoke-RemoveFolderProtection does not throw with mocked log' {
        $item = Get-Item $script:testDir -Force
        $item.Attributes = 'Hidden, System, ReadOnly'
        { Invoke-RemoveFolderProtection -FolderPath $script:testDir -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log" } | Should -Not -Throw
    }
}

# ═══════════════════════════════════════════════════════════════════════
# Phase 2 — Mocked interactive functions
# ═══════════════════════════════════════════════════════════════════════

# ─── Select-FolderFromRegistry (mocked) ──────────────────────────────

Describe 'Select-FolderFromRegistry' {
    BeforeAll {
        $script:sfrRegPath = Join-Path $env:TEMP "zeus_test_sfr_$(Get-Random).json"
    }
    AfterAll {
        Remove-Item $script:sfrRegPath -Force -ErrorAction SilentlyContinue
    }

    It 'returns $null when registry has no folders' {
        Mock Get-FolderRegistryPath { return $script:sfrRegPath }
        Remove-Item $script:sfrRegPath -Force -ErrorAction SilentlyContinue
        @{ version = 1; folders = @() } | ConvertTo-Json -Depth 5 | Set-Content $script:sfrRegPath
        $result = Select-FolderFromRegistry -Action 'test'
        $result | Should -Be $null
    }

    It 'returns folder object on valid selection' {
        Mock Get-FolderRegistryPath { return $script:sfrRegPath }
        $data = @{ version = 1; folders = @(
            @{ id = 'sel1'; name = 'Selected'; state = 'unlocked'; tag = 'Test' }
        )}
        $data | ConvertTo-Json -Depth 5 | Set-Content $script:sfrRegPath
        Mock Read-Host { return '1' } -ParameterFilter { $Prompt -like '*Seleccione*' }
        $result = Select-FolderFromRegistry -Action 'test'
        $result.id | Should -Be 'sel1'
        $result.name | Should -Be 'Selected'
    }

    It 'loops on invalid input until valid selection' {
        Mock Get-FolderRegistryPath { return $script:sfrRegPath }
        $data = @{ version = 1; folders = @(
            @{ id = 'a'; name = 'Alpha'; state = 'unlocked' }
            @{ id = 'b'; name = 'Beta'; state = 'unlocked' }
        )}
        $data | ConvertTo-Json -Depth 5 | Set-Content $script:sfrRegPath
        $script:rhIdx = 0
        $script:rhInputs = @('abc', '-1', '0', '2')
        Mock Read-Host { $resp = $script:rhInputs[$script:rhIdx]; $script:rhIdx++; return $resp } -ParameterFilter { $Prompt -like '*Seleccione*' }
        $result = Select-FolderFromRegistry -Action 'test'
        $result.id | Should -Be 'b'
    }
}

# ─── Lock-ProtectedFolder (mocked) ──────────────────────────────────

Describe 'Lock-ProtectedFolder (mocked)' {
    BeforeAll {
        Mock Clear-Host { }
        $script:lockDir = Join-Path $env:TEMP "zeus_test_lock_mock_$(Get-Random)"
        $script:lockFolder = @{ id = 'lock1'; name = 'LockTest'; tag = 'Info'; path = $script:lockDir; state = 'unlocked'; efs_cert_hash = $null; locked_at = $null }
        $script:lockConfig = @{
            paths = @{ log_file = "$env:TEMP\zeus_test_lock.log" }
            features = @{ efs_enabled = $false }
        }
        Mock Pause { }
        Mock Select-FolderFromRegistry { return $script:lockFolder }
    }

    AfterAll {
        Remove-Item $script:lockDir -Force -Recurse -ErrorAction SilentlyContinue
        Remove-Item "$env:TEMP\zeus_test_lock.log" -Force -ErrorAction SilentlyContinue
    }

    It 'calls Invoke-ApplyFolderProtection with correct params' {
        Mock Invoke-ApplyFolderProtection { }
        Mock Update-FolderState { }
        Lock-ProtectedFolder -Config $script:lockConfig
        Should -Invoke Invoke-ApplyFolderProtection -Exactly 1 -ParameterFilter { $FolderTag -eq 'Info' -and $FolderId -eq 'lock1' }
        Should -Invoke Update-FolderState -Exactly 1 -ParameterFilter { $State -eq 'locked' -and $FolderId -eq 'lock1' }
    }

    It 'creates directory if folder path does not exist' {
        Mock Invoke-ApplyFolderProtection { }
        Mock Update-FolderState { }
        Remove-Item $script:lockDir -Force -Recurse -ErrorAction SilentlyContinue
        Lock-ProtectedFolder -Config $script:lockConfig
        Test-Path $script:lockDir | Should -Be $true
    }

    It 'skips protection when folder is already locked' {
        Mock Invoke-ApplyFolderProtection { }
        Mock Update-FolderState { }
        $script:lockFolder.state = 'locked'
        Lock-ProtectedFolder -Config $script:lockConfig
        Should -Invoke Invoke-ApplyFolderProtection -Exactly 0
        Should -Invoke Update-FolderState -Exactly 0
        $script:lockFolder.state = 'unlocked'
    }

    It 'returns early when Select-FolderFromRegistry returns $null' {
        Mock Select-FolderFromRegistry { return $null }
        Mock Invoke-ApplyFolderProtection { }
        Mock Update-FolderState { }
        Lock-ProtectedFolder -Config $script:lockConfig
        Should -Invoke Invoke-ApplyFolderProtection -Exactly 0
        Should -Invoke Update-FolderState -Exactly 0
    }

    It 'passes EFS cert hash when efs_enabled is true' {
        Mock Invoke-ApplyFolderProtection { }
        Mock Update-FolderState { }
        $efsConfig = @{
            paths = @{ log_file = "$env:TEMP\zeus_test_efs.log" }
            features = @{ efs_enabled = $true }
        }
        Mock Get-EFSCertInfo { return @{ Thumbprint = 'THUMB123'; Subject = 'CN=Test'; NotAfter = (Get-Date).AddYears(1) } }
        Lock-ProtectedFolder -Config $efsConfig
        Should -Invoke Update-FolderState -Exactly 1 -ParameterFilter { $EfsCertHash -eq 'THUMB123' }
    }
}

# ─── Unlock-ProtectedFolder (mocked) ────────────────────────────────

Describe 'Unlock-ProtectedFolder (mocked)' {
    BeforeAll {
        Mock Clear-Host { }
        $script:unlockDir = Join-Path $env:TEMP "zeus_test_unlock_mock_$(Get-Random)"
        New-Item -ItemType Directory -Path $script:unlockDir -Force | Out-Null
        $item = Get-Item $script:unlockDir -Force
        $item.Attributes = 'Hidden, System, ReadOnly'
        $script:unlockFolder = @{ id = 'ul1'; name = 'UnlockTest'; tag = 'Info'; path = $script:unlockDir; state = 'locked'; efs_cert_hash = 'ABC' }
        $script:unlockConfig = @{
            paths = @{ log_file = "$env:TEMP\zeus_test_unlock.log"; hash_file = "$env:TEMP\zeus_test_hash_unlock.txt" }
            features = @{ efs_enabled = $false }
        }
        Mock Pause { }
        Mock Select-FolderFromRegistry { return $script:unlockFolder }
        Mock Invoke-RemoveFolderProtection { }
        Mock Update-FolderState { }
        Mock Write-ActivityLog { }
    }

    AfterAll {
        $item = Get-Item $script:unlockDir -Force -ErrorAction SilentlyContinue
        if ($item) { try { $item.Attributes = 'Normal' } catch {} }
        Remove-Item $script:unlockDir -Force -Recurse -ErrorAction SilentlyContinue
        Remove-Item "$env:TEMP\zeus_test_unlock.log" -Force -ErrorAction SilentlyContinue
        Remove-Item "$env:TEMP\zeus_test_hash_unlock.txt" -Force -ErrorAction SilentlyContinue
    }

    It 'calls Invoke-RemoveFolderProtection and Update-FolderState(unlocked)' {
        Mock Get-SecureString { return (ConvertTo-SecureStringFromPlain 'correct') }
        Mock Test-LoginAttempt { return $true }
        Unlock-ProtectedFolder -Config $script:unlockConfig
        Should -Invoke Invoke-RemoveFolderProtection -Exactly 1 -ParameterFilter { $FolderId -eq 'ul1' }
        Should -Invoke Update-FolderState -Exactly 1 -ParameterFilter { $State -eq 'unlocked' }
    }

    It 'skips Remove and logs failed attempt on wrong password' {
        Mock Get-SecureString { return (ConvertTo-SecureStringFromPlain 'wrong') }
        Mock Test-LoginAttempt { return $false }
        Unlock-ProtectedFolder -Config $script:unlockConfig
        Should -Invoke Invoke-RemoveFolderProtection -Exactly 0
        Should -Invoke Write-ActivityLog -Exactly 1 -ParameterFilter { $Message -like '*fallido*' }
    }

    It 'returns early when folder is already unlocked' {
        Mock Get-SecureString { return (ConvertTo-SecureStringFromPlain 'correct') }
        Mock Test-LoginAttempt { return $true }
        $script:unlockFolder.state = 'unlocked'
        Unlock-ProtectedFolder -Config $script:unlockConfig
        Should -Invoke Invoke-RemoveFolderProtection -Exactly 0
        Should -Invoke Update-FolderState -Exactly 0
        $script:unlockFolder.state = 'locked'
    }

    It 'returns early when folder does not exist on disk' {
        Mock Get-SecureString { return (ConvertTo-SecureStringFromPlain 'correct') }
        Mock Test-LoginAttempt { return $true }
        Remove-Item $script:unlockDir -Force -Recurse -ErrorAction SilentlyContinue
        Unlock-ProtectedFolder -Config $script:unlockConfig
        Should -Invoke Invoke-RemoveFolderProtection -Exactly 0
        Should -Invoke Update-FolderState -Exactly 0
        New-Item -ItemType Directory -Path $script:unlockDir -Force | Out-Null
    }

    It 'returns early when password prompt is cancelled' {
        Mock Get-SecureString { return $null }
        Unlock-ProtectedFolder -Config $script:unlockConfig
        Should -Invoke Invoke-RemoveFolderProtection -Exactly 0
        Should -Invoke Update-FolderState -Exactly 0
    }
}

# ─── Show-FolderStatus (mocked) ─────────────────────────────────────

Describe 'Show-FolderStatus (mocked)' {
    BeforeAll {
        Mock Clear-Host { }
        $script:statusDir = Join-Path $env:TEMP "zeus_test_status_$(Get-Random)"
        New-Item -ItemType Directory -Path $script:statusDir -Force | Out-Null
        $script:statusFolder = @{ id = 'st1'; name = 'StatusTest'; tag = 'Info'; path = $script:statusDir; state = 'locked'; efs_cert_hash = 'CERTABC123' }
        $script:statusConfig = @{ paths = @{ log_file = "$env:TEMP\zeus_test_status.log" } }
        Mock Pause { }
        Mock Select-FolderFromRegistry { return $script:statusFolder }
        $item = Get-Item $script:statusDir -Force
        $item.Attributes = 'Hidden, System, ReadOnly'
    }

    AfterAll {
        $item = Get-Item $script:statusDir -Force -ErrorAction SilentlyContinue
        if ($item) { try { $item.Attributes = 'Normal' } catch {} }
        Remove-Item $script:statusDir -Force -Recurse -ErrorAction SilentlyContinue
        Remove-Item "$env:TEMP\zeus_test_status.log" -Force -ErrorAction SilentlyContinue
    }

    It 'displays correct status for a folder' {
        Mock Write-Host { }
        Show-FolderStatus -Config $script:statusConfig
        Should -Invoke Write-Host -Exactly 1 -ParameterFilter { $Message -like '*StatusTest*' }
    }

    It 'warns when folder does not exist on disk' {
        Mock Write-Host { }
        Remove-Item $script:statusDir -Force -Recurse -ErrorAction SilentlyContinue
        Show-FolderStatus -Config $script:statusConfig
        Should -Invoke Write-Host -Exactly 1 -ParameterFilter { $Message -like '*no existe*' }
        New-Item -ItemType Directory -Path $script:statusDir -Force | Out-Null
    }

    It 'displays EFS cert hash when present in registry' {
        Mock Write-Host { }
        Show-FolderStatus -Config $script:statusConfig
        Should -Invoke Write-Host -Exactly 1 -ParameterFilter { $Message -like '*CERTABC123*' }
    }
}
