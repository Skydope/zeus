# Zeus v5.0 - Private/TUI.ps1
# Interactive TUI system for Zeus Security Utilities

#region Terminal Primitives

function Get-TerminalSize {
    $w = 80; $h = 24
    try {
        $w = $Host.UI.RawUI.WindowSize.Width
        $h = $Host.UI.RawUI.WindowSize.Height
    } catch {}
    return @{ Width = [Math]::Max(60, $w); Height = [Math]::Max(12, $h) }
}

function Write-At {
    param(
        [int]$X,
        [int]$Y,
        [string]$Text,
        [ConsoleColor]$Fg = [ConsoleColor]::Gray,
        [ConsoleColor]$Bg = [ConsoleColor]::Black
    )
    try {
        $pos = $Host.UI.RawUI.CursorPosition
        $pos.X = $X; $pos.Y = $Y
        $Host.UI.RawUI.CursorPosition = $pos
        Write-Host $Text -NoNewline -ForegroundColor $Fg -BackgroundColor $Bg
    } catch {}
}

function Clear-Region {
    param([int]$X = 0, [int]$Y = 0, [int]$Width = 80, [int]$Height = 24)
    $blank = ' ' * $Width
    for ($r = $Y; $r -lt ($Y + $Height); $r++) {
        Write-At -X $X -Y $r -Text $blank
    }
}

function Read-Key {
    $k = $Host.UI.RawUI.ReadKey('IncludeKeyUp,NoEcho')
    switch ($k.VirtualKeyCode) {
        13  { return @{ Action = 'Enter'; Char = $null } }
        27  { return @{ Action = 'Escape'; Char = $null } }
        9   { return @{ Action = 'Tab'; Char = $null } }
        8   { return @{ Action = 'Backspace'; Char = "`b" } }
        32  { return @{ Action = 'Char'; Char = ' ' } }
        38  { return @{ Action = 'Up'; Char = $null } }
        40  { return @{ Action = 'Down'; Char = $null } }
        33  { return @{ Action = 'PageUp'; Char = $null } }
        34  { return @{ Action = 'PageDown'; Char = $null } }
        35  { return @{ Action = 'End'; Char = $null } }
        36  { return @{ Action = 'Home'; Char = $null } }
        37  { return @{ Action = 'Left'; Char = $null } }
        39  { return @{ Action = 'Right'; Char = $null } }
        112 { return @{ Action = 'F1'; Char = $null } }
        113 { return @{ Action = 'F2'; Char = $null } }
        114 { return @{ Action = 'F3'; Char = $null } }
        115 { return @{ Action = 'F4'; Char = $null } }
        116 { return @{ Action = 'F5'; Char = $null } }
        default {
            if ($k.Character -ne 0) {
                return @{ Action = 'Char'; Char = [char]$k.Character }
            }
            return @{ Action = 'Unknown'; Char = $null }
        }
    }
}

#endregion

#region Widgets

function Write-HeaderBar {
    param([string]$Title, [string]$Breadcrumb = '', [string]$Right = '')
    $ts = Get-TerminalSize; $w = $ts.Width
    $bc = if ($Breadcrumb) { "  $Breadcrumb  " } else { '' }
    $left = "  $Title  $bc"
    $pad = $w - $left.Length - $Right.Length - 2
    if ($pad -lt 1) { $pad = 1 }
    $headerText = $left + (' ' * $pad) + $Right
    Write-At -X 0 -Y 0 -Text $headerText -Fg Black -Bg Cyan
    Write-At -X 0 -Y 1 -Text ('-' * $w) -Fg DarkGray
}

