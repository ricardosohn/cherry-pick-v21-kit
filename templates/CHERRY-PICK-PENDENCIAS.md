# Cherry-pick origem -> branch migrada (Angular/PO UI 21)

Arquivo de acompanhamento (não versionar). Anote aqui decisões de conflito e pendências para o final.

## Pendências para corrigir no final

<!-- Exemplo:
### <hash>: PR <n>, <assunto>
- O que o commit faz:
- Problema / decisão tomada:
- Ação no final:
-->

## Andamento

| Commit | PR / assunto | Situação |
| ------ | ------------ | -------- |

## Observações

- commitlint (hook commit-msg) exige Conventional Commits; mensagens "Merged PR ..." passam. O script tenta a original e, se recusada, usa prefixo `chore:`.
- O pre-commit roda `eslint --fix` e pode reordenar imports em outros arquivos; o script só avisa (confira com `git diff` e desfaça).
