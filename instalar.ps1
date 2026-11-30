# Mapa de prompts: liga o registro automático das sessões do Claude Code no Windows.
#
# No PowerShell, com os valores do seu painel:
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/main/instalar.ps1))) -Url 'URL' -Chave 'CHAVE' -Token 'TOKEN'
# Para desligar:
#   & ([scriptblock]::Create((irm https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/main/instalar.ps1))) -Remover
#
# O hook roda no Git Bash, que o Claude Code usa no Windows.
param(
  [string]$Url = $env:MAPA_URL,
  [string]$Chave = $env:MAPA_CHAVE,
  [string]$Token = $env:MAPA_TOKEN,
  [string]$Base = $(if ($env:MAPA_BASE) { $env:MAPA_BASE } else { 'https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/main' }),
  [string]$HookArquivo = $env:MAPA_HOOK_ARQUIVO,
  [switch]$Remover
)
$ErrorActionPreference = 'Stop'
# Windows PowerShell 5.1: força TLS 1.2 nos downloads e evita que listas virem {"value":[...],"Count":n} no JSON.
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch {}
if ($PSVersionTable.PSVersion.Major -lt 6) { Remove-TypeData System.Array -ErrorAction SilentlyContinue }

$claudeDir = if ($env:CLAUDE_CONFIG_DIR) { $env:CLAUDE_CONFIG_DIR } else { Join-Path $HOME '.claude' }
$dir = Join-Path $claudeDir 'mapa-de-prompts'
$hook = Join-Path $dir 'mapa-hook.sh'
$conf = Join-Path $claudeDir 'mapa-de-prompts.conf'
$settings = Join-Path $claudeDir 'settings.json'
$marca = 'mapa-de-prompts/mapa-hook.sh'
$utf8 = New-Object System.Text.UTF8Encoding $false

function Falhar([string]$texto) { throw "Mapa de prompts: $texto" }

