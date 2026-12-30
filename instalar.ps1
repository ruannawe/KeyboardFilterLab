#requires -Version 5.1
param()

$ErrorActionPreference = 'Stop'
$serviceName = 'KeyboardFilterLab'
$displayName = 'Keyboard Filter Laboratory'
$classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4D36E96B-E325-11CE-BFC1-08002BE10318}'
$sourceDriver = Join-Path $PSScriptRoot 'KeyboardFilterLab.sys'
$targetDriver = Join-Path $env:SystemRoot 'System32\drivers\KeyboardFilterLab.sys'
$catalog = Join-Path $PSScriptRoot 'KeyboardFilterLab.cat'
$inf = Join-Path $PSScriptRoot 'KeyboardFilterLab.inf'
$backupDriver = Join-Path $env:TEMP "KeyboardFilterLab.$PID.backup.sys"

foreach ($file in @($sourceDriver, $catalog, $inf)) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
        throw "Arquivo necessario ausente: $file"
    }
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Execute este instalador como administrador.'
}

$classKeyObject = Get-Item -LiteralPath $classKey -ErrorAction Stop
if ($classKeyObject.GetValueKind('UpperFilters') -ne [Microsoft.Win32.RegistryValueKind]::MultiString) {
    throw 'UpperFilters nao possui o tipo REG_MULTI_SZ.'
}

$oldFilters = @($classKeyObject.GetValue('UpperFilters'))
if ($oldFilters.Count -eq 0 -or $oldFilters -notcontains 'kbdclass') {
    throw 'A configuracao de UpperFilters esta invalida ou sem kbdclass.'
}
$oldFilters | Set-Content -LiteralPath (Join-Path $PSScriptRoot 'UpperFilters-antes-da-instalacao.txt') -Encoding Unicode

$serviceExisted = $null -ne (Get-Service -Name $serviceName -ErrorAction SilentlyContinue)
$driverExisted = Test-Path -LiteralPath $targetDriver -PathType Leaf
$filtersChanged = $false
$installFailed = $false
$rollbackCompleted = $false

if ($driverExisted) {
    Copy-Item -LiteralPath $targetDriver -Destination $backupDriver -Force
}

