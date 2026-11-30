#!/usr/bin/env bash
# Mapa de prompts: envia os eventos desta sessão do Claude Code para o seu painel.
#
# É chamado pelos hooks do Claude Code (UserPromptSubmit, PreToolUse, Notification,
# Stop, SessionStart, SessionEnd) com o JSON do evento na entrada padrão.
# Silencioso de propósito: não escreve nada na saída, nunca bloqueia o Claude
# e sempre termina com código 0, mesmo sem configuração ou sem rede.
#
# Configuração, na ordem em que é procurada:
#   1. opções do plugin (CLAUDE_PLUGIN_OPTION_URL / _CHAVE / _TOKEN);
#   2. variáveis de ambiente MAPA_URL, MAPA_CHAVE e MAPA_TOKEN;
#   3. arquivo ~/.claude/mapa-de-prompts.conf (linhas MAPA_URL=..., MAPA_CHAVE=..., MAPA_TOKEN=...),
#      que o instalar.sh / instalar.ps1 cria.
# Na nuvem, o token pode ficar como segredo de rede do ambiente (cabeçalho x-mapa-token).

entrada=$(cat 2>/dev/null)
[ -n "$entrada" ] || exit 0

url="${CLAUDE_PLUGIN_OPTION_URL:-${CLAUDE_PLUGIN_OPTION_url:-${MAPA_URL:-}}}"
chave="${CLAUDE_PLUGIN_OPTION_CHAVE:-${CLAUDE_PLUGIN_OPTION_chave:-${MAPA_CHAVE:-}}}"
token="${CLAUDE_PLUGIN_OPTION_TOKEN:-${CLAUDE_PLUGIN_OPTION_token:-${MAPA_TOKEN:-}}}"
conf="${MAPA_CONFIG:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}/mapa-de-prompts.conf}"
if [ -f "$conf" ]; then
  while IFS= read -r linha || [ -n "$linha" ]; do
    linha=${linha%$'\r'}
    valor=${linha#*=}
    valor=${valor#\"}; valor=${valor%\"}; valor=${valor#\'}; valor=${valor%\'}
    case "$linha" in
      MAPA_URL=*) [ -n "$url" ] || url=$valor ;;
      MAPA_CHAVE=*) [ -n "$chave" ] || chave=$valor ;;
      MAPA_TOKEN=*) [ -n "$token" ] || token=$valor ;;
    esac
  done < "$conf"
fi

url=${url%/}
case "$url" in
  https://*|http://localhost*|http://127.0.0.1*) ;;
  *) exit 0 ;;
esac

# Primeiro valor de texto simples de um campo do JSON (ids, nomes de evento e de ferramenta).
campo() {
  printf '%s' "$entrada" | grep -o "\"$1\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" | head -n 1 | sed 's/.*"\([^"]*\)"$/\1/'
}

ev=$(campo hook_event_name)
sid=$(campo session_id)
case "$ev" in ''|*[!A-Za-z]*) exit 0 ;; esac
case "$sid" in ''|*[!A-Za-z0-9_.:-]*) exit 0 ;; esac

# Guarda, por sessão, quando foi o último envio e em que estado a sessão ficou,
# para mandar PreToolUse (atividade) no máximo a cada 2 minutos.
pasta="${TMPDIR:-/tmp}/mapa-de-prompts"
mkdir -p "$pasta" 2>/dev/null
marca="$pasta/$sid"
agora=$(date +%s)
ultimo=0; estado=
[ -f "$marca" ] && read -r ultimo estado 2>/dev/null < "$marca"
case "$ultimo" in ''|*[!0-9]*) ultimo=0 ;; esac

corpo=$entrada
case "$ev" in
  PreToolUse)
    if [ "$estado" = ativo ] && [ $((agora - ultimo)) -lt 120 ]; then exit 0; fi
    ferramenta=$(campo tool_name | tr -cd 'A-Za-z0-9_.:-' | cut -c1-80)
    # Não envia o conteúdo da ferramenta: só o nome, para marcar atividade.
    corpo="{\"hook_event_name\":\"PreToolUse\",\"session_id\":\"$sid\",\"tool_name\":\"$ferramenta\"}"
    novo_estado=ativo
    ;;
  UserPromptSubmit) novo_estado=ativo ;;
  Notification)
    tipo=$(campo notification_type)
    case "$tipo" in
      permission_prompt|elicitation_dialog) novo_estado=bloqueado ;;
      *) novo_estado=parado ;;
    esac
    ;;
  Stop|SessionStart|SessionEnd) novo_estado=parado ;;
  *) exit 0 ;;
esac

origem=local
[ "${CLAUDE_CODE_REMOTE:-}" = true ] && origem=nuvem
remota=$(printf '%s' "${CLAUDE_CODE_REMOTE_SESSION_ID:-}" | tr -cd 'A-Za-z0-9_')
case "$remota" in cse_*) ;; *) remota= ;; esac
onde=$(printf '%s' "${CLAUDE_CODE_ENTRYPOINT:-}" | tr -cd 'A-Za-z0-9_.-' | cut -c1-40)
maquina=
if [ "$origem" = local ]; then
  maquina=$( (hostname || uname -n) 2>/dev/null | head -n 1 | tr -cd 'A-Za-z0-9_.-' | cut -c1-60)
fi

# Sem token local, envia um marcador: na nuvem o proxy troca pelo segredo de rede do ambiente.
args=(-s -o /dev/null --connect-timeout 3 --max-time 6 -X POST "$url/rest/v1/rpc/mapa_evento"
  -H "Content-Type: application/json"
  -H "x-mapa-token: ${token:-definido-no-ambiente}"
  -H "x-mapa-origem: $origem")
[ -n "$chave" ] && args+=(-H "apikey: $chave")
case "$chave" in eyJ*) args+=(-H "Authorization: Bearer $chave") ;; esac
[ -n "$onde" ] && args+=(-H "x-mapa-onde: $onde")
[ -n "$remota" ] && args+=(-H "x-mapa-sessao: $remota")
[ -n "$maquina" ] && args+=(-H "x-mapa-maquina: $maquina")

printf '%s' "$corpo" | curl "${args[@]}" --data-binary @- >/dev/null 2>&1

if [ "$ev" = SessionEnd ]; then
  rm -f "$marca" 2>/dev/null
else
  printf '%s %s\n' "$agora" "$novo_estado" > "$marca" 2>/dev/null
fi
exit 0
