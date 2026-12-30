# Instalação e uso do KeyboardFilterLab

O **KeyboardFilterLab** é um driver de teclado para Windows que registra `MakeCode`, `Flags` e `UnitId` usando WPP. A captura só ocorre durante uma sessão autorizada pelo usuário.

## Arquiteturas suportadas

| Arquitetura | Pacote |
|---|---|
| Windows x64 | `KeyboardFilterLab-x64.zip` |
| Windows ARM64 | `KeyboardFilterLab-arm64.zip` |

Use o pacote correspondente à arquitetura do Windows, não necessariamente ao processador.

## Instalação

1. Baixe ou copie o ZIP para a máquina Windows.
2. Clique com o botão direito no ZIP e selecione **Extrair Tudo...**.
3. Escolha uma pasta simples, como `C:\KeyboardFilterLab`.
4. Abra a pasta extraída.
5. Clique com o botão direito em **`instalar.cmd`** e selecione **Executar como administrador**.
6. Confirme o Controle de Conta de Usuário com **Sim**.
7. **Reinicie o Windows com o driver já instalado.** O callback é registrado durante a conexão inicial do teclado no boot.

O instalador preserva `kbdclass` e os demais filtros existentes. Se a inicialização do driver for bloqueada pela política de assinatura, o instalador interrompe o processo sem alterar `UpperFilters`.

## Captura automática

A instalação também cria a tarefa agendada **KeyboardFilterLabCapture**, executada como `SYSTEM` em cada boot. Ela inicia a captura automaticamente e usa o arquivo fixo `C:\Windows\System32\LogFiles\WMI\KbdSession\KeyboardFilterLab.etl`. Ao iniciar uma nova sessão, o arquivo anterior é substituído.

Para interromper a captura manualmente:

```bat
logman stop KeyboardFilterLab
logman delete KeyboardFilterLab
```

Para reiniciar a captura automaticamente agendada:

```bat
schtasks /Run /TN KeyboardFilterLabCapture
```

Também existe a tarefa **KeyboardFilterLabCaptureWatchdog**, que verifica a cada minuto se a captura está ativa e a reinicia se tiver sido interrompida. Se a sessão já estiver ativa, o arquivo não é reiniciado.

A desinstalação remove as duas tarefas e encerra a sessão WPP. A captura usa flush a cada 1 segundo para reduzir o atraso entre a digitação e a gravação no ETL.

## Captura de teclado

Abra um terminal como administrador e execute:

```bat
logman create trace KeyboardFilterLab -p "{a1d09466-3cc4-4df2-aef8-709d45c719ee}" 0xffffffff 0xff -o KeyboardFilterLab.etl -f bincirc -max 16
logman start KeyboardFilterLab
```

Digite uma sequência curta e depois execute:

```bat
logman stop KeyboardFilterLab
logman delete KeyboardFilterLab
```

O `logman` pode acrescentar `_000001` ao nome do arquivo. Se o ETL já existir, escolha outro nome ou apague o arquivo anterior antes de iniciar uma nova sessão.

## Conversão para texto

### Forma mais simples (recomendada)

Execute **como administrador**, a partir da pasta do projeto:

```powershell
.\ver-captura.ps1
```

Isso decodifica o ETL atual e mostra as teclas direto no console, **sem parar a
sessão de captura**. Execute novamente quando quiser ver o que foi digitado
desde a última leitura. O ruído do `tracefmt` é suprimido (parâmetro `-Quiet`
do `Decode-KeyboardInput.ps1`).

Para um ETL específico:

```powershell
.\ver-captura.ps1 -EtlPath "C:\Windows\System32\LogFiles\WMI\KbdSession\KeyboardFilterLab_000002.etl"
```

### Forma manual (equivalente)

Na mesma pasta dos arquivos extraídos, execute:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Users\defaultuser0\prj\KeyboardFilterLab\Decode-KeyboardInput.ps1" -EtlPath "C:\Users\defaultuser0\prj\KeyboardFilterLab\KeyboardFilterLabFinal_000001.etl" -OutputTextPath "C:\Users\defaultuser0\prj\KeyboardFilterLab\TextoCapturado.txt"
```

Use caminhos absolutos quando os arquivos estiverem em outra pasta. O `Decode-KeyboardInput.ps1` usa o `KeyboardFilterLab.pdb` incluído no pacote para decodificar os eventos. Substitua os caminhos de exemplo pelo caminho real do ETL gerado pelo `logman`.

### Exemplo completo validado

Nesta máquina, o comando completo é:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Users\defaultuser0\prj\KeyboardFilterLab\Decode-KeyboardInput.ps1" `
  -EtlPath "C:\Windows\System32\LogFiles\WMI\KbdSession\KeyboardFilterLab_000001.etl" `
  -OutputTextPath "C:\Windows\System32\LogFiles\WMI\KbdSession\TextoCapturado.txt"
```

Em outra máquina, substitua `C:\Users\defaultuser0\prj\KeyboardFilterLab` pela pasta onde o pacote foi extraído e informe o nome real do ETL gerado pelo `logman`.

O conversor trata letras, números, espaço, Shift e Caps Lock. Tab é exibido como `[Tab]`. O Backspace é exibido como `[Backspace]`, preservando o texto já capturado. Ctrl e Alt são exibidos como `[Ctrl]` e `[Alt]`; combinações como Ctrl+W aparecem como `[Ctrl+w]`. Enter aparece como `[Enter]`, seguido da quebra de linha. As teclas Windows são exibidas como `[LWin]` e `[RWin]`, e o menu de contexto como `[Menu]`. F1–F12, setas, Home, End, PageUp/PageDown, Insert, Delete e o teclado numérico também são exibidos entre colchetes. Outras teclas especiais podem ser analisadas pelo scan code no ETL.

## Desinstalação

1. Execute **`desinstalar.cmd`** como administrador.
2. Confirme o UAC.
3. Reinicie o Windows para descarregar completamente o driver.

A desinstalação remove somente `KeyboardFilterLab` de `UpperFilters`, preservando `kbdclass` e os demais filtros.

## Arquivos do pacote

- `KeyboardFilterLab.sys`: driver do teclado.
- `KeyboardFilterLab.inf`: configuração do driver.
- `KeyboardFilterLab.cat`: catálogo de assinatura.
- `instalar.cmd` e `instalar.ps1`: instalação com verificações e rollback.
- `desinstalar.cmd` e `desinstalar.ps1`: remoção seletiva.
- `Decode-KeyboardInput.ps1`: conversor de ETL para texto.
- `KeyboardFilterLab.pdb`: símbolos usados pelo conversor.
- `LEIA-ME.txt`: instruções adicionais.

### Decodificar um recorte previamente filtrado (opcional)

O parametro -DumpPath permite decodificar um arquivo de eventos brutos
(formato tracefmt: MakeCode/Flags por linha) em vez de decodificar o ETL.
Uso tipico: filtrar periodos especificos do dump completo e gerar a
transcricao apenas do recorte desejado.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\KeyboardFilterLab\Decode-KeyboardInput.ps1" -EtlPath "x" -DumpPath "C:\recorte.txt" -OutputTextPath "C:\transcricao-recorte.txt"
```