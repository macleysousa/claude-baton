# baton

Plugin do Claude Code que gera um **resumo de passagem de bastão** da sessão
~1 minuto antes do cache de prompt expirar por inatividade.

Sessões longas ficam caras quando o cache esfria: o próximo turno reprocessa todo
o contexto sem desconto. Com o resumo pronto, você pode continuar numa sessão nova
e enxuta em vez de reaquecer a antiga.

## Como funciona

| Evento do Claude Code | Ação |
|---|---|
| `Stop` (fim de um turno) | Agenda um processo em segundo plano que dorme `TTL − LEAD` segundos |
| `UserPromptSubmit` | Cancela o agendamento — a sessão voltou a ser usada. Se for `/baton:pass` com o cache vencido, gera por fora e abre uma conversa nova |

Se o tempo passar sem nova mensagem, o plugin gera o resumo, salva em
`~/.claude/baton/projects/<projeto>/<data>-<sessão>.md`, atualiza o atalho
global `~/.claude/baton/latest.md` e mostra uma notificação do macOS com o
comando para carregá-lo (`/baton:load <id>`).

Nada é injetado automaticamente: o resumo só entra numa sessão quando você
carrega com `/baton:load`.

Cada resumo salvo ou gerado fica registrado em `~/.claude/baton/baton.log`.

O processo roda fora do Claude Code (`nohup`), então dispara mesmo que você
feche o app.

O resumo traz: objetivo, decisões tomadas, estado atual (feito / falta),
arquivos e comandos relevantes, problemas em aberto e próximo passo.

## Instalação

```bash
claude plugin marketplace add macleysousa/claude-baton
claude plugin install baton@claude-baton
```

Para testar a partir de um clone local:

```bash
claude plugin marketplace add /caminho/para/claude-baton
claude plugin install baton@claude-baton
```

## Atualização

```bash
claude plugin marketplace update claude-baton
claude plugin update baton@claude-baton
```

Depois, reinicie o Claude Code (ou recarregue a janela da IDE) para aplicar.
Sessões já abertas continuam com a versão anterior.

Requisitos: macOS ou Linux, `bash`, `jq` e o CLI `claude` no `PATH`.

## Uso

| Skill | O que faz |
|---|---|
| `/baton:pass [observações]` | Gera **agora** o resumo desta sessão (escrito pelo próprio Claude, com o contexto completo) e mostra o comando para carregá-lo |
| `/baton:load <id>` | Carrega o resumo com esse id (ou caminho) na sessão atual |
| `/baton:load` | Lista os últimos resumos (id, projeto e objetivo) para você escolher qual carregar |

Fluxo típico:

1. Na sessão antiga, rode `/baton:pass` (ou espere o resumo automático).
2. Copie o comando que aparece, por exemplo `/baton:load 20261128-105632-manual`.
3. Abra uma sessão nova e cole o comando.

O `load` só apresenta o resumo; a sessão confirma com você antes de agir.

### `/baton:pass` com o cache já vencido

Se a sessão está parada há mais de `TTL − LEAD`, rodar `/baton:pass` nela
reprocessaria todo o contexto sem desconto. Nesse caso o plugin intercepta o
comando antes de ele chegar ao modelo (nada é cobrado) e:

1. usa o resumo automático dessa sessão, se já existir; senão, gera um por
   fora, com o modo configurado (`BATON_MODE`);
2. abre uma conversa nova com `/baton:load <id>` já preenchido (e copia o
   comando): no app desktop, na mesma pasta; na extensão do VS Code, na
   janela ativa do VS Code;
3. deixa a conversa antiga como está, só com o aviso de que foi bloqueado.

No CLI do terminal não há como abrir outra conversa, então o `/baton:pass`
roda normalmente no próprio chat, mesmo com o cache vencido.

## Configuração

Variáveis de ambiente (defina no shell ou em `env` do `settings.json` do Claude Code):

| Variável | Padrão | Descrição |
|---|---|---|
| `BATON_TTL` | `3600` | TTL do cache em segundos. Use `300` se o seu cache for de 5 min |
| `BATON_LEAD` | `60` | Antecedência, em segundos, em relação à expiração |
| `BATON_MODE` | `transcript` | `transcript` ou `resume` (veja abaixo) |
| `BATON_MODEL` | `haiku` | Modelo do resumo no modo `transcript` |
| `BATON_MAX_CHARS` | `200000` | Quantos caracteres finais do histórico enviar no modo `transcript` |
| `BATON_DIR` | `~/.claude/baton` | Onde salvar os resumos |
| `BATON_LIST` | `10` | Quantos resumos o `/baton:load` sem argumento lista |
| `BATON_CLAUDE` | `claude` do `PATH` | Caminho do binário `claude` |

### Modos

- **`transcript`** (padrão): extrai o texto do histórico da sessão (`.jsonl`) e
  resume com um modelo barato. Custo previsível. Aqui o horário só serve para
  detectar que a sessão ficou ociosa; não há aproveitamento de cache.
- **`resume`**: roda `claude -p --resume <sessão> --fork-session` com o cache
  ainda quente. Só aproveita o cache se modelo, system prompt e ferramentas
  forem os mesmos da sessão original. Se não forem, você paga o contexto
  inteiro no modelo da sessão.

### Qual é o meu TTL?

O TTL do cache depende do plano e da configuração e já mudou ao longo do tempo
(5 min ou 1 h). Confira o seu antes de ajustar `BATON_TTL`: com TTL de 5 min e
o padrão de 3600, o resumo sairia tarde demais.

## Limitações

- O Claude Code não tem um evento nativo de inatividade; o timer é do plugin.
- O tempo é contado a partir do fim do turno (`Stop`), que é muito próximo da
  última requisição à API, mas não idêntico.
- O resumo do modo `transcript` usa só o texto das mensagens; saídas de
  ferramentas ficam de fora.
- A notificação só aparece no macOS. O comando `/baton:load <id>` também é
  copiado para a área de transferência. Sem o `terminal-notifier`, clicar na
  notificação abre o Editor de Scripts (limitação do `osascript`). Para o
  clique abrir o Claude, instale-o: `brew install terminal-notifier`.

## Estrutura

```
.claude-plugin/plugin.json       manifesto do plugin
.claude-plugin/marketplace.json  marketplace local para instalação
hooks/hooks.json                 liga Stop / UserPromptSubmit ao script
scripts/baton.sh                 agenda, cancela, gera, salva, lista e carrega o resumo
skills/pass/SKILL.md             skill para passar o bastão manualmente
skills/load/SKILL.md             skill para carregar o resumo
```

## Licença

MIT
