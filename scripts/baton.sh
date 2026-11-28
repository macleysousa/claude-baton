#!/bin/bash
# baton: gera um resumo de passagem de bastão LEAD segundos antes do cache
# de prompt expirar por inatividade (TTL contado a partir do fim do último turno).
#   arm     (Stop)              → agenda o disparo
#   disarm  (UserPromptSubmit)  → cancela; a sessão voltou a ser usada.
#                                 /baton:pass com cache vencido → resumo por fora + conversa nova
#   fire <sid>                  → espera, confere se continua ociosa e gera o resumo
#   save      (skill pass) → salva o resumo lido do stdin (projeto = pasta atual)
#   load [id] (skill load) → imprime o resumo do id/caminho; sem id, lista os últimos
set -u
[ -n "${BATON_CHILD:-}" ] && exit 0   # o próprio `claude -p` do resumo não rearma

TTL="${BATON_TTL:-3600}"        # 3600 = cache de 1h; use 300 para o de 5 min
LEAD="${BATON_LEAD:-60}"
MODE="${BATON_MODE:-transcript}" # transcript | resume
MODEL="${BATON_MODEL:-haiku}"    # só no modo transcript
CLAUDE="${BATON_CLAUDE:-$(command -v claude || echo "$HOME/.local/bin/claude")}"
DIR="${BATON_DIR:-$HOME/.claude/baton}"
mkdir -p "$DIR/state"
PLUGIN=$(jq -r .name "$(dirname "$0")/../.claude-plugin/plugin.json" 2>/dev/null || echo baton)

PROMPT='Escreva um resumo de passagem de bastão desta sessão do Claude Code, para outra sessão continuar o trabalho sem perder contexto. Em Markdown, objetivo, com as seções: Objetivo; Decisões tomadas; Estado atual (feito / falta); Arquivos, comandos e caminhos relevantes; Problemas em aberto; Próximo passo. Não invente nada que não esteja no histórico.'

kill_pending() { pkill -f "baton.sh fire $1" 2>/dev/null; }
log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$DIR/baton.log"; }
# Pasta do projeto: o cwd inteiro vira um nome (/Users/x/app → -Users-x-app).
slug() { printf '%s' "$1" | tr -c 'A-Za-z0-9_-' '-'; }
project_dir() { printf '%s' "$DIR/projects/$(printf '%s' "$1" | tr -c 'A-Za-z0-9_-' '-')"; }

# Gera o resumo em $4 a partir da sessão $3 (transcript $1, pasta $2).
summarize() {
  if [ "$MODE" = resume ]; then
    # Reaproveita o cache ainda quente (só acerta se modelo/system prompt/tools baterem).
    (cd "$2" && BATON_CHILD=1 "$CLAUDE" -p --resume "$3" --fork-session "$PROMPT") > "$4"
  else
    jq -r 'select(.type=="user" or .type=="assistant")
      | .message.content as $c
      | (if ($c|type)=="string" then $c
         else ([$c[]? | select(.type=="text") | .text] | join("\n")) end) as $t
      | select($t != "") | "[\(.type)] \($t)"' "$1" \
    | tail -c "${BATON_MAX_CHARS:-200000}" \
    | BATON_CHILD=1 "$CLAUDE" -p --model "$MODEL" "$PROMPT" > "$4"
  fi
}