function Write-StatusBar {
    param([string]$Text = '', [array]$Hints = @())
    $ts = Get-TerminalSize; $w = $ts.Width; $h = $ts.Height
    $y = $h - 2
    if ($Hints.Count -gt 0) {
        $hintLine = $Hints -join '  |  '
        $pad = $w - $hintLine.Length - 2
        if ($pad -lt 1) { $pad = 1 }
        $line = "  $hintLine" + (' ' * $pad)
        Write-At -X 0 -Y $y -Text $line -Fg DarkGray -Bg Black
    }
    $y2 = $h - 1
    if ($Text) {
        $pad = $w - $Text.Length - 2
        if ($pad -lt 1) { $pad = 1 }
        $line = "  $Text" + (' ' * $pad)
        Write-At -X 0 -Y $y2 -Text $line -Fg White -Bg DarkBlue
    } else {
        Write-At -X 0 -Y $y2 -Text (' ' * $w) -Fg White -Bg DarkBlue
    }
}

function Write-Content {
    param(
        [array]$Lines,
        [int]$OffsetY = 2,
        [int]$OffsetX = 2,
        [int]$SelectedIndex = -1
    )
    $ts = Get-TerminalSize
    $maxY = $ts.Height - 4
    $visible = $maxY - $OffsetY
    if ($visible -lt 1) { $visible = 1 }
    for ($i = 0; $i -lt $visible; $i++) {
        $lineIdx = $i
        if ($lineIdx -ge $Lines.Count) {
            Write-At -X $OffsetX -Y ($OffsetY + $i) -Text (' ' * ($ts.Width - $OffsetX - 1))
            continue
        }
        $line = $Lines[$lineIdx]
        $isSelected = ($lineIdx -eq $SelectedIndex)
        $maxW = $ts.Width - $OffsetX - 1
        if ($line.Length -gt $maxW) { $line = $line.Substring(0, $maxW - 3) + '...' }
        $line = $line.PadRight($maxW)
        if ($isSelected) {
            Write-At -X $OffsetX -Y ($OffsetY + $i) -Text $line -Fg Black -Bg Cyan
        } else {
            Write-At -X $OffsetX -Y ($OffsetY + $i) -Text $line -Fg Gray
        }
    }
}

function Write-EmptyLines {
    param([int]$From, [int]$To)
    $ts = Get-TerminalSize
    for ($r = $From; $r -le $To; $r++) {
        Write-At -X 0 -Y $r -Text (' ' * $ts.Width)
    }
}

function Show-TUIMenu {
    param(
        [array]$Items,
        [int]$SelectedIndex = 0,
        [int]$OffsetY = 3
    )
    $ts = Get-TerminalSize
    $maxY = $ts.Height - 4
    $maxVisible = $maxY - $OffsetY
    if ($maxVisible -lt 1) { $maxVisible = 1 }
    $scroll = 0
    $sel = $SelectedIndex
    do {
        if ($sel -lt $scroll) { $scroll = $sel }
        if ($sel -ge ($scroll + $maxVisible)) { $scroll = $sel - $maxVisible + 1 }
        $visibleItems = $Items | Select-Object -Skip $scroll -First $maxVisible
        $start = 0
        foreach ($item in $visibleItems) {
            $idx = $scroll + $start
            $isSel = ($idx -eq $sel)
            $label = "  $($item.Label)".PadRight($ts.Width - 2)
            if ($isSel) {
                Write-At -X 2 -Y ($OffsetY + $start) -Text $label -Fg Black -Bg Cyan
            } else {
                Write-At -X 2 -Y ($OffsetY + $start) -Text $label -Fg Gray
            }
            $start++
        }
        for ($r = ($OffsetY + $start); $r -lt ($OffsetY + $maxVisible); $r++) {
            Write-At -X 2 -Y $r -Text (' ' * ($ts.Width - 2))
        }
        if ($Items.Count -gt 0) {
            Write-At -X 2 -Y ($maxY + 1) -Text "  Item $($sel + 1) de $($Items.Count)" -Fg DarkGray
        }
        $key = Read-Key
        switch ($key.Action) {
            'Up' { if ($sel -gt 0) { $sel-- } }
            'Down' { if ($sel -lt ($Items.Count - 1)) { $sel++ } }
            'Enter' { return $sel }
            'Escape' { return -1 }
            default {
                if ($key.Action -eq 'Char') {
                    $ch = $key.Char.ToString().ToUpper()
                    for ($i = 0; $i -lt $Items.Count; $i++) {
                        if ($Items[$i].Shortcut -and $Items[$i].Shortcut.ToUpper() -eq $ch) {
                            return $i
                        }
                        if ($Items[$i].Label -match "^\[$ch\]|^$ch\. ") {
                            return $i
                        }
                    }
                }
            }
        }
    } while ($true)
    return -1
}

