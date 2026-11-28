#!/bin/bash
# baton: gera um resumo de passagem de bastão LEAD segundos antes do cache
# de prompt expirar por inatividade (TTL contado a partir do fim do último turno).
#   arm     (Stop)              → agenda o disparo
#   disarm  (UserPromptSubmit)  → cancela; a sessão voltou a ser usada. Se ela recebeu
#                                 um resumo no início, marca o resumo como entregue
#   fire <sid>                  → espera, confere se continua ociosa e gera o resumo
#   inject  (SessionStart)      → entrega o resumo pendente do projeto a uma sessão nova
#   save <cwd>   (skill pass)   → salva o resumo lido do stdin como pendente do projeto
#   load <cwd> [arquivo] (skill load) → imprime o resumo pendente (ou o mais recente)
set -u
[ -n "${BATON_CHILD:-}" ] && exit 0   # o próprio `claude -p` do resumo não rearma

TTL="${BATON_TTL:-3600}"        # 3600 = cache de 1h; use 300 para o de 5 min
LEAD="${BATON_LEAD:-60}"
MODE="${BATON_MODE:-transcript}" # transcript | resume
MODEL="${BATON_MODEL:-haiku}"    # só no modo transcript
CLAUDE="${BATON_CLAUDE:-$(command -v claude || echo "$HOME/.local/bin/claude")}"
DIR="${BATON_DIR:-$HOME/.claude/baton}"
mkdir -p "$DIR/state"

PROMPT='Escreva um resumo de passagem de bastão desta sessão do Claude Code, para outra sessão continuar o trabalho sem perder contexto. Em Markdown, objetivo, com as seções: Objetivo; Decisões tomadas; Estado atual (feito / falta); Arquivos, comandos e caminhos relevantes; Problemas em aberto; Próximo passo. Não invente nada que não esteja no histórico.'

kill_pending() { pkill -f "baton.sh fire $1" 2>/dev/null; }
# Pasta do projeto: o cwd inteiro vira um nome (/Users/x/app → -Users-x-app).
log() { printf '%s %s\n' "$(date '+%F %T')" "$*" >> "$DIR/baton.log"; }
project_dir() { printf '%s' "$DIR/projects/$(printf '%s' "$1" | tr -c 'A-Za-z0-9_-' '-')"; }

case "${1:-}" in
  arm|disarm)
    input=$(cat)
    sid=$(jq -r '.session_id' <<<"$input")
    [ -n "$sid" ] && [ "$sid" != null ] || exit 0
    kill_pending "$sid"
    if [ "$1" = disarm ]; then
      rm -f "$DIR/state/$sid"
      rec="$DIR/state/inject-$sid"
      if [ -f "$rec" ]; then   # primeira mensagem de uma sessão que recebeu o resumo
        pending="$(project_dir "$(jq -r '.cwd' <<<"$input")")/pending.md"
        [ "$(readlink "$pending")" = "$(cat "$rec")" ] && rm -f "$pending" && log "entregue $sid $(cat "$rec")"
        rm -f "$rec"
      fi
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

    if [ "$MODE" = resume ]; then
      # Reaproveita o cache ainda quente (só acerta se modelo/system prompt/tools baterem).
      (cd "$cwd" && BATON_CHILD=1 "$CLAUDE" -p --resume "$sid" --fork-session "$PROMPT") > "$out"
    else
      jq -r 'select(.type=="user" or .type=="assistant")
        | .message.content as $c
        | (if ($c|type)=="string" then $c
           else ([$c[]? | select(.type=="text") | .text] | join("\n")) end) as $t
        | select($t != "") | "[\(.type)] \($t)"' "$tr" \
      | tail -c "${BATON_MAX_CHARS:-200000}" \
      | BATON_CHILD=1 "$CLAUDE" -p --model "$MODEL" "$PROMPT" > "$out"
    fi

    if [ -s "$out" ]; then
      log "gerado $sid $out"
      ln -sf "$out" "$DIR/latest.md"
      ln -sf "$out" "$pdir/pending.md"   # consumido pela próxima sessão nova do projeto
      osascript -e "display notification \"Resumo pronto: $(basename "$out")\" with title \"baton\"" 2>/dev/null
    else
      rm -f "$out"
    fi
    ;;

  inject)
    [ "${BATON_INJECT:-1}" = 0 ] && exit 0
    input=$(cat)
    case "$(jq -r '.source' <<<"$input")" in startup|clear) ;; *) exit 0 ;; esac
    pending="$(project_dir "$(jq -r '.cwd' <<<"$input")")/pending.md"
    [ -f "$pending" ] || exit 0
    # Só marca como entregue na primeira mensagem (disarm): processos que abrem e
    # fecham sem uso (ex.: extensões de IDE) não consomem o resumo.
    sid=$(jq -r '.session_id' <<<"$input"); file=$(readlink "$pending")
    find "$DIR/state" -name 'inject-*' -mtime +1 -delete 2>/dev/null
    printf '%s' "$file" > "$DIR/state/inject-$sid"
    log "injetado $sid $file"
    { printf 'Resumo de passagem de bastão da sessão anterior deste projeto (%s).\n' "$file"
      printf 'Use como contexto para continuar o trabalho; confirme com o usuário antes de agir.\n\n'
      cat "$file"; } \
    | jq -Rs '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: .}}'
    ;;

  save)
    pdir=$(project_dir "$2"); mkdir -p "$pdir"
    out="$pdir/$(date +%Y%m%d-%H%M%S)-manual.md"
    cat > "$out"
    [ -s "$out" ] || { rm -f "$out"; echo "Resumo vazio; nada salvo." >&2; exit 1; }
    ln -sf "$out" "$DIR/latest.md"; ln -sf "$out" "$pdir/pending.md"
    log "salvo $out"
    echo "$out"
    ;;

  load)
    pdir=$(project_dir "$2"); file="${3:-}"
    if [ -z "$file" ] && [ -L "$pdir/pending.md" ]; then
      file=$(readlink "$pdir/pending.md"); rm -f "$pdir/pending.md"
    elif [ -z "$file" ]; then
      file=$(ls -t "$pdir"/*.md 2>/dev/null | grep -v '/pending\.md$' | head -1)
    fi
    [ -n "$file" ] && [ -f "$file" ] || { echo "Nenhum resumo encontrado para este projeto." >&2; exit 1; }
    printf 'Arquivo: %s\n\n' "$file"; cat "$file"
    ;;
esac
exit 0
