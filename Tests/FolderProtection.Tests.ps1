BeforeAll {
    $scriptRoot = Split-Path -Parent $PSScriptRoot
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
        if (Test-Path $script:testDir) {
            $item = Get-Item $script:testDir -Force
            $item.Attributes = 'Normal'
            Remove-Item $script:testDir -Force -Recurse -ErrorAction SilentlyContinue
        }
    }

    It 'sets Hidden, System, ReadOnly attributes on folder' {
        Invoke-ApplyFolderProtection -FolderPath $script:testDir -FolderTag 'Test' -FolderId $script:testId -LogFile "$env:TEMP\zeus_test.log"
        $item = Get-Item $script:testDir -Force
        $attrStr = $item.Attributes.ToString()
        $attrStr | Should -Match 'Hidden'
        $attrStr | Should -Match 'ReadOnly'
    }

    It 'uses .NET fallback when attrib.exe fails' {
        Mock attrib { return $null }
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
        $item = Get-Item $script:testDir -Force -ErrorAction SilentlyContinue
        if ($item) { $item.Attributes = 'Normal' }
        Remove-Item $script:testDir -Force -Recurse -ErrorAction SilentlyContinue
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
        $item = Get-Item $script:testDir -Force -ErrorAction SilentlyContinue
        if ($item) { $item.Attributes = 'Normal' }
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
        $item = Get-Item $script:testDir -Force -ErrorAction SilentlyContinue
        if ($item) { $item.Attributes = 'Normal' }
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
        $item = Get-Item $script:testDir -Force -ErrorAction SilentlyContinue
        if ($item) { $item.Attributes = 'Normal' }
        Remove-Item $script:testDir -Force -Recurse -ErrorAction SilentlyContinue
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