function Ajustar-Settings([bool]$instalar) {
  New-Item -ItemType Directory -Force -Path $claudeDir | Out-Null
  $dados = [ordered]@{}
  if (Test-Path $settings) {
    $texto = [System.IO.File]::ReadAllText($settings).TrimStart([char]0xFEFF)
    if ($texto.Trim()) {
      try { $lido = $texto | ConvertFrom-Json } catch { Falhar "o arquivo $settings não é um JSON válido; corrija-o e rode de novo." }
      foreach ($p in $lido.PSObject.Properties) { $dados[$p.Name] = $p.Value }
    }
    Copy-Item $settings "$settings.antes-do-mapa" -Force
  }
  $hooks = [ordered]@{}
  if ($dados.Contains('hooks') -and $dados['hooks']) {
    foreach ($p in $dados['hooks'].PSObject.Properties) { $hooks[$p.Name] = $p.Value }
  }
  foreach ($evento in @($hooks.Keys)) {
    $grupos = @($hooks[$evento])
    $novos = @()
    foreach ($grupo in $grupos) {
      if ($grupo -and $grupo.PSObject.Properties['hooks']) {
        $todos = @($grupo.hooks)
        $restantes = @($todos | Where-Object { -not ($_.PSObject.Properties['command'] -and "$($_.command)".Contains($marca)) })
        if ($restantes.Count -gt 0 -or $todos.Count -eq 0) {
          $copia = [ordered]@{}
          foreach ($p in $grupo.PSObject.Properties) { $copia[$p.Name] = $p.Value }
          $copia['hooks'] = $restantes
          $novos += [pscustomobject]$copia
        }
      } else { $novos += $grupo }
    }
    if ($novos.Count -gt 0) { $hooks[$evento] = $novos } else { $hooks.Remove($evento) }
  }
  if ($instalar) {
    $caminho = $hook -replace '\\', '/'
    $comando = "bash `"$caminho`""
    foreach ($par in @(@('UserPromptSubmit', ''), @('PreToolUse', '*'), @('Notification', ''), @('Stop', ''), @('SessionStart', ''), @('SessionEnd', ''))) {
      $grupo = [ordered]@{}
      if ($par[1]) { $grupo['matcher'] = $par[1] }
      $grupo['hooks'] = @([ordered]@{ type = 'command'; command = $comando; timeout = 10 })
      $lista = @()
      if ($hooks.Contains($par[0])) { $lista = @($hooks[$par[0]]) }
      $hooks[$par[0]] = $lista + @([pscustomobject]$grupo)
    }
  }
  if ($hooks.Count -gt 0) { $dados['hooks'] = [pscustomobject]$hooks } else { $dados.Remove('hooks') }
  $json = [pscustomobject]$dados | ConvertTo-Json -Depth 32
  [System.IO.File]::WriteAllText("$settings.tmp", $json + "`n", $utf8)
  Move-Item "$settings.tmp" $settings -Force
}

if ($Remover) {
  Ajustar-Settings $false
  Remove-Item -Recurse -Force $dir, $conf -ErrorAction SilentlyContinue
  Write-Host 'Mapa de prompts: registro automático desligado. As sessões abertas a partir de agora não serão mais registradas.'
  return
}

$Url = "$Url".TrimEnd('/')
if ($Url -notmatch '^(https://|http://localhost|http://127\.0\.0\.1)') { Falhar 'informe -Url (https://...supabase.co), -Chave e -Token.' }
if (-not $Token) { Falhar 'faltou o -Token do Mapa de prompts.' }

New-Item -ItemType Directory -Force -Path $dir | Out-Null
if ($HookArquivo) { $conteudo = [System.IO.File]::ReadAllText($HookArquivo) }
else {
  try { $conteudo = (Invoke-WebRequest -UseBasicParsing "$Base/plugin/hooks/mapa-hook.sh").Content } catch { Falhar "não consegui baixar o hook de $Base." }
  if ($conteudo -is [byte[]]) { $conteudo = $utf8.GetString($conteudo) }
}
if (-not "$conteudo".Contains('mapa_evento')) { Falhar 'o arquivo baixado não parece ser o hook do Mapa de prompts.' }
# O Git Bash precisa de quebras de linha no formato Unix.
[System.IO.File]::WriteAllText($hook, ("$conteudo" -replace "`r`n", "`n"), $utf8)
[System.IO.File]::WriteAllText($conf, "MAPA_URL=$Url`nMAPA_CHAVE=$Chave`nMAPA_TOKEN=$Token`n", $utf8)

Ajustar-Settings $true

$cabecalhos = @{ 'Content-Type' = 'application/json' }
if ($Chave) { $cabecalhos['apikey'] = $Chave }
if ($Chave -like 'eyJ*') { $cabecalhos['Authorization'] = "Bearer $Chave" }
$corpo = @{ p_token = $Token } | ConvertTo-Json -Compress
try {
  Invoke-RestMethod -Method Post -Uri "$Url/rest/v1/rpc/mapa_preferencias" -Headers $cabecalhos -Body $corpo -TimeoutSec 10 | Out-Null
  $resultado = 'OK'
} catch {
  $codigo = $null
  try { $codigo = [int]$_.Exception.Response.StatusCode } catch {}
  $resultado = switch ($codigo) {
    { $_ -in 401, 403 } { 'recusada (confira a chave e o token)'; break }
    404 { 'o banco não tem as funções do Mapa (rode o supabase/setup.sql)'; break }
    default { 'sem resposta (rede bloqueada ou URL errada)' }
  }
}

Write-Host 'Mapa de prompts: registro automático ligado.'
Write-Host "  Hook: $hook"
Write-Host "  Configuração do Claude Code: $settings"
Write-Host "  Conexão com o painel: $resultado"
Write-Host 'Vale para as sessões do Claude Code abertas a partir de agora.'
