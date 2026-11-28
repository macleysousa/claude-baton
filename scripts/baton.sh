#!/bin/bash
# claude-baton: gera um resumo de passagem de bastão LEAD segundos antes do cache
# de prompt expirar por inatividade (TTL contado a partir do fim do último turno).
#   arm     (Stop)              → agenda o disparo
#   disarm  (UserPromptSubmit,  → cancela; a sessão voltou a ser usada
#            SessionEnd)
#   fire <sid>                  → espera, confere se continua ociosa e gera o resumo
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

case "${1:-}" in
  arm|disarm)
    input=$(cat)
    sid=$(jq -r '.session_id' <<<"$input")
    [ -n "$sid" ] && [ "$sid" != null ] || exit 0
    kill_pending "$sid"
    if [ "$1" = disarm ]; then rm -f "$DIR/state/$sid"; exit 0; fi
    jq -c '{transcript: .transcript_path, cwd: .cwd}' <<<"$input" > "$DIR/state/$sid"
    nohup "$0" fire "$sid" >/dev/null 2>&1 &
    ;;

  fire)
    sid=$2; st="$DIR/state/$sid"
    sleep $((TTL - LEAD))
    [ -f "$st" ] || exit 0
    tr=$(jq -r '.transcript' "$st"); cwd=$(jq -r '.cwd' "$st")
    rm -f "$st"
    out="$DIR/$(basename "$cwd")-$(date +%Y%m%d-%H%M)-${sid:0:8}.md"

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
      ln -sf "$out" "$DIR/latest.md"
      osascript -e "display notification \"Resumo pronto: $(basename "$out")\" with title \"claude-baton\"" 2>/dev/null
    else
      rm -f "$out"
    fi
    ;;
esac
exit 0