function Show-TUIDialog {
    param(
        [string]$Title,
        [string]$Message,
        [string]$Type = 'info',
        [string]$ConfirmText = 'Enter',
        [string]$CancelText = '',
        [string]$InputPrompt = '',
        [switch]$SecureInput
    )
    $ts = Get-TerminalSize; $w = $ts.Width; $h = $ts.Height
    $dialogW = [Math]::Min(60, $w - 8)
    $dialogH = 6
    $msgLines = $Message -split "`n"
    $dialogH = [Math]::Max($dialogH, $msgLines.Count + 4)
    $dx = [Math]::Max(2, [Math]::Floor(($w - $dialogW) / 2))
    $dy = [Math]::Max(2, [Math]::Floor(($h - $dialogH) / 2))
    $borderFg = switch ($Type) { 'error' { 'Red' } 'warn' { 'Yellow' } 'ok' { 'Green' } default { 'Cyan' } }
    Clear-Region -X $dx -Y $dy -Width $dialogW -Height $dialogH
    $top = '+' + ('-' * ($dialogW - 2)) + '+'
    Write-At -X $dx -Y $dy -Text $top -Fg $borderFg
    Write-At -X $dx -Y ($dy + 1) -Text '|' -Fg $borderFg
    Write-At -X ($dx + 1) -Y ($dy + 1) -Text (" $Title ".PadRight($dialogW - 3)) -Fg White
    Write-At -X ($dx + $dialogW - 1) -Y ($dy + 1) -Text '|' -Fg $borderFg
    for ($i = 0; $i -lt $msgLines.Count; $i++) {
        $my = $dy + 2 + $i
        Write-At -X $dx -Y $my -Text '|' -Fg $borderFg
        Write-At -X ($dx + 1) -Y $my -Text (" $($msgLines[$i])".PadRight($dialogW - 3)) -Fg Gray
        Write-At -X ($dx + $dialogW - 1) -Y $my -Text '|' -Fg $borderFg
    }
    $lastContent = $dy + 1 + $msgLines.Count
    Write-At -X $dx -Y ($lastContent) -Text '|' -Fg $borderFg
    Write-At -X ($dx + $dialogW - 1) -Y ($lastContent) -Text '|' -Fg $borderFg
    $bottom = '+' + ('-' * ($dialogW - 2)) + '+'
    Write-At -X $dx -Y ($lastContent + 1) -Text $bottom -Fg $borderFg
    $inputValue = ''
    $inputPos = 0
    do {
        if ($InputPrompt) {
            $promptY = $lastContent
            Write-At -X ($dx + 2) -Y $promptY -Text "$InputPrompt " -Fg White
            $display = if ($SecureInput) { '*' * $inputValue.Length } else { $inputValue }
            Write-At -X ($dx + 2 + $InputPrompt.Length + 1) -Y $promptY -Text ($display + ' ' * ($dialogW - $InputPrompt.Length - 8)) -Fg Cyan
        }
        $hintY = $lastContent + 1
        Write-At -X ($dx + 2) -Y $hintY -Text "[$ConfirmText]" -Fg Cyan
        if ($CancelText) { Write-At -X ($dx + 2 + $ConfirmText.Length + 4) -Y $hintY -Text "[$CancelText]" -Fg DarkGray }
        $key = Read-Key
        switch ($key.Action) {
            'Enter' {
                if ($InputPrompt) { return @{ Action = 'submit'; Value = $inputValue } }
                return @{ Action = 'confirm'; Value = $true }
            }
            'Escape' {
                Clear-Region -X $dx -Y $dy -Width $dialogW -Height $dialogH
                if ($InputPrompt) { return @{ Action = 'cancel'; Value = $null } }
                return @{ Action = 'cancel'; Value = $false }
            }
            'Char' {
                if ($InputPrompt -and $key.Char -match '[ -~]') {
                    if ($inputValue.Length -lt ($dialogW - $InputPrompt.Length - 12)) {
                        $inputValue = $inputValue.Insert($inputPos, $key.Char.ToString())
                        $inputPos++
                    }
                }
            }
            'Backspace' {
                if ($InputPrompt -and $inputPos -gt 0) {
                    $inputValue = $inputValue.Remove($inputPos - 1, 1)
                    $inputPos--
                }
            }
            'Left' { if ($inputPos -gt 0) { $inputPos-- } }
            'Right' { if ($inputPos -lt $inputValue.Length) { $inputPos++ } }
        }
    } while ($true)
}

