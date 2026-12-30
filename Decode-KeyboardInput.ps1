#requires -Version 5.1
param(
    [Parameter(Mandatory = $true)]
    [string]$EtlPath,
    [string]$PdbPath,
    [string]$OutputTextPath,
    [string]$DumpPath,
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'
$traceFmt = 'C:\Program Files (x86)\Windows Kits\10\bin\10.0.26100.0\x64\tracefmt.exe'
$decodedPath = Join-Path $env:TEMP "KeyboardFilterLab-decoded-$PID.txt"

if ([string]::IsNullOrEmpty($DumpPath)) {
    if ([string]::IsNullOrWhiteSpace($PdbPath)) {
        if ([string]::IsNullOrWhiteSpace($PSScriptRoot)) {
            $PdbPath = 'C:\Users\defaultuser0\prj\KeyboardFilterLab\x64\Release\KeyboardFilterLab.pdb'
        }
        else {
            $PdbPath = Join-Path $PSScriptRoot 'KeyboardFilterLab.pdb'
        }
    }

    if (-not (Test-Path -LiteralPath $PdbPath -PathType Leaf)) {
        $buildPdb = 'C:\Users\defaultuser0\prj\KeyboardFilterLab\x64\Release\KeyboardFilterLab.pdb'
        if (Test-Path -LiteralPath $buildPdb -PathType Leaf) {
            $PdbPath = $buildPdb
        }
    }

    if (-not (Test-Path -LiteralPath $EtlPath -PathType Leaf)) {
        throw "Arquivo ETL nao encontrado: $EtlPath"
    }
    if (-not (Test-Path -LiteralPath $PdbPath -PathType Leaf)) {
        throw "Arquivo PDB nao encontrado: $PdbPath"
    }

    if ($Quiet) {
        & $traceFmt $EtlPath -pdb $PdbPath -o $decodedPath *> $null
    }
    else {
        & $traceFmt $EtlPath -pdb $PdbPath -o $decodedPath | Out-Host
    }
    if ($LASTEXITCODE -ne 0) {
        throw "tracefmt retornou codigo $LASTEXITCODE."
    }
}
else {
    if (-not (Test-Path -LiteralPath $DumpPath -PathType Leaf)) {
        throw "Arquivo DumpPath nao encontrado: $DumpPath"
    }
    $decodedPath = $DumpPath
}

$keyMap = @{
    0x01 = 'Esc'; 0x02 = '1'; 0x03 = '2'; 0x04 = '3'; 0x05 = '4'; 0x06 = '5'
    0x07 = '6'; 0x08 = '7'; 0x09 = '8'; 0x0A = '9'; 0x0B = '0'
    0x0C = '-'; 0x0D = '='; 0x0E = 'Backspace'; 0x0F = 'Tab'
    0x10 = 'q'; 0x11 = 'w'; 0x12 = 'e'; 0x13 = 'r'; 0x14 = 't'; 0x15 = 'y'
    0x16 = 'u'; 0x17 = 'i'; 0x18 = 'o'; 0x19 = 'p'; 0x1A = '['; 0x1B = ']'
    0x1C = 'Enter'; 0x1D = 'Ctrl'; 0x1E = 'a'; 0x1F = 's'; 0x20 = 'd'
    0x21 = 'f'; 0x22 = 'g'; 0x23 = 'h'; 0x24 = 'j'; 0x25 = 'k'; 0x26 = 'l'
    0x27 = ';'; 0x28 = "'"; 0x29 = '`'; 0x2A = 'LShift'; 0x2B = '\'
    0x2C = 'z'; 0x2D = 'x'; 0x2E = 'c'; 0x2F = 'v'; 0x30 = 'b'; 0x31 = 'n'
    0x32 = 'm'; 0x33 = ','; 0x34 = '.'; 0x35 = '/'; 0x36 = 'RShift'
    0x37 = '*'; 0x38 = 'Alt'; 0x39 = 'Space'; 0x3A = 'CapsLock'
    0x5B = '[LWin]'; 0x5C = '[RWin]'; 0x5D = '[Menu]'
    0x3B = '[F1]'; 0x3C = '[F2]'; 0x3D = '[F3]'; 0x3E = '[F4]'
    0x3F = '[F5]'; 0x40 = '[F6]'; 0x41 = '[F7]'; 0x42 = '[F8]'
    0x43 = '[F9]'; 0x44 = '[F10]'; 0x45 = '[F11]'; 0x46 = '[F12]'
    0x47 = '[NumLock]'; 0x48 = '[ScrollLock]'
    0x49 = '[Numpad7]'; 0x4A = '[Numpad8]'; 0x4B = '[Numpad9]'
    0x4C = '[Numpad-]'; 0x4D = '[Numpad4]'; 0x4E = '[Numpad5]'
    0x4F = '[Numpad6]'; 0x50 = '[Numpad+]'; 0x51 = '[Numpad1]'
    0x52 = '[Numpad2]'; 0x53 = '[Numpad3]'; 0x54 = '[Numpad0]'
    0x55 = '[Numpad.]'
    0xE047 = '[Home]'; 0xE048 = '[Up]'; 0xE049 = '[PageUp]'
    0xE04A = '[Left]'; 0xE04B = '[Right]'; 0xE04C = '[End]'
    0xE04D = '[Down]'; 0xE04E = '[PageDown]'; 0xE04F = '[Insert]'
    0xE050 = '[Delete]'
}

$shiftedMap = @{
    0x02 = '!'; 0x03 = '@'; 0x04 = '#'; 0x05 = '$'; 0x06 = '%'; 0x07 = '^'
    0x08 = '&'; 0x09 = '*'; 0x0A = '('; 0x0B = ')'; 0x0C = '_'; 0x0D = '+'
    0x1A = '{'; 0x1B = '}'; 0x27 = ':'; 0x28 = '"'; 0x29 = '~'; 0x2B = '|'
    0x33 = '<'; 0x34 = '>'; 0x35 = '?'
}

$shiftDown = $false
$capsLock = $false
$ctrlDown = $false
$altDown = $false
$text = [System.Text.StringBuilder]::new()

foreach ($line in Get-Content -LiteralPath $decodedPath) {
    if ($line -notmatch 'MakeCode=0x([0-9A-Fa-f]{4}) Flags=0x([0-9A-Fa-f]{4})') {
        continue
    }

    $makeCode = [Convert]::ToInt32($Matches[1], 16)
    $flags = [Convert]::ToInt32($Matches[2], 16)
    $isRelease = ($flags -band 1) -ne 0

    if ($makeCode -eq 0x2A -or $makeCode -eq 0x36) {
        $shiftDown = -not $isRelease
        continue
    }
    if ($makeCode -eq 0x3A) {
        if (-not $isRelease) {
            $capsLock = -not $capsLock
        }
        continue
    }
    if ($makeCode -eq 0x1D) {
        if (-not $isRelease) {
            [void]$text.Append('[Ctrl]')
        }
        $ctrlDown = -not $isRelease
        continue
    }
    if ($makeCode -eq 0x38) {
        if (-not $isRelease) {
            [void]$text.Append('[Alt]')
        }
        $altDown = -not $isRelease
        continue
    }
    if ($isRelease) {
        continue
    }
    if ($makeCode -eq 0x1C) {
        [void]$text.Append('[Enter]')
        [void]$text.AppendLine()
        continue
    }
    if ($makeCode -eq 0x0F) {
        [void]$text.Append('[Tab]')
        continue
    }
    if ($makeCode -eq 0x0E) {
        [void]$text.Append('[Backspace]')
        continue
    }
    if ($makeCode -eq 0x39) {
        [void]$text.Append(' ')
        continue
    }
    if (-not $keyMap.ContainsKey($makeCode)) {
        continue
    }

    $key = $keyMap[$makeCode]
    $keyText = $key
    if ($shiftDown -and $shiftedMap.ContainsKey($makeCode)) {
        $keyText = $shiftedMap[$makeCode]
    }
    elseif ($key.Length -eq 1 -and $key -match '^[a-z]$') {
        $uppercase = $shiftDown -xor $capsLock
        $keyText = $(if ($uppercase) { $key.ToUpperInvariant() } else { $key })
    }

    if ($ctrlDown) {
        [void]$text.Append("[Ctrl+$keyText]")
    }
    elseif ($altDown) {
        [void]$text.Append("[Alt+$keyText]")
    }
    else {
        [void]$text.Append($keyText)
    }
}

$result = $text.ToString()
if ($OutputTextPath) {
    $result | Set-Content -LiteralPath $OutputTextPath -Encoding Unicode
    if (-not $Quiet) {
        Write-Output "Texto salvo em: $OutputTextPath"
    }
}
else {
    Write-Output $result
}
