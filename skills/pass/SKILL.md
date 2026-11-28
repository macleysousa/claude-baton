---
name: pass
description: Gera agora o resumo de passagem de bastão desta sessão e mostra o comando para carregá-lo numa sessão nova. Use quando o usuário pedir para passar o bastão, fazer handoff ou salvar o contexto para continuar em outra sessão.
argument-hint: "[observações para incluir no resumo]"
allowed-tools: Bash(bash *baton.sh*)
---

# Passar o bastão

Escreva um resumo de passagem de bastão **desta sessão**, para outra sessão continuar
o trabalho sem perder contexto. Use só o que está no histórico; não invente nada.
Contexto, decisões e estado que o usuário contou na conversa contam como histórico,
mesmo que nada tenha sido executado. Só deixe de salvar se a conversa não tiver
nenhuma informação sobre o trabalho.

Em Markdown, objetivo, com estas seções:

1. `## Objetivo` (uma linha; ela aparece na lista do `/baton:load`)
2. `## Decisões tomadas` (inclua alternativas descartadas e o motivo)
3. `## Estado atual` (feito / falta)
4. `## Arquivos, comandos e caminhos relevantes`
5. `## Problemas em aberto`
6. `## Próximo passo`

Comece com `# Resumo de passagem de bastão`. Se o usuário passou observações
($ARGUMENTS), inclua-as no resumo.

Salve com o script do plugin, que fica em `../../scripts/baton.sh` a partir do
diretório base desta skill. Rode na pasta do projeto, passando o resumo pelo stdin.
Use o caminho absoluto **sem aspas** e exatamente neste formato, que já está
liberado para esta skill (não grave o resumo em arquivo antes):

```bash
bash <diretório base desta skill>/../../scripts/baton.sh save <<'BATON_EOF'
<resumo>
BATON_EOF
```

O script imprime o caminho do arquivo e o comando para carregar. Responda ao
usuário só com isto (sem repetir o resumo):

- Onde o resumo foi salvo.
- O comando para carregar numa sessão nova, num bloco de código próprio para
  ser copiado, por exemplo:

  ```
  /baton:load 20261128-105632-manual
  ```
