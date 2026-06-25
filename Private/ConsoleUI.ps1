# Zeus v5.0 — Private/ConsoleUI.ps1
# Hacker-style UI system for Zeus Security Utilities

function Get-ZeusWidth {
    $w = 80
    try { $w = $Host.UI.RawUI.WindowSize.Width } catch {}
    return [Math]::Max(60, [Math]::Min(120, $w))
}

function Write-ZeusDivider {
    param([string]$Char = '▓')
    $w = Get-ZeusWidth
    Write-Host ($Char * $w) -ForegroundColor DarkGray
}

function Write-ZeusHeader {
    Clear-Host
    [Console]::OutputEncoding = [System.Text.Encoding]::UTF8

    $w = Get-ZeusWidth
    Write-Host ("▓" * $w) -ForegroundColor DarkGray

    Write-Host @"

                      ▒███████▒▓█████  █    ██   ██████                      z$$$$P
                      ▒ ▒ ▒ ▄▀░▓█   ▀  ██  ▓██▒▒██    ▒                     d$$$$"
                      ░ ▒ ▄▀▒░ ▒███   ▓██  ▒██░░ ▓██▄                      .$$$$$
                        ▄▀▒   ░▒▓█  ▄ ▓▓█  ░██░  ▒   ██▒                  z$$$$$
                      ▒███████▒░▒████▒▒▒█████▓ ▒██████▒▒                 z$$$$P
                      ░▒▒ ▓░▒░▒░░ ▒░ ░░▒▓▒ ▒ ▒ ▒ ▒▓▒ ▒ ░                d$$$$$$$$$$"
                      ░░▒ ▒ ░ ▒ ░ ░  ░░░▒░ ░ ░ ░ ░▒  ░ ░               *******$$$
                      ░ ░ ░ ░ ░   ░    ░░░ ░ ░ ░  ░  ░                      .$$$
                        ░ ░       ░  ░   ░           ░                     .$$"
                      ░                                                   4$P"
                    🔐 UTILIDADES DE SEGURIDAD v5.0 🔐                   z$"
                         Desarrollado por Skydope                       zP
"@ -ForegroundColor Green

    Write-Host ("▓" * $w) -ForegroundColor DarkGray
}

function Write-ZeusStatus {
    param(
        [Parameter(Position = 0)]
        [ValidateSet('OK', 'ERR', 'WARN', 'INFO', 'WAIT')]
        [string]$Type = 'INFO',
        [Parameter(Position = 1)]
        [string]$Message
    )

    $color = switch ($Type) {
        'OK'   { 'Green' }
        'ERR'  { 'Red' }
        'WARN' { 'Yellow' }
        'INFO' { 'Cyan' }
        'WAIT' { 'Yellow' }
    }

    $prefix = switch ($Type) {
        'OK'   { '>> OK' }
        'ERR'  { '>> ERR' }
        'WARN' { '>> WARN' }
        'INFO' { '>>' }
        'WAIT' { '>> ...' }
    }

    Write-Host "  $prefix $Message" -ForegroundColor $color
}

function Show-ZeusProgress {
    param(
        [int]$Current,
        [int]$Total,
        [string]$Message = '',
        [int]$BarSize = 30
    )

    if ($Total -le 0) { return }

    $percent = [math]::Min(100, [math]::Max(0, ($Current / $Total) * 100))
    $filled = [math]::Floor(($Current / $Total) * $BarSize)
    $empty = $BarSize - $filled

    $bar = "█" * $filled + "░" * $empty
    $msg = if ($Message) { " $Message" } else { "" }

    Write-Host "`r  >> [$bar] $($percent.ToString('0'))%$msg" -NoNewline -ForegroundColor Yellow

    if ($Current -ge $Total) { Write-Host "" }
}

function Write-ZeusMenu {
    param(
        [string]$Title,
        [array]$Options,
        [string]$Prompt = '>> Opcion'
    )

    if ($Title) {
        Write-Host "`n  >> $Title" -ForegroundColor Cyan
        Write-Host ''
    }

    foreach ($opt in $Options) {
        Write-Host "  $opt" -ForegroundColor Cyan
    }

    Write-Host ''
}

function Write-ZeusFooter {
    param([string[]]$Hints)

    $w = Get-ZeusWidth
    Write-Host ("▓" * $w) -ForegroundColor DarkGray
    foreach ($hint in $Hints) {
        Write-Host "  $hint" -ForegroundColor DarkGray
    }
    Write-Host ("▓" * $w) -ForegroundColor DarkGray
}

function Read-ZeusOption {
    param(
        [string]$Prompt = '>> Opcion',
        [int]$Min = $null,
        [int]$Max = $null,
        [array]$Valid = $null,
        [string]$ExitKey = 'q'
    )

    $raw = Read-Host "  $Prompt"
    if ($raw -eq $ExitKey) { return 'EXIT' }

    if ($null -ne $Valid) {
        if ($Valid -contains $raw) { return $raw }
        return $null
    }

    if ($null -ne $Min -and $null -ne $Max) {
        $parsed = 0
        if ([int]::TryParse($raw, [ref]$parsed)) {
            if ($parsed -ge $Min -and $parsed -le $Max) { return $raw }
        }
        return $null
    }

    return $raw
}

function Wait-ZeusKey {
    param([string]$Message = 'Presione Enter para continuar')
    Write-Host "  >> $Message " -NoNewline -ForegroundColor DarkGray
    $null = Read-Host
}

function Write-ZeusTable {
    param(
        [string]$Title,
        [array]$Rows
    )

    if ($Title) {
        Write-Host "`n  >> $Title" -ForegroundColor White
        Write-Host ''
    }

    foreach ($row in $Rows) {
        Write-Host "  $row" -ForegroundColor Gray
    }

    Write-Host ''
}
