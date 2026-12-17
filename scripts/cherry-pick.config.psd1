@{
  # Branch de origem dos commits (a que recebeu commits depois da migração)
  Source        = 'origin/main'

  # Commits a pular (hash curto de 7 caracteres). Ex.: patches que já existem na branch.
  Skip          = @()

  # Projetos Nx e a raiz do código de cada um. Usado para descobrir quais testes rodar.
  # Ajuste para o seu repositório (veja project.json / "sourceRoot").
  Projects      = @(
    @{ Name = 'sl-edi-po-mfe'; AppRoot = 'apps/sl-edi-po-mfe/src/app' }
    @{ Name = 'sl-edi-po';     AppRoot = 'src/app' }
  )

  # Trechos (sem acento) que identificam testes que JÁ falham na própria main.
  # Se as únicas falhas forem essas, o commit segue. Confira na main antes de incluir.
  KnownFailures = @()

  # Arquivo de acompanhamento (criado na raiz do repo a partir do template, se não existir)
  LogFile       = 'CHERRY-PICK-PENDENCIAS.md'
}
