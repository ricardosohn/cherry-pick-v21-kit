# Kit: cherry-pick da main para a branch migrada para Angular/PO UI 21

Use quando a branch `migrate/v21` já atualizou o Angular, o PO UI e as dependências para a major 21, e a `main` recebeu commits depois disso. O kit leva esses commits para uma branch baseada na `migrate/v21`, um por vez, e aplica neles as mesmas migrações da 15 para a 21.

Resultado num repositório real: 76 commits da main foram tratados. 70 foram aplicados e 6 foram pulados porque já estavam presentes. A maioria dos conflitos foi resolvida automaticamente.

## Requisitos

- PowerShell 7 (`pwsh`). O PowerShell 5 lê os scripts sem BOM com outra codificação.
- Workspace Nx com `node_modules` instalado na branch migrada, com `@angular/core` 21 e `@po-ui/ng-components` 21.
- Git com `origin/main` atualizado (`git fetch origin`).

## Conteúdo

| Arquivo | Para que serve |
| --- | --- |
| `scripts/cherry-pick-run.ps1` | Faz o ciclo inteiro de cada commit: pick, auto-resolução, migração, conferência de arquivos, testes e commit. |
| `scripts/migrate-cherry-pick.ps1` | Roda as migrações do Angular (control flow, CommonModule, `standalone`) e a troca de ícones do PO UI v21, só nos arquivos do commit. |
| `scripts/conflict-tools.ps1` | Funções para resolver conflitos: `Show-Conflicts`, `Get-V21Delta`, `Resolve-TakeMain` e `Resolve-Hunks`. |
| `scripts/wait.ps1` | Acompanha o runner rodando em segundo plano e retorna no próximo evento. |
| `scripts/failing.ps1` | Mostra quais specs falharam e por quê. |
| `scripts/cherry-pick.config.psd1` | Configuração: origem, commits a pular, projetos Nx e falhas conhecidas. |
| `templates/CHERRY-PICK-PENDENCIAS.md` | Modelo do arquivo de acompanhamento, que é criado na raiz do repositório. |
| `HANDOFF-PROMPT.md` | Prompt para colar num chat novo com o agente de IA. |

## Passo a passo

```powershell
# 1. Branch de trabalho a partir da migrate/v21
git fetch origin
git switch -c feat/cherry-picks origin/migrate/v21   # ou a partir da local, se estiver atualizada

# 2. Ajuste o config: Projects (Name e AppRoot de cada projeto Nx). Skip e KnownFailures começam vazios.
notepad C:\caminho\do\kit\scripts\cherry-pick.config.psd1

# 3. Veja a fila
C:\caminho\do\kit\scripts\cherry-pick-run.ps1 -List

# 4. Primeiros commits, um por vez, para validar
C:\caminho\do\kit\scripts\cherry-pick-run.ps1 -Next
git show --stat HEAD

# 5. Depois deixe rodar sozinho. Ele para em conflito ou em falha de teste.
C:\caminho\do\kit\scripts\cherry-pick-run.ps1 -All *>&1 | Tee-Object (Join-Path (git rev-parse --git-dir) 'cherry-pick-run.log')

# 6. Quando parar num conflito
. C:\caminho\do\kit\scripts\conflict-tools.ps1
Show-Conflicts
Get-RealV21Delta <arquivo>       # o que a v21 mudou além de migração. Vazio = use Resolve-TakeMain
# ...resolva, git add...
C:\caminho\do\kit\scripts\cherry-pick-run.ps1 -Continue -All
```

Rode sempre na raiz do repositório. Os scripts podem ficar fora dele.

Códigos de saída do runner:

| Código | Significado |
| --- | --- |
| 2 | Conflito. |
| 3 | Há arquivo no stage que não está no commit original. |
| 4 | Testes falharam. |
| 5 | O commit foi barrado por um hook. |
| 6 | O commit mexe num arquivo que tem alteração local sua. Faça `git stash` antes. |
| 7 | O cherry-pick falhou sem conflito. |

## Regras de resolução de conflito