function Show-TUIYesNo {
    param([string]$Title, [string]$Message)
    $result = Show-TUIDialog -Title $Title -Message $Message -Type 'warn' -ConfirmText 'S' -CancelText 'N'
    if ($result.Action -eq 'confirm') { return $true }
    return $false
}

function Show-TUIAlert {
    param([string]$Title, [string]$Message, [string]$Type = 'info')
    Show-TUIDialog -Title $Title -Message $Message -Type $Type -ConfirmText 'Enter'
}

function Show-TUIInput {
    param([string]$Title, [string]$Message, [string]$Prompt, [switch]$Secure)
    if ($Secure) {
        $r = Show-TUIDialog -Title $Title -Message $Message -InputPrompt $Prompt -SecureInput
    } else {
        $r = Show-TUIDialog -Title $Title -Message $Message -InputPrompt $Prompt
    }
    if ($r.Action -eq 'submit') { return $r.Value }
    return $null
}

function Show-TUIProgress {
    param(
        [int]$Current,
        [int]$Total,
        [string]$Message = '',
        [int]$Y = 10
    )
    if ($Total -le 0) { return }
    $ts = Get-TerminalSize; $w = $ts.Width
    $pct = [Math]::Min(100, [Math]::Max(0, ($Current / $Total) * 100))
    $barW = [Math]::Min(40, $w - 20)
    $filled = [Math]::Floor(($Current / $Total) * $barW)
    $empty = $barW - $filled
    $bar = "#" * $filled + "." * $empty
    $msg = if ($Message) { " $Message" } else { '' }
    Write-At -X 2 -Y $Y -Text ("  [$bar] $($pct.ToString('0'))%$msg").PadRight($w - 3) -Fg Yellow
}

#endregion

#region Screen: Login