try {
    $needsCopy = $true
    if ($driverExisted) {
        $sourceHash = (Get-FileHash -LiteralPath $sourceDriver -Algorithm SHA256).Hash
        $targetHash = (Get-FileHash -LiteralPath $targetDriver -Algorithm SHA256).Hash
        $needsCopy = $sourceHash -ne $targetHash
    }

    if ($needsCopy) {
        Write-Host 'Instalando o arquivo do driver...'
        Copy-Item -LiteralPath $sourceDriver -Destination $targetDriver -Force
    }
    else {
        Write-Host 'O arquivo do driver ja esta atualizado.'
    }

    if (-not $serviceExisted) {
        Write-Host 'Criando o servico do driver...'
        & sc.exe create $serviceName binPath= $targetDriver type= kernel start= demand error= normal DisplayName= $displayName | Out-Host
        if ($LASTEXITCODE -ne 0) {
            throw "sc.exe create retornou codigo $LASTEXITCODE."
        }
    }

    $service = Get-Service -Name $serviceName -ErrorAction Stop
    if ($service.Status -ne 'Running') {
        Write-Host 'Testando a inicializacao do driver antes de habilitar o filtro...'
        & sc.exe start $serviceName | Out-Host
        if ($LASTEXITCODE -ne 0) {
            throw "O teste de inicializacao retornou codigo $LASTEXITCODE."
        }
    }

    # Rele a lista imediatamente antes da gravacao para preservar alteracoes concorrentes.
    $currentFilters = @((Get-ItemProperty -LiteralPath $classKey -Name UpperFilters).UpperFilters)
    $newFilters = @($serviceName)
    $newFilters += @($currentFilters | Where-Object { $_ -and $_ -ine $serviceName })
    $expectedFiltersText = [string]::Join('|', $newFilters)

    Write-Host 'Atualizando UpperFilters antes de kbdclass e preservando os demais filtros...'
    Set-ItemProperty -LiteralPath $classKey -Name UpperFilters -Value ([string[]]$newFilters)
    $filtersChanged = $true

    $installedFilters = @((Get-ItemProperty -LiteralPath $classKey -Name UpperFilters).UpperFilters)
    $installedFiltersText = [string]::Join('|', $installedFilters)
    if ($installedFiltersText -ne $expectedFiltersText) {
        throw 'UpperFilters nao corresponde exatamente a configuracao esperada.'
    }
    if ($installedFilters -notcontains 'kbdclass') {
        throw 'kbdclass nao foi preservado durante a instalacao.'
    }
    if ($null -eq (Get-Service -Name $serviceName -ErrorAction SilentlyContinue)) {
        throw 'A criacao do servico nao foi confirmada.'
    }

    $captureTask = Join-Path $PSScriptRoot 'capturar.cmd'
    if (-not (Test-Path -LiteralPath $captureTask -PathType Leaf)) {
        throw 'capturar.cmd nao foi encontrado no pacote.'
    }
    Write-Host 'Agendando captura automatica como SYSTEM em todos os boots...'
    $taskAction = '"{0}"' -f $captureTask
    & schtasks.exe /Create /TN KeyboardFilterLabCapture /SC ONSTART /RU SYSTEM /RL HIGHEST /TR $taskAction /F | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "Agendamento da captura retornou codigo $LASTEXITCODE."
    }
    & schtasks.exe /Run /TN KeyboardFilterLabCapture | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "Inicio da captura agendada retornou codigo $LASTEXITCODE."
    }

    Write-Host 'Agendando vigilancia da captura para reinicia-la se for interrompida...'
    & schtasks.exe /Create /TN KeyboardFilterLabCaptureWatchdog /SC MINUTE /MO 1 /RU SYSTEM /RL HIGHEST /TR $taskAction /F | Out-Host
    if ($LASTEXITCODE -ne 0) {
        throw "Agendamento da vigilancia retornou codigo $LASTEXITCODE."
    }

    Write-Host 'Instalacao concluida. Reinicie o Windows para carregar o driver.' -ForegroundColor Green
}
catch {
    $installFailed = $true
    Write-Host 'Falha na instalacao; restaurando o estado anterior...' -ForegroundColor Red

    try {
        if ($filtersChanged) {
            $rollbackFilters = @((Get-ItemProperty -LiteralPath $classKey -Name UpperFilters).UpperFilters)
            $rollbackFilters = @($rollbackFilters | Where-Object { $_ -and $_ -ine $serviceName })
            Set-ItemProperty -LiteralPath $classKey -Name UpperFilters -Value ([string[]]$rollbackFilters) -ErrorAction Stop
        }
        if (-not $serviceExisted) {
            & sc.exe delete $serviceName | Out-Null
            if ($LASTEXITCODE -ne 0 -and $LASTEXITCODE -ne 1072) {
                throw "Rollback do servico falhou com codigo $LASTEXITCODE."
            }
        }
        if ($driverExisted -and (Test-Path -LiteralPath $backupDriver)) {
            Copy-Item -LiteralPath $backupDriver -Destination $targetDriver -Force -ErrorAction Stop
        }
        elseif (-not $driverExisted -and (Test-Path -LiteralPath $targetDriver)) {
            Remove-Item -LiteralPath $targetDriver -Force -ErrorAction Stop
        }

        $rollbackCompleted = $true
    }
    catch {
        Write-Host "Rollback incompleto. O backup foi mantido em: $backupDriver" -ForegroundColor Yellow
    }

    throw
}
finally {
    if (-not $installFailed -or $rollbackCompleted) {
        Remove-Item -LiteralPath $backupDriver -Force -ErrorAction SilentlyContinue
    }
}
