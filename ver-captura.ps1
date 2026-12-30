#requires -Version 5.1
<#
.SYNOPSIS
    Mostra no console as teclas capturadas pelo KeyboardFilterLab.

.DESCRIPTION
    Decodifica o ETL atual e imprime SOMENTE as teclas (sem o ruido do tracefmt).
    A sessao de captura continua rodando; execute novamente quando quiser ver o
    que foi digitado desde a ultima leitura. Nao precisa parar a sessao.

    Execute como ADMINISTRADOR (a pasta KbdSession e protegida).

.PARAMETER EtlPath
    Caminho do ETL. Se omitido, usa o arquivo fixo da captura automatica
    (KeyboardFilterLab_000001.etl). Se esse nao existir, pega o .etl mais
    recente da pasta KbdSession.

.EXAMPLE
    .\ver-captura.ps1
    & "C:\Users\ruann\prj\KeyboardFilterLab\ver-captura.ps1"
.EXAMPLE
    .\ver-captura.ps1 -EtlPath "C:\Windows\System32\LogFiles\WMI\KbdSession\KeyboardFilterLab_000002.etl"
#>
param(
    [string]$EtlPath
)
$ErrorActionPreference = 'Stop'

$decoder = Join-Path $PSScriptRoot 'Decode-KeyboardInput.ps1'
if (-not (Test-Path -LiteralPath $decoder)) {
    throw "Decode-KeyboardInput.ps1 nao encontrado em: $PSScriptRoot"
}

# Caminho padrao: arquivo fixo da captura automatica.
if (-not $EtlPath) {
    $EtlPath = 'C:\Windows\System32\LogFiles\WMI\KbdSession\KeyboardFilterLab_000001.etl'
}

# Se o padrao nao existir, usa o .etl mais recente da pasta.
if (-not (Test-Path -LiteralPath $EtlPath)) {
    $dir = Split-Path $EtlPath -Parent
    $latest = Get-ChildItem -LiteralPath $dir -Filter 'KeyboardFilterLab*.etl' -ErrorAction SilentlyContinue |
              Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($latest) {
        $EtlPath = $latest.FullName
    }
    else {
        throw "ETL nao encontrado em $dir. A sessao de captura esta ativa? Verifique com: logman query KeyboardFilterLab"
    }
}

# -Quiet suprime o ruido do tracefmt; sem -OutputTextPath, as teclas sao
# impressas direto no console.
& $decoder -EtlPath $EtlPath -Quiet