function Show-TUILogin {
    param(
        [int]$MaxAttempts,
        [int]$LockoutSeconds,
        [string]$HashFile,
        [string]$RecoveryFile,
        [hashtable]$Config
    )
    $recoveryAvailable = $Config.recovery.enabled -and (Test-Path $RecoveryFile)
    $loginAttempts = $global:zeus_loginAttempts
    if (-not $loginAttempts) { $loginAttempts = 0 }
    do {
        $ts = Get-TerminalSize; $w = $ts.Width; $h = $ts.Height
        Write-HeaderBar -Title 'Zeus v5.0' -Breadcrumb 'Autenticacion'
        $cy = 3
        Write-At -X 2 -Y $cy -Text "  Sistemas de seguridad activos" -Fg DarkGray; $cy++
        Write-At -X 2 -Y $cy -Text "  Usuario: $env:USERNAME" -Fg White; $cy++; $cy++
        $attemptStr = if ($loginAttempts -gt 0) { "Intento $loginAttempts de $MaxAttempts" } else { '' }
        if ($loginAttempts -ge $MaxAttempts) {
            Write-At -X 2 -Y $cy -Text "  CUENTA BLOQUEADA. Espere $LockoutSeconds segundos..." -Fg Red; $cy++
            Write-StatusBar -Hints @("Esperando...")
            for ($i = $LockoutSeconds; $i -ge 0; $i -= 2) {
                Write-At -X 4 -Y ($cy) -Text "  Tiempo restante: ${i}s  " -Fg Red
                Start-Sleep -Seconds 1
                if ($i -le 1) { break }
                $i--
                Start-Sleep -Seconds 1
            }
            $loginAttempts = 0
            continue
        }
        if ($loginAttempts -gt 0) {
            $delay = [Math]::Pow(2, $loginAttempts)
            Write-At -X 2 -Y $cy -Text "  Intento $loginAttempts de $MaxAttempts" -Fg Yellow; $cy++
            $barW = 10; $filled = [Math]::Min(10, $loginAttempts); $empty = $barW - $filled
            $bar = "#" * $filled + " " * $empty
            Write-At -X 2 -Y $cy -Text "  $bar  Esperando ${delay}s..." -Fg Yellow; $cy++
            Start-Sleep -Seconds $delay
            Write-At -X 2 -Y ($ts.Height - 5) -Text (' ' * ($w - 4)) -Fg Gray
            $cy = 3
            Write-At -X 2 -Y $cy -Text "  Sistemas de seguridad activos"; $cy++
            Write-At -X 2 -Y $cy -Text "  Usuario: $env:USERNAME"; $cy++; $cy++
        }
        Write-At -X 2 -Y $cy -Text "  [I]  Ingresar contrasena" -Fg Cyan; $cy++
        if ($recoveryAvailable) {
            Write-At -X 2 -Y $cy -Text "  [R]  Recuperar acceso BIP-39" -Fg Cyan; $cy++
        }
        Write-At -X 2 -Y $cy -Text "  [S]  Salir" -Fg Cyan; $cy++
        $hints = @('[I] login', '[S] salir')
        if ($recoveryAvailable) { $hints = @('[I] login', '[R] recovery', '[S] salir') }
        Write-StatusBar -Hints $hints
        do {
            $key = Read-Key
            if ($key.Action -eq 'Char') {
                $ch = $key.Char.ToString().ToUpper()
                switch ($ch) {
                    'I' {
                        $password = Show-TUIInput -Title 'Autenticacion' -Message 'Ingrese su contrasena maestra' -Prompt 'Contrasena' -Secure
                        if (-not $password) { continue }
                        $securePass = ConvertTo-SecureStringFromPlain $password
                        $valid = Test-LoginAttempt -Password $securePass -HashFile $HashFile
                        $password = $null
                        $securePass = $null
                        [GC]::Collect()
                        if ($valid) {
                            $loginAttempts = 0
                            $global:zeus_loginAttempts = 0
                            Write-ActivityLog -Message "Acceso autorizado desde $env:COMPUTERNAME" -LogFile $config.paths.log_file
                            Write-EventLogEntry -Message "Acceso autorizado: $env:USERNAME@$env:COMPUTERNAME"
                            Show-TUIAlert -Title 'OK' -Message 'Acceso autorizado' -Type 'ok'
                            return $true
                        } else {
                            $loginAttempts++
                            $global:zeus_loginAttempts = $loginAttempts
                            Show-TUIAlert -Title 'Error' -Message 'Contrasena incorrecta.' -Type 'error'
                            Write-ActivityLog -Message "Intento de acceso fallido desde $env:COMPUTERNAME - Usuario: $env:USERNAME" -LogFile $config.paths.log_file
                            Write-EventLogEntry -Message "Intento de acceso fallido: $env:USERNAME@$env:COMPUTERNAME" -EntryType 'Warning'
                        }
                        break
                    }
                    'R' {
                        if (-not $recoveryAvailable) { break }
                        Show-TUIAlert -Title 'Recuperacion' -Message 'Funcionalidad de recuperacion BIP-39 disponible en CLI.' -Type 'info'
                    }
                    'S' { $global:zeus_running = $false; return $false }
                }
            }
            if ($key.Action -eq 'Escape') { $global:zeus_running = $false; return $false }
        } while ($true)
    } while ($global:zeus_running)
    return $false
}

