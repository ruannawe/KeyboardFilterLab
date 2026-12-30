#requires -Version 5.1
param()

$ErrorActionPreference = 'Stop'
$provider = '{a1d09466-3cc4-4df2-aef8-709d45c719ee}'
$directory = 'C:\Windows\System32\LogFiles\WMI\KbdSession'
New-Item -ItemType Directory -Path $directory -Force | Out-Null

$sessionStatus = & logman.exe query KeyboardFilterLab 2>$null
if ($sessionStatus -match 'Status:\s+Running') {
    exit 0
}

& logman.exe stop KeyboardFilterLab 2>$null | Out-Null
& logman.exe delete KeyboardFilterLab 2>$null | Out-Null

$etl = Join-Path $directory 'KeyboardFilterLab.etl'
$indexedEtl = Join-Path $directory 'KeyboardFilterLab_000001.etl'
if (Test-Path -LiteralPath $etl -PathType Leaf) {
    Remove-Item -LiteralPath $etl -Force
}
if (Test-Path -LiteralPath $indexedEtl -PathType Leaf) {
    Remove-Item -LiteralPath $indexedEtl -Force
}

& logman.exe create trace KeyboardFilterLab -p $provider 0xffffffff 0xff -o $etl -f bincirc -max 16 -ft 1
if ($LASTEXITCODE -ne 0) {
    throw "logman create retornou codigo $LASTEXITCODE."
}
& logman.exe start KeyboardFilterLab
if ($LASTEXITCODE -ne 0) {
    throw "logman start retornou codigo $LASTEXITCODE."
}
