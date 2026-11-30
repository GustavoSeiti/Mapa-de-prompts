#!/usr/bin/env bash
# Mapa de prompts: liga o registro automático das sessões do Claude Code.
#
# No seu computador (macOS, Linux ou Git Bash no Windows), com os valores do seu painel:
#   curl -fsSL https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/main/instalar.sh | bash -s -- URL CHAVE TOKEN
#
# No script de configuração de um ambiente do Claude Code na nuvem:
#   curl -fsSL https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/main/instalar.sh | bash -s -- --nuvem
#   A URL e a chave vêm das variáveis MAPA_URL e MAPA_CHAVE do ambiente. O token vem de MAPA_TOKEN
#   ou de um segredo de rede do ambiente com o cabeçalho x-mapa-token.
#
# Para desligar:
#   curl -fsSL https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/main/instalar.sh | bash -s -- --remover
set -eu

BASE="${MAPA_BASE:-https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/main}"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
DIR="$CLAUDE_DIR/mapa-de-prompts"
HOOK="$DIR/mapa-hook.sh"
CONF="$CLAUDE_DIR/mapa-de-prompts.conf"
SETTINGS="$CLAUDE_DIR/settings.json"

modo=local
case "${1:-}" in
  --nuvem) modo=nuvem; shift ;;
  --remover) modo=remover; shift ;;
esac

falhar() { printf 'Mapa de prompts: %s\n' "$1" >&2; exit 1; }

# Junta (ou retira) os hooks do Mapa no settings.json, sem mexer no resto do arquivo.
ajustar_settings() {
  acao=$1
  comando="bash \"$HOOK\""
  mkdir -p "$CLAUDE_DIR"
  if command -v python3 >/dev/null 2>&1 && python3 -c 'import json' >/dev/null 2>&1; then
    python3 - "$SETTINGS" "$comando" "$acao" <<'PY'
import json, os, shutil, sys
caminho, comando, acao = sys.argv[1], sys.argv[2], sys.argv[3]
marca = "mapa-de-prompts/mapa-hook.sh"
eventos = [("UserPromptSubmit", None), ("PreToolUse", "*"), ("Notification", None),
           ("Stop", None), ("SessionStart", None), ("SessionEnd", None)]
dados = {}
if os.path.exists(caminho):
    with open(caminho, encoding="utf-8-sig") as f:
        texto = f.read()
    if texto.strip():
        try:
            dados = json.loads(texto)
        except ValueError as erro:
            sys.exit("o arquivo %s não é um JSON válido (%s); corrija-o e rode de novo." % (caminho, erro))
    shutil.copyfile(caminho, caminho + ".antes-do-mapa")
if not isinstance(dados, dict):
    sys.exit("o arquivo %s não contém um objeto JSON." % caminho)
hooks = dados.get("hooks") if isinstance(dados.get("hooks"), dict) else {}
for evento in list(hooks):
    grupos = hooks[evento]
    if not isinstance(grupos, list):
        continue
    novos = []
    for grupo in grupos:
        if isinstance(grupo, dict) and isinstance(grupo.get("hooks"), list):
            restantes = [h for h in grupo["hooks"] if not (isinstance(h, dict) and marca in str(h.get("command", "")))]
            if restantes or not grupo["hooks"]:
                novos.append(dict(grupo, hooks=restantes))
        else:
            novos.append(grupo)
    if novos:
        hooks[evento] = novos
    else:
        del hooks[evento]
if acao == "instalar":
    for evento, matcher in eventos:
        grupo = {"hooks": [{"type": "command", "command": comando, "timeout": 10}]}
        if matcher:
            grupo = {"matcher": matcher, "hooks": grupo["hooks"]}
        hooks.setdefault(evento, []).append(grupo)
if hooks:
    dados["hooks"] = hooks
else:
    dados.pop("hooks", None)
temporario = caminho + ".tmp"
with open(temporario, "w", encoding="utf-8") as f:
    json.dump(dados, f, ensure_ascii=False, indent=2)
    f.write("\n")
os.replace(temporario, caminho)
PY
  elif command -v node >/dev/null 2>&1; then
    node - "$SETTINGS" "$comando" "$acao" <<'JS'
const fs = require("fs");
const [caminho, comando, acao] = process.argv.slice(2);
const marca = "mapa-de-prompts/mapa-hook.sh";
const eventos = [["UserPromptSubmit"], ["PreToolUse", "*"], ["Notification"], ["Stop"], ["SessionStart"], ["SessionEnd"]];
let dados = {};
if (fs.existsSync(caminho)) {
  const texto = fs.readFileSync(caminho, "utf8").replace(/^﻿/, "");
  if (texto.trim()) {
    try { dados = JSON.parse(texto); } catch (erro) {
      console.error(`o arquivo ${caminho} não é um JSON válido (${erro.message}); corrija-o e rode de novo.`);
      process.exit(1);
    }
  }
  fs.copyFileSync(caminho, caminho + ".antes-do-mapa");
}
if (!dados || typeof dados !== "object" || Array.isArray(dados)) {
  console.error(`o arquivo ${caminho} não contém um objeto JSON.`);
  process.exit(1);
}
const hooks = dados.hooks && typeof dados.hooks === "object" && !Array.isArray(dados.hooks) ? dados.hooks : {};
for (const evento of Object.keys(hooks)) {
  if (!Array.isArray(hooks[evento])) continue;
  const novos = [];
  for (const grupo of hooks[evento]) {
    if (grupo && Array.isArray(grupo.hooks)) {
      const restantes = grupo.hooks.filter(h => !(h && String(h.command || "").includes(marca)));
      if (restantes.length || !grupo.hooks.length) novos.push({ ...grupo, hooks: restantes });
    } else novos.push(grupo);
  }
  if (novos.length) hooks[evento] = novos; else delete hooks[evento];
}
if (acao === "instalar") {
  for (const [evento, matcher] of eventos) {
    const lista = { hooks: [{ type: "command", command: comando, timeout: 10 }] };
    (hooks[evento] = hooks[evento] || []).push(matcher ? { matcher, ...lista } : lista);
  }
}
if (Object.keys(hooks).length) dados.hooks = hooks; else delete dados.hooks;
fs.writeFileSync(caminho + ".tmp", JSON.stringify(dados, null, 2) + "\n");
fs.renameSync(caminho + ".tmp", caminho);
JS
  else
    falhar "precisa de python3 ou node para editar $SETTINGS. Instale um deles, ou use o plugin (veja o README)."
  fi
}

