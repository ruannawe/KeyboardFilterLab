#requires -Version 5.1
param()

$ErrorActionPreference = 'Stop'
$serviceName = 'KeyboardFilterLab'
$classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4D36E96B-E325-11CE-BFC1-08002BE10318}'
$targetDriver = Join-Path $env:SystemRoot 'System32\drivers\KeyboardFilterLab.sys'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Execute este removedor como administrador.'
}

& schtasks.exe /Delete /TN KeyboardFilterLabCapture /F 2>$null | Out-Null
& schtasks.exe /Delete /TN KeyboardFilterLabCaptureWatchdog /F 2>$null | Out-Null
& logman.exe stop KeyboardFilterLab 2>$null | Out-Null
& logman.exe delete KeyboardFilterLab 2>$null | Out-Null

$classKeyObject = Get-Item -LiteralPath $classKey -ErrorAction Stop
if ($classKeyObject.GetValueKind('UpperFilters') -ne [Microsoft.Win32.RegistryValueKind]::MultiString) {
    throw 'UpperFilters nao possui o tipo REG_MULTI_SZ.'
}

$oldFilters = @($classKeyObject.GetValue('UpperFilters'))
if ($oldFilters.Count -eq 0 -or $oldFilters -notcontains 'kbdclass') {
    throw 'A configuracao de UpperFilters esta invalida ou sem kbdclass.'
}

# Rele a lista imediatamente antes da remocao para preservar alteracoes concorrentes.
$currentFilters = @((Get-ItemProperty -LiteralPath $classKey -Name UpperFilters).UpperFilters)
$newFilters = @($currentFilters | Where-Object { $_ -and $_ -ine $serviceName })
$expectedFiltersText = [string]::Join('|', $newFilters)

if ($newFilters.Count -eq 0) {
    Remove-ItemProperty -LiteralPath $classKey -Name UpperFilters -ErrorAction Stop
}
else {
    Set-ItemProperty -LiteralPath $classKey -Name UpperFilters -Value ([string[]]$newFilters)
}

$remainingFilters = @((Get-ItemProperty -LiteralPath $classKey -Name UpperFilters).UpperFilters)
$remainingFiltersText = [string]::Join('|', $remainingFilters)
if ($remainingFiltersText -ne $expectedFiltersText) {
    throw 'UpperFilters nao corresponde exatamente a configuracao esperada apos a remocao.'
}
if ($remainingFilters -notcontains 'kbdclass') {
    throw 'kbdclass nao foi preservado durante a remocao.'
}

if ($null -ne (Get-Service -Name $serviceName -ErrorAction SilentlyContinue)) {
    & sc.exe delete $serviceName | Out-Host
    if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 1072) {
        throw "sc.exe delete retornou codigo $LASTEXITCODE."
    }
}

try {
    Remove-Item -LiteralPath $targetDriver -Force -ErrorAction Stop
}
catch {
    Write-Host "O arquivo restante pode ser excluido apos reiniciar: $targetDriver" -ForegroundColor Yellow
}

$serviceStillPresent = $null -ne (Get-Service -Name $serviceName -ErrorAction SilentlyContinue)
$driverStillPresent = Test-Path -LiteralPath $targetDriver -PathType Leaf

if ($serviceStillPresent -or $driverStillPresent) {
    Write-Warning 'A configuracao de UpperFilters foi atualizada. Ainda existem componentes residuais. Verifique novamente apos reiniciar o Windows.'
}
else {
    Write-Host 'A entrada do filtro, o servico e o arquivo nao foram encontrados na verificacao final.' -ForegroundColor Green
}