#endregion

#region Screen: Main Menu

function Show-TUIMainMenu {
    param([hashtable]$Config)
    $global:zeus_loginAttempts = 0
    do {
        $ts = Get-TerminalSize
        $items = @(
            @{ Label = '  Encriptar archivo (AES-256 + HMAC)'; Action = 'encrypt'; Shortcut = '1' }
            @{ Label = '  Desencriptar archivo'; Action = 'decrypt'; Shortcut = '2' }
            @{ Label = '  Bloquear carpeta'; Action = 'lock'; Shortcut = '3' }
            @{ Label = '  Desbloquear carpeta'; Action = 'unlock'; Shortcut = '4' }
            @{ Label = '  Estado de carpeta'; Action = 'folderstatus'; Shortcut = '5' }
            @{ Label = '  Administrar carpetas'; Action = 'foldermgmt'; Shortcut = '6' }
            @{ Label = '  Cambiar contrasena'; Action = 'changepw'; Shortcut = '7' }
            @{ Label = '  Ver logs de actividad'; Action = 'logs'; Shortcut = '8' }
            @{ Label = '  Estado del sistema'; Action = 'sysstatus'; Shortcut = '9' }
            @{ Label = '  Mantenimiento de logs'; Action = 'logmaint'; Shortcut = '10' }
            @{ Label = '  Exportar reporte de auditoria'; Action = 'audit'; Shortcut = '11' }
            @{ Label = '  Ver manual de usuario'; Action = 'manual'; Shortcut = '12' }
            @{ Label = '  Salir'; Action = 'exit'; Shortcut = '0' }
        )
        Write-HeaderBar -Title 'Zeus v5.0' -Breadcrumb 'Menu Principal' -Right "[$env:USERNAME]"
        Write-At -X 2 -Y 2 -Text "  Opciones disponibles:" -Fg White
        $sel = Show-TUIMenu -Items $items -OffsetY 3
        if ($sel -lt 0) { break }
        $action = $items[$sel].Action
        switch ($action) {
            'encrypt' { Invoke-EncryptFile -Config $Config }
            'decrypt' { Invoke-DecryptFile -Config $Config }
            'lock' { Lock-ProtectedFolder -Config $Config }
            'unlock' { Unlock-ProtectedFolder -Config $Config }
            'folderstatus' { Show-FolderStatus -Config $Config }
            'foldermgmt' { Show-FolderManagement -Config $Config }
            'changepw' { Set-NewPassword -Config $Config }
            'logs' { Show-TUILogViewer -Config $Config }
            'sysstatus' { Show-SystemStatus -Config $Config }
            'logmaint' { Invoke-LogMaintenance -Config $Config }
            'audit' { Export-AuditReport -Config $Config }
            'manual' { Show-Manual -Config $Config }
            'exit' {
                $global:zeus_running = $false
                Close-Zeus -Config $Config
                return
            }
        }
        Clear-Region -Y 2 -Height ($ts.Height - 4) -Width $ts.Width
    } while ($global:zeus_running)
}

#endregion

#region Screen: Log Viewer