- **Funcionalidade vem da main. Sintaxe e padrão vêm da v21.**
- Se a v21 só mudou migração no arquivo (control flow, self-closing, `standalone`, ícones, formatação), use a versão da main com `Resolve-TakeMain`. A migração do script converte o resto. O runner já faz isso sozinho quando `Get-RealV21Delta` vem vazio.
- **Imports:** remova `CommonModule`, `NgIf` e `NgFor`, que o control flow dispensa. Mantenha só o que é usado, como `DatePipe`, `NgClass` e `NgTemplateOutlet`.
- **Cores e tags:** a v21 usa `PoTagType` com `[p-type]` e variáveis CSS (`var(--color-feedback-*-lightest)`) no lugar de `'color-NN'`. Converta os valores novos da main para esse padrão. O runner avisa quando encontra `?? 'color-NN'`.
- **`package.json` e `package-lock.json`:** mantenha as versões da v21. Uma versão 16.x vinda da main precisa do equivalente 21.x. Confira com `npm view <pacote> time --json`.
- **`.gitleaksignore`:** junte as duas listas. As entradas dependem do número da linha, então rode o gitleaks no final.
- Anote cada decisão que não for óbvia em `CHERRY-PICK-PENDENCIAS.md`.

## Lições aprendidas

1. **Não use `ng update` nem `nx migrate`.**
   - Num workspace Nx sem `angular.json`, o `ng update` não roda.
   - Ele também tenta baixar um CLI mais novo, que pode exigir outra versão do Node.
   - O `nx migrate --run-migrations` roda `npm install` e altera o `package-lock.json`.
   - Por isso o kit roda os geradores do `@angular/core` direto (`nx g @angular/core:<gerador> --path=...`) e aplica a troca de ícones do PO UI com o `changes.js` do próprio pacote.
2. **Migrações do Angular 16 a 20 não vêm no pacote 21.** Por isso o kit remove o `standalone: true` à mão.
3. **Geradores que não vale rodar:**
   - `cleanup-unused-imports` é muito lento.
   - `self-closing-tags-migration` falha com `Character is out of bounds`.
   - `ngclass-to-class` não deve rodar, porque a v21 manteve o `ngClass`.
4. **Cada `nx g` analisa o projeto TypeScript inteiro.** Rode uma vez por pasta comum, nunca por arquivo. O escopo deve ser só o que está no stage, nunca `git diff HEAD`, que pega alterações locais suas.
5. **Bug do schematic de ícones do PO UI.** Ele troca o literal `'po-icon'` por `''` e `'po-icon-x'` por `'an an-x'`. Em lógica isso quebra:
   - `renderer.addClass(el, '')` lança `SyntaxError`.
   - `classList.add('an an-info')` lança `InvalidCharacterError`.
   - `startsWith('')` passa a ser sempre verdadeiro.

   O script avisa nesses casos. A correção é `addClass(el, 'an')` mais `addClass(el, 'an-info')`, e `startsWith('an ')`.
6. **O schematic do PO UI também precisa rodar nos specs.** Senão os testes continuam esperando `po-icon-*`.
7. **O pre-commit (`eslint --fix`) reordena imports em outros arquivos.** Confira a lista de arquivos do commit contra a do original com `git show --name-only`.
8. **O commitlint barra mensagens fora do padrão Conventional Commits,** por exemplo "Ajuste pipeline". O runner tenta de novo com `chore:`.
9. **Alterações locais suas não podem ficar no working tree durante o `-All`.** Faça `git stash` e restaure no final com `git stash apply`.
10. **Alguns specs da main falham na própria main.** Exemplos: um teste esperando `'FTPS'` quando o enum vale `'FTP'`, e um teste de propriedade que não existe. Confirme com `git show origin/main:<arquivo>` e coloque um trecho sem acento do teste em `KnownFailures`. Acentos chegam corrompidos na saída do console.
11. **Diferenças do PO UI 21 que afetam comportamento:**
    - O `po-upload` mantém no model os arquivos recusados pelas restrições e não chama `PoNotificationService.information`.
    - Remotes do `workarea-mfe` carregados com `loadRemoteModule` precisam ser compatíveis com Angular 21.
    - `canMatch` junto com `redirectTo` na mesma rota gera o NG04014.
12. **Para acompanhar o `-All` em segundo plano,** use `wait.ps1`, que retorna no próximo evento. Não use `sleep` longo.

## Ao terminar

- Rode o build dos projetos (`nx build`), porque os testes não pegam erro de tipagem nos templates.
- Revise as pendências em `CHERRY-PICK-PENDENCIAS.md`.
- Restaure os stashes com `git stash apply`.
- Os arquivos do kit e o `.md` de acompanhamento não devem ser commitados.
