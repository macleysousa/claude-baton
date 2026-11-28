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
| `UserPromptSubmit` | Cancela o agendamento — a sessão voltou a ser usada |
| `SessionStart` (sessão nova ou `/clear`) | Injeta o resumo pendente do projeto como contexto |

Se o tempo passar sem nova mensagem, o plugin gera o resumo, salva em
`~/.claude/baton/projects/<projeto>/<data>-<sessão>.md`, marca como pendente
para o projeto, atualiza o atalho global `~/.claude/baton/latest.md` e mostra
uma notificação do macOS.

A próxima sessão nova aberta **no mesmo projeto** (mesma pasta) recebe o resumo
automaticamente como contexto. O resumo só deixa de estar pendente quando essa
sessão envia a primeira mensagem; sessões abertas e fechadas sem uso (por exemplo,
processos rápidos de extensões de IDE) não o consomem. O arquivo continua salvo.
Sessões retomadas (`--resume`/`--continue`) não recebem a injeção.

Cada resumo salvo, gerado, injetado e entregue fica registrado em
`~/.claude/baton/baton.log`.

O processo roda fora do Claude Code (`nohup`), então dispara mesmo que você
feche o app.

O resumo traz: objetivo, decisões tomadas, estado atual (feito / falta),
arquivos e comandos relevantes, problemas em aberto e próximo passo.

## Instalação

```bash
claude plugin marketplace add macleysousa/claude-baton
claude plugin install baton@baton-local
```

Para testar a partir de um clone local:

```bash
claude plugin marketplace add /caminho/para/claude-baton
claude plugin install baton@baton-local
```

Requisitos: macOS ou Linux, `bash`, `jq` e o CLI `claude` no `PATH`.

## Uso

Quando a notificação aparecer, abra uma sessão nova na mesma pasta do projeto.
O resumo já entra no contexto; basta pedir para continuar.

### Skills manuais

| Skill | O que faz |
|---|---|
| `/baton:pass [observações]` | Gera **agora** o resumo desta sessão (escrito pelo próprio Claude, com o contexto completo) e o deixa pendente para a próxima sessão nova do projeto |
| `/baton:load [arquivo]` | Carrega o resumo pendente do projeto ou, se não houver, o mais recente. Com um caminho, carrega aquele arquivo |

Use `pass` quando quiser trocar de sessão sem esperar o cache expirar, e `load`
numa sessão retomada, com `BATON_INJECT=0` ou para trazer um resumo antigo.
O `load` só apresenta o resumo; a sessão confirma com você antes de agir.

Se um resumo automático for gerado depois de um `pass`, ele passa a ser o
pendente do projeto, por ser o mais recente.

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
| `BATON_INJECT` | `1` | `0` desliga a injeção automática no início da sessão |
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
- A notificação usa `osascript` e só aparece no macOS.

## Estrutura

```
.claude-plugin/plugin.json       manifesto do plugin
.claude-plugin/marketplace.json  marketplace local para instalação
hooks/hooks.json                 liga Stop / UserPromptSubmit / SessionStart ao script
scripts/baton.sh                 agenda, cancela, gera, salva, carrega e injeta o resumo
skills/pass/SKILL.md             skill para passar o bastão manualmente
skills/load/SKILL.md             skill para carregar o resumo
```

## Licença

MIT
