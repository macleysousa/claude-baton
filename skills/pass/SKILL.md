---
name: pass
description: Gera agora o resumo de passagem de bastão desta sessão e o deixa pendente para a próxima sessão nova do projeto. Use quando o usuário pedir para passar o bastão, fazer handoff ou salvar o contexto para continuar em outra sessão.
argument-hint: "[observações para incluir no resumo]"
---

# Passar o bastão

Escreva um resumo de passagem de bastão **desta sessão**, para outra sessão continuar
o trabalho sem perder contexto. Use só o que está no histórico; não invente nada.

Em Markdown, objetivo, com estas seções:

1. `## Objetivo`
2. `## Decisões tomadas` (inclua alternativas descartadas e o motivo)
3. `## Estado atual` (feito / falta)
4. `## Arquivos, comandos e caminhos relevantes`
5. `## Problemas em aberto`
6. `## Próximo passo`

Comece com `# Resumo de passagem de bastão`. Se o usuário passou observações
($ARGUMENTS), inclua-as no resumo.

Salve com o script do plugin, que fica em `../../scripts/baton.sh` a partir do
diretório base desta skill. Rode na pasta do projeto, passando o resumo pelo stdin:

```bash
bash "<diretório base desta skill>/../../scripts/baton.sh" save "$PWD" <<'BATON_EOF'
<resumo>
BATON_EOF
```

O script imprime o caminho do arquivo salvo. Responda ao usuário em uma ou duas
frases: onde o resumo ficou e que a próxima sessão nova aberta nesta pasta vai
recebê-lo automaticamente (ou que ele pode usar a skill `load` do claude-baton).
Não repita o resumo inteiro na resposta.