function Show-TUILogViewer {
    param([hashtable]$Config)
    $logFile = $Config.paths.log_file
    if (-not (Test-Path $logFile)) {
        Show-TUIAlert -Title 'Logs' -Message 'No hay registros disponibles.' -Type 'warn'
        return
    }
    $allLines = Get-Content $logFile
    $total = $allLines.Count
    if ($total -eq 0) {
        Show-TUIAlert -Title 'Logs' -Message 'No hay entradas en el registro.' -Type 'warn'
        return
    }
    $scrollPos = [Math]::Max(0, $total - 1)
    $searchText = ''
    $searchMatches = @()
    $searchIdx = -1
    $filterTypes = @{ 'INFO' = $true; 'WARN' = $true; 'ERR' = $true }
    $showFilter = $false
    $showSearch = $false
    do {
        $ts = Get-TerminalSize; $w = $ts.Width; $h = $ts.Height
        $maxY = $h - 4
        $contentH = $maxY - 2
        Write-HeaderBar -Title 'Zeus v5.0' -Breadcrumb 'Registro de Actividad' -Right "Total: $total"
        # Apply filters
        $filtered = $allLines
        if (-not $filterTypes.INFO -or -not $filterTypes.WARN -or -not $filterTypes.ERR) {
            $filtered = $allLines | Where-Object {
                $matches = [regex]::Match($_, '(\w+:.*?])')
                if (-not $matches.Success) { return $true }
                $lineType = if ($_ -match 'ERROR') { 'ERR' } elseif ($_ -match 'ALERTA|WARN') { 'WARN' } else { 'INFO' }
                return $filterTypes[$lineType]
            }
        }
        $filteredTotal = $filtered.Count
        if ($scrollPos -ge $filteredTotal) { $scrollPos = [Math]::Max(0, $filteredTotal - 1) }
        $startLine = [Math]::Max(0, $scrollPos - $contentH + 1)
        $endLine = [Math]::Min($filteredTotal - 1, $startLine + $contentH - 1)
        if ($endLine - $startLine -lt $contentH - 1 -and $filteredTotal -gt $contentH) {
            $startLine = $filteredTotal - $contentH
            if ($startLine -lt 0) { $startLine = 0 }
            $endLine = $startLine + $contentH - 1
        }
        $lineY = 2
        $statusLine = "Linea $($scrollPos + 1) de $filteredTotal"
        $scrollInfo = ''
        if ($scrollPos -lt $filteredTotal - 1) { $scrollInfo = "  |  v $($filteredTotal - $scrollPos - 1) mas" }
        Write-At -X 2 -Y $lineY -Text "  $statusLine$scrollInfo" -Fg DarkGray; $lineY++
        for ($i = $startLine; $i -le $endLine -and $i -lt $filteredTotal; $i++) {
            $line = $filtered[$i]
            $maxW = $w - 4
            if ($line.Length -gt $maxW) { $line = $line.Substring(0, $maxW - 3) + '...' }
            $line = $line.PadRight($maxW)
            $isSearchMatch = $false
            if ($searchText -and $line -match [regex]::Escape($searchText)) {
                $isSearchMatch = ($searchMatches -contains $i)
            }
            $fgColor = [ConsoleColor]::Gray
            if ($line -match 'ERROR') { $fgColor = [ConsoleColor]::Red }
            elseif ($line -match 'ALERTA|WARN') { $fgColor = [ConsoleColor]::Yellow }
            elseif ($line -match 'OK') { $fgColor = [ConsoleColor]::Green }
            elseif ($i -eq $scrollPos) { $fgColor = [ConsoleColor]::White }
            if ($isSearchMatch -and $i -eq $searchMatches[$searchIdx]) {
                $fgColor = [ConsoleColor]::Black; $bgColor = [ConsoleColor]::Yellow
            } elseif ($isSearchMatch) {
                $bgColor = [ConsoleColor]::DarkYellow
            } else {
                $bgColor = [ConsoleColor]::Black
            }
            Write-At -X 2 -Y ($lineY + ($i - $startLine)) -Text $line -Fg $fgColor -Bg $bgColor
        }
        $drawnLines = $endLine - $startLine + 1
        for ($r = $lineY + $drawnLines; $r -lt $maxY; $r++) {
            Write-At -X 0 -Y $r -Text (' ' * $w)
        }
        # Search/filter bar
        if ($showSearch) {
            Write-At -X 2 -Y $maxY -Text ("  Buscar: $searchText" + ' ' * ($w - 14 - $searchText.Length)) -Fg Cyan
        } elseif ($showFilter) {
            $filterStr = "  Filtro: [I]$(if($filterTypes.INFO){'+'}else{'-'}) [W]$(if($filterTypes.WARN){'+'}else{'-'}) [E]$(if($filterTypes.ERR){'+'}else{'-'})  [Enter] aplicar"
            Write-At -X 2 -Y $maxY -Text $filterStr.PadRight($w - 2) -Fg Cyan
        } else {
            Write-At -X 2 -Y $maxY -Text (' ' * ($w - 2))
        }
        $hints = @("^v Scroll", "PgUp/PgDn Pagina", "/ Buscar", "F Filtro", "Esc Volver")
        Write-StatusBar -Hints $hints
        $key = Read-Key
        switch ($key.Action) {
            'Up' { if ($scrollPos -gt 0) { $scrollPos-- } }
            'Down' { if ($scrollPos -lt $filteredTotal - 1) { $scrollPos++ } }
            'PageUp' { $scrollPos = [Math]::Max(0, $scrollPos - $contentH) }
            'PageDown' { $scrollPos = [Math]::Min($filteredTotal - 1, $scrollPos + $contentH) }
            'Home' { $scrollPos = 0 }
            'End' { $scrollPos = [Math]::Max(0, $filteredTotal - 1) }
            'Escape' {
                if ($showSearch) { $showSearch = $false; $searchText = ''; $searchMatches = @(); $searchIdx = -1 }
                elseif ($showFilter) { $showFilter = $false }
                else { return }
            }
            'F1' { $showSearch = $true; $showFilter = $false }
            'F2' { }
            default {
                if ($key.Action -eq 'Char') {
                    $ch = $key.Char.ToString()
                    if ($showSearch) {
                        if ($ch -match '[ -~]') {
                            $searchText += $ch
                            if ($searchText) {
                                $pattern = [regex]::Escape($searchText)
                                $searchMatches = @()
                                for ($si = 0; $si -lt $filtered.Count; $si++) {
                                    if ($filtered[$si] -match $pattern) { $searchMatches += $si }
                                }
                                $searchIdx = 0
                                if ($searchMatches.Count -gt 0) { $scrollPos = $searchMatches[0] }
                            }
                        }
                    } elseif ($showFilter) {
                        $cu = $ch.ToUpper()
                        if ($cu -eq 'I') { $filterTypes.INFO = -not $filterTypes.INFO }
                        elseif ($cu -eq 'W') { $filterTypes.WARN = -not $filterTypes.WARN }
                        elseif ($cu -eq 'E') { $filterTypes.ERR = -not $filterTypes.ERR }
                    } else {
                        switch ($cu) {
                            '/' { $showSearch = $true; $searchText = ''; $searchMatches = @(); $searchIdx = -1 }
                            'F' { $showFilter = $true; $showSearch = $false }
                            'n' {
                                if ($searchMatches.Count -gt 0) {
                                    $searchIdx = ($searchIdx + 1) % $searchMatches.Count
                                    $scrollPos = $searchMatches[$searchIdx]
                                }
                            }
                            'N' {
                                if ($searchMatches.Count -gt 0) {
                                    $searchIdx = ($searchIdx - 1 + $searchMatches.Count) % $searchMatches.Count
                                    $scrollPos = $searchMatches[$searchIdx]
                                }
                            }
                            'g' {
                                $input = Show-TUIInput -Title 'Ir a linea' -Message "Linea (1-$filteredTotal):" -Prompt 'Linea'
                                if ($input) {
                                    $ln = 0
                                    if ([int]::TryParse($input, [ref]$ln) -and $ln -ge 1 -and $ln -le $filteredTotal) {
                                        $scrollPos = $ln - 1
                                    }
                                }
                            }
                            'G' { $scrollPos = [Math]::Max(0, $filteredTotal - 1) }
                        }
                    }
                }
            }
        }
    } while ($true)
}

#endregion

#region Detection

function Test-TUIAvailable {
    if ($Host.Name -match 'Windows PowerShell ISE|Visual Studio') { return $false }
    try {
        $size = $Host.UI.RawUI.WindowSize
        if ($size.Width -lt 60 -or $size.Height -lt 12) { return $false }
    } catch { return $false }
    return $true
}

#endregion