case "${1:-}" in
  arm|disarm)
    input=$(cat)
    sid=$(jq -r '.session_id' <<<"$input")
    [ -n "$sid" ] && [ "$sid" != null ] || exit 0
    kill_pending "$sid"
    if [ "$1" = disarm ]; then
      rm -f "$DIR/state/$sid"
      # /baton:pass com o cache já vencido: não manda nada ao modelo (reprocessaria todo
      # o contexto sem desconto). Usa o resumo automático (ou gera por fora) e abre
      # uma conversa nova com o comando de carregar. A sessão antiga fica como está.
      case "$(jq -r '.prompt // empty' <<<"$input")" in "/$PLUGIN:pass"*) ;; *) exit 0 ;; esac
      # Só onde dá para abrir uma conversa nova: app desktop e extensão do VS Code.
      # Fora deles (CLI no terminal), o /baton:pass roda no próprio chat.
      case "${CLAUDE_CODE_ENTRYPOINT:-}" in claude-desktop|claude-vscode) ;; *) exit 0 ;; esac
      tr=$(jq -r '.transcript_path // empty' <<<"$input"); cwd=$(jq -r '.cwd' <<<"$input")
      # Ociosidade = tempo desde a última resposta do assistente (o mtime do transcript
      # já foi atualizado pelo próprio prompt quando o hook roda).
      [ -f "$tr" ] || exit 0
      last=$(jq -r 'select(.type=="assistant") | .timestamp // empty' "$tr" | tail -1 \
        | jq -rR 'sub("\\.[0-9]+Z$";"Z") | fromdateiso8601' 2>/dev/null)
      [ -n "$last" ] && [ $(( $(date +%s) - last )) -ge $((TTL - LEAD)) ] || exit 0
      pdir=$(project_dir "$cwd"); mkdir -p "$pdir"
      out=$(ls -t "$pdir"/*-"${sid:0:8}".md 2>/dev/null | head -1)
      if [ -z "$out" ] || [ ! "$out" -nt "$tr" ]; then
        out="$pdir/$(date +%Y%m%d-%H%M)-${sid:0:8}.md"
        summarize "$tr" "$cwd" "$sid" "$out"
        [ -s "$out" ] || { rm -f "$out"; exit 0; }   # falhou: segue o /baton:pass normal
        log "gerado $sid $out"
      fi
      ln -sf "$out" "$DIR/latest.md"
      cmd="/$PLUGIN:load $(basename "$out" .md)"
      printf '%s' "$cmd" | pbcopy 2>/dev/null
      uri() { jq -rn --arg v "$1" '$v|@uri'; }
      if [ "$CLAUDE_CODE_ENTRYPOINT" = claude-vscode ]; then
        link="vscode://anthropic.claude-code/open?prompt=$(uri "$cmd")"
      else
        link="claude://code/new?q=$(uri "$cmd")&folder=$(uri "$cwd")"
      fi
      ${BATON_OPEN:-open} "$link" >/dev/null 2>&1
      # O comando fica sozinho numa linha para copiar fácil (clique triplo seleciona só ele).
      msg=$(printf 'Cache vencido: o /%s:pass não foi enviado ao modelo.\n\nPara continuar numa conversa nova, cole:\n\n%s\n\n(já copiado; uma conversa nova foi aberta com ele)\nResumo: %s\n' "$PLUGIN" "$cmd" "$out")
      jq -n --arg r "$msg" '{decision: "block", reason: $r}'
      exit 0
    fi
    jq -c '{transcript: .transcript_path, cwd: .cwd}' <<<"$input" > "$DIR/state/$sid"
    nohup "$0" fire "$sid" >/dev/null 2>&1 &
    ;;

  fire)
    sid=$2; st="$DIR/state/$sid"
    sleep $((TTL - LEAD))
    [ -f "$st" ] || exit 0
    tr=$(jq -r '.transcript' "$st"); cwd=$(jq -r '.cwd' "$st")
    rm -f "$st"
    pdir=$(project_dir "$cwd"); mkdir -p "$pdir"
    out="$pdir/$(date +%Y%m%d-%H%M)-${sid:0:8}.md"

    summarize "$tr" "$cwd" "$sid" "$out"

    if [ -s "$out" ]; then
      log "gerado $sid $out"
      ln -sf "$out" "$DIR/latest.md"
      cmd="/baton:load $(basename "$out" .md)"
      printf '%s' "$cmd" | pbcopy 2>/dev/null
      # Notificação do osascript abre o Editor de Scripts ao clicar; terminal-notifier abre o Claude.
      tn=$(command -v terminal-notifier || ls /opt/homebrew/bin/terminal-notifier /usr/local/bin/terminal-notifier 2>/dev/null | head -1)
      if [ -z "$tn" ] || ! "$tn" -title "baton: resumo pronto" -message "Copiado: $cmd" -activate com.anthropic.claudefordesktop >/dev/null 2>&1; then
        osascript -e "display notification \"Copiado: $cmd\" with title \"baton: resumo pronto\"" 2>/dev/null
      fi
    else
      rm -f "$out"
    fi
    ;;

  save)
    pdir=$(project_dir "$PWD"); mkdir -p "$pdir"
    out="$pdir/$(date +%Y%m%d-%H%M%S)-manual.md"
    cat > "$out"
    [ -s "$out" ] || { rm -f "$out"; echo "Resumo vazio; nada salvo." >&2; exit 1; }
    ln -sf "$out" "$DIR/latest.md"
    log "salvo $out"
    printf 'Arquivo: %s\nPara carregar numa sessão nova: /baton:load %s\n' "$out" "$(basename "$out" .md)"
    ;;

  load)
    pdir=$(project_dir "$PWD"); ref="${2:-}"
    if [ -z "$ref" ]; then   # sem id: lista os últimos resumos, do mais recente
      home=$(slug "$HOME")-; here=$(basename "$pdir")
      ls -t "$DIR"/projects/*/*.md 2>/dev/null | head -"${BATON_LIST:-10}" | while read -r f; do
        p=$(basename "$(dirname "$f")")
        obj=$(awk '/^## Objetivo/{o=1;next} o&&/^#/{exit} o&&NF{print;exit}' "$f" | cut -c1-90)
        printf '%s\t%s%s\t%s\n' "$(basename "$f" .md)" "${p#"$home"}" "$([ "$p" = "$here" ] && echo ' (este projeto)')" "$obj"
      done | grep . || { echo "Nenhum resumo salvo ainda." >&2; exit 1; }
      exit 0
    fi
    file="$ref"
    [ -f "$file" ] || file=$(ls "$pdir/${ref%.md}.md" "$DIR"/projects/*/"${ref%.md}.md" 2>/dev/null | head -1)
    [ -n "$file" ] && [ -f "$file" ] || { echo "Resumo não encontrado: $ref" >&2; exit 1; }
    printf 'Arquivo: %s\n\n' "$file"; cat "$file"
    ;;
esac
exit 0