if [ "$modo" = remover ]; then
  ajustar_settings remover
  rm -rf "$DIR" "$CONF"
  printf 'Mapa de prompts: registro automático desligado. As sessões abertas a partir de agora não serão mais registradas.\n'
  exit 0
fi

command -v curl >/dev/null 2>&1 || falhar "o curl não foi encontrado."

if [ "$modo" = local ]; then
  url="${1:-${MAPA_URL:-}}"
  chave="${2:-${MAPA_CHAVE:-}}"
  token="${3:-${MAPA_TOKEN:-}}"
  url=${url%/}
  case "$url" in
    https://*|http://localhost*|http://127.0.0.1*) ;;
    *) falhar "informe a URL do projeto (https://...supabase.co), a chave e o token, nessa ordem." ;;
  esac
  [ -n "$token" ] || falhar "faltou o token do Mapa de prompts."
else
  url="${MAPA_URL:-}"
  chave="${MAPA_CHAVE:-}"
  token="${MAPA_TOKEN:-}"
  url=${url%/}
fi

mkdir -p "$DIR"
if [ -n "${MAPA_HOOK_ARQUIVO:-}" ]; then
  cp "$MAPA_HOOK_ARQUIVO" "$HOOK.novo"
else
  curl -fsSL --retry 2 "$BASE/plugin/hooks/mapa-hook.sh" -o "$HOOK.novo" || falhar "não consegui baixar o hook de $BASE."
fi
grep -q 'mapa_evento' "$HOOK.novo" || falhar "o arquivo baixado não parece ser o hook do Mapa de prompts."
mv "$HOOK.novo" "$HOOK"
chmod 755 "$HOOK"

if [ "$modo" = local ]; then
  ( umask 077; printf 'MAPA_URL=%s\nMAPA_CHAVE=%s\nMAPA_TOKEN=%s\n' "$url" "$chave" "$token" > "$CONF" )
fi

ajustar_settings instalar

# Testa a conexão com o banco usando a mesma URL, chave e token do hook.
resultado="não testada (falta MAPA_URL)"
if [ -n "$url" ]; then
  cabecalhos=(-H "Content-Type: application/json")
  [ -n "$chave" ] && cabecalhos+=(-H "apikey: $chave")
  case "$chave" in eyJ*) cabecalhos+=(-H "Authorization: Bearer $chave") ;; esac
  corpo=$(printf '{"p_token":"%s"}' "${token:-definido-no-ambiente}")
  codigo=$(curl -s -o /dev/null -w '%{http_code}' --connect-timeout 5 --max-time 10 -X POST "$url/rest/v1/rpc/mapa_preferencias" "${cabecalhos[@]}" -d "$corpo" 2>/dev/null || true)
  case "$codigo" in
    200) resultado="OK" ;;
    401|403) resultado="recusada (confira a chave e o token)" ;;
    404) resultado="o banco não tem as funções do Mapa (rode o supabase/setup.sql)" ;;
    000|'') resultado="sem resposta (rede bloqueada ou URL errada)" ;;
    *) resultado="erro HTTP $codigo" ;;
  esac
fi

printf 'Mapa de prompts: registro automático ligado (%s).\n' "$modo"
printf '  Hook: %s\n  Configuração do Claude Code: %s\n  Conexão com o painel: %s\n' "$HOOK" "$SETTINGS" "$resultado"
printf 'Vale para as sessões do Claude Code abertas a partir de agora.\n'
