# Prompt de handoff (cole num chat novo com o agente)

Copie tudo abaixo da linha e ajuste os itens entre `<>`.

---

Preciso levar os commits da `main` para uma branch baseada na `migrate/v21` e atualizá-los para Angular/PO UI 21.

**Contexto**
- Repositório: `<caminho do repo>`. Workspace Nx com Angular 21 e PO UI 21 na `migrate/v21`.
- A `migrate/v21` atualizou o Angular, o PO UI e as demais dependências para a major 21, partindo da 15/16.
- Depois disso a `main` recebeu `<N>` commits, que precisam vir para a branch `<feat/cherry-picks>`, criada a partir da `migrate/v21`.
- Tenho um kit de scripts em `<caminho do kit>`. Leia primeiro o `README.md` do kit, principalmente as seções "Regras de resolução de conflito" e "Lições aprendidas", e o `scripts/cherry-pick.config.psd1`.

**O que fazer**
1. Rode `git fetch origin` e confirme o merge-base entre a branch e a `origin/main`. Mostre a fila com `scripts/cherry-pick-run.ps1 -List`.
2. Ajuste o `cherry-pick.config.psd1` para este repositório. Em `Projects`, use o nome e o `sourceRoot` de cada `project.json`. Mostre o resultado antes de continuar.
3. Aplique os primeiros commits com `-Next`, um por vez, e me mostre o resultado de cada um. Quero ver a lista de arquivos contra a do original e o resumo dos testes.
4. Depois que eu aprovar, rode com `-All` em segundo plano, com o log em `.git/cherry-pick-run.log`, e acompanhe com `scripts/wait.ps1`. Não use `sleep` longo.
5. Quando parar num conflito:
   - Use `conflict-tools.ps1`: `Show-Conflicts` e `Get-RealV21Delta`.
   - Regra: funcionalidade da main, sintaxe e padrão da v21. Isso vale para control flow, sem `standalone`, sem `CommonModule`, `PoTagType` e variáveis CSS no lugar de `color-NN`, e ícones `an an-*`.
   - Se a v21 só tiver mudado migração no arquivo, use `Resolve-TakeMain`.
   - Escreva a resolução em um script `.ps1` temporário dentro de `.git/`. Comandos inline grandes com aspas aninhadas costumam falhar.
   - Só depois rode `-Continue -All`. Nunca rode os dois em paralelo.
6. Quando um teste falhar:
   - Use `scripts/failing.ps1 -Project <proj> -Pattern <pasta>`.
   - Se o teste falha também na `origin/main`, adicione um trecho sem acento dele em `KnownFailures` e anote no `CHERRY-PICK-PENDENCIAS.md`.
   - Se a falha vem de diferença do Angular/PO UI 21, corrija o código ou o spec e anote.
7. **Pare e me pergunte antes de:**
   - decisões de desenho, como componentes removidos ou substituídos pela main que tinham ajustes feitos na v21;
   - mudanças em `package.json` ou `package-lock.json`;
   - pular um commit que não esteja vazio;
   - reescrever qualquer commit, inclusive com amend;
   - qualquer push.
8. Se eu tiver alterações locais, faça `git stash` antes do `-All` e restaure no final com `git stash apply`.
9. No final, me entregue:
   - quantos commits foram aplicados e quantos foram pulados, e por quê;
   - as falhas conhecidas;
   - as pendências do `CHERRY-PICK-PENDENCIAS.md`;
   - o resultado de `nx build` dos projetos.

**Restrições**
- Não use `ng update` nem `nx migrate`. Eles mexem no `package.json`, rodam `npm install` e não funcionam bem em Nx sem `angular.json`. Use só `migrate-cherry-pick.ps1`.
- Não use `git reset --hard`, force push nem comandos destrutivos sem me perguntar.
- Os arquivos do kit e o `.md` de acompanhamento não entram em commit.
