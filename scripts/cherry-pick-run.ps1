<#
.SYNOPSIS
  Aplica os commits de uma branch de origem (ex.: origin/main) na branch atual (ex.: baseada em
  migrate/v21), um por vez, migrando cada um para Angular/PO UI 21.

.DESCRIPTION
  Para cada commit pendente (em ordem):
    1. git cherry-pick -n
    2. Conflito: tenta auto-resolver arquivos em que a branch atual só tem diferenças de migração
       (usa a versão da origem; a migração refaz o resto). Se sobrar conflito, para (exit 2).
       Resolva, faça git add e rode com -Continue.
    3. Roda migrate-cherry-pick.ps1 (Angular + PO UI) se houver .ts/.html.
    4. Coloca no stage só os arquivos do commit original; desfaz o que a migração tocou fora dele.
    5. Confere a lista de arquivos contra o commit original (para se tiver arquivo a mais).
    6. Roda os testes dos projetos/features afetados (nx test --testPathPatterns).
    7. Commit com a mensagem original + "(cherry picked from commit X)".
       Se o commitlint recusar, repete com prefixo "chore: ".
    8. Registra no arquivo de acompanhamento (LogFile do config).

  Fila = commits de Source desde o merge-base sem o trailer "(cherry picked from commit X)" no HEAD,
  menos patches equivalentes (git cherry), os de Skip e os vazios já pulados.

  Configuração: cherry-pick.config.psd1 (mesma pasta do script).
  Estado/log: .git/cherry-pick-run.current, .git/cherry-pick-run.skipped, .git/cherry-pick-run.log

.EXAMPLE
  <kit>/scripts/cherry-pick-run.ps1 -List           # mostra a fila
  <kit>/scripts/cherry-pick-run.ps1 -Next           # aplica só o próximo
  <kit>/scripts/cherry-pick-run.ps1 -All            # segue até o fim ou até conflito/falha
  <kit>/scripts/cherry-pick-run.ps1 -Continue -All  # finaliza o atual (após resolver) e segue
#>
param(
  [switch]$Next,
  [switch]$All,
  [switch]$Continue,
  [switch]$List,
  [switch]$SkipTests,
  # Aceita até N testes falhando além dos conhecidos; acima disso para.
  [int]$AllowFailures = 0,
  # Para depois de aplicar este commit (hash curto).
  [string]$Until,
  [string]$Config = (Join-Path $PSScriptRoot 'cherry-pick.config.psd1')
)

$ErrorActionPreference = 'Stop'
$env:NX_DAEMON = 'false'
$kit = $PSScriptRoot
$cfg = Import-PowerShellDataFile $Config
$Source = $cfg.Source
$Skip = @($cfg.Skip)
$KnownFailures = @($cfg.KnownFailures)
$Projects = @($cfg.Projects)

Set-Location (git rev-parse --show-toplevel)
$gitDir = git rev-parse --git-dir
$md = $cfg.LogFile
$stateFile = Join-Path $gitDir 'cherry-pick-run.current'
$skipFile = Join-Path $gitDir 'cherry-pick-run.skipped'

if ($md -and -not (Test-Path $md) -and (Test-Path (Join-Path $kit '..\templates\CHERRY-PICK-PENDENCIAS.md'))) {
  Copy-Item (Join-Path $kit '..\templates\CHERRY-PICK-PENDENCIAS.md') $md
}

function Get-Queue {
  $base = git merge-base HEAD $Source
  $applied = @(git log --format=%B "$base..HEAD" | Select-String -Pattern '\(cherry picked from commit ([0-9a-f]{7,40})\)' |
    ForEach-Object { $_.Matches[0].Groups[1].Value.Substring(0, 7) })
  $equiv = @(git cherry HEAD $Source | Where-Object { $_ -like '-*' } | ForEach-Object { $_.Substring(2, 7) })
  $skipped = @($Skip) + @(if (Test-Path $skipFile) { Get-Content $skipFile | Where-Object { $_ } | ForEach-Object { $_.Trim() } })
  @(git log --reverse --format=%h --abbrev=7 "$base..$Source") | Where-Object {
    $applied -notcontains $_ -and $equiv -notcontains $_ -and $skipped -notcontains $_
  }
}

function Get-OrigFiles([string]$h) { @(git show --name-only --format= $h | Where-Object { $_ }) }

# Descobre, por projeto, os padrões de teste: features/<x>, common/<x> ou a pasta de 1º nível.
function Test-Feature([string[]]$files) {
  if ($SkipTests) { Write-Host '   testes pulados (-SkipTests)'; return $true }
  $ok = $true
  foreach ($proj in $Projects) {
    $rootEsc = [regex]::Escape($proj.AppRoot.TrimEnd('/'))
    $dirs = @($files | Where-Object { $_ -match "^$rootEsc/" } | ForEach-Object {
        $rel = $_ -replace "^$rootEsc/", ''
        if ($rel -match '^((features|common|modules)/[^/]+)') { $Matches[1] }
        elseif ($rel -match '^([^/]+)/') { $Matches[1] }
        else { [regex]::Escape($rel) }
      } | Sort-Object -Unique)
    if (-not $dirs.Count) { continue }
    $pattern = ($dirs | ForEach-Object { $_ -replace '\\/', '/' }) -join '|'
    Write-Host "   nx test $($proj.Name) --testPathPatterns=`"$pattern`""
    $out = npx nx test $proj.Name "--testPathPatterns=$pattern" --skip-nx-cache 2>&1 | Out-String
    $code = $LASTEXITCODE
    $out -split "`n" | Select-String -Pattern 'Tests:|Test Suites:|^\s*FAIL\s' | Select-Object -First 20 | ForEach-Object { Write-Host "   $($_.Line.TrimEnd())" }
    $rawFailed = if ($out -match 'Tests:\s+(\d+) failed') { [int]$Matches[1] } else { 0 }
    $failed = $rawFailed
    $known = @($KnownFailures | Where-Object { $_ -and $out.Contains($_) }).Count
    if ($failed -and $known) { Write-Host "   falhas conhecidas da origem: $known" -ForegroundColor Yellow; $failed = [Math]::Max(0, $failed - $known) }
    if ($failed -gt $AllowFailures -or ($code -ne 0 -and $rawFailed -eq 0)) { $ok = $false }
    elseif ($failed) { Write-Host "   $failed falha(s) aceita(s) (-AllowFailures $AllowFailures)" -ForegroundColor Yellow }
  }
  return $ok
}

function Add-Log([string]$h, [string]$subject, [string]$situacao) {
  if (-not $md -or -not (Test-Path $md)) { return }
  $row = "| $h | $($subject -replace '\|', '/') | $situacao |"
  $text = [IO.File]::ReadAllText($md)
  $marker = "`n## Observações"
  if ($text.Contains($marker)) { $text = $text.Replace($marker, "$row`n$marker") } else { $text += "`n$row`n" }
  [IO.File]::WriteAllText($md, $text, (New-Object Text.UTF8Encoding($false)))
}

function Complete-Pick([string]$h, [string[]]$preDirty) {
  $orig = Get-OrigFiles $h
  $subject = git log -1 --format=%s $h
  Write-Host "`n== Finalizando $h  $subject" -ForegroundColor Cyan

  if (@(git diff --name-only --diff-filter=U).Count) { Write-Host 'Ainda há conflitos.' -ForegroundColor Red; exit 2 }

  $beforeMig = @(git diff --name-only)
  if (@(git diff --cached --name-only --diff-filter=AM HEAD -- '*.ts' '*.html').Count) {
    & (Join-Path $kit 'migrate-cherry-pick.ps1') *>&1 | Where-Object { $_ -notmatch 'LF will be replaced' } | ForEach-Object { Write-Host "   $_" }
  }

  # Stage só os arquivos do commit original; desfaz o resto que a migração tocou
  $present = @($orig | Where-Object { Test-Path $_ })
  if ($present.Count) { git add -- @present 2>$null }
  $stray = @(git diff --name-only | Where-Object { $beforeMig -notcontains $_ -and $preDirty -notcontains $_ -and $orig -notcontains $_ })
  if ($stray.Count) { Write-Host "   desfazendo $($stray.Count) alteração(ões) fora do commit"; git restore --worktree -- @stray }

  $staged = @(git diff --cached --name-only)
  if (-not $staged.Count) {
    Write-Host '   nada para commitar (mudança já presente) -> pulando' -ForegroundColor Yellow
    Add-Log $h $subject 'vazio (já presente), pulado'
    Add-Content $skipFile $h
    Remove-Item $stateFile -ErrorAction SilentlyContinue
    return $true
  }
  $extra = @($staged | Where-Object { $orig -notcontains $_ })
  if ($extra.Count) { Write-Host "   ARQUIVOS FORA DO COMMIT ORIGINAL NO STAGE:`n   $($extra -join "`n   ")" -ForegroundColor Red; exit 3 }

  # Padrões legados que sobraram (só aviso)
  $code = @($staged | Where-Object { $_ -match '\.(ts|html)$' -and $_ -notmatch '\.spec\.ts$' -and (Test-Path $_) })
  if ($code.Count) {
    $legacy = Select-String -Path $code -Pattern "\*ngIf|\*ngFor|\*ngSwitch|standalone: true,|po-icon-|\bCommonModule\b|\?\? 'color-\d\d'"
    if ($legacy) { Write-Host '   AVISO: padrões legados restantes:' -ForegroundColor Yellow; $legacy | ForEach-Object { Write-Host ("   {0}:{1}: {2}" -f (Split-Path $_.Path -Leaf), $_.LineNumber, $_.Line.Trim()) } }
  }

  if (-not (Test-Feature $staged)) { Write-Host 'Testes falharam. Corrija e rode -Continue.' -ForegroundColor Red; exit 4 }

  # Commit (mensagem original; fallback com "chore:" para o commitlint)
  $body = ((git log -1 --format=%B $h) -join "`n").TrimEnd()
  $msgs = @("$body`n`n(cherry picked from commit $h)", "chore: $($subject.Substring(0,1).ToLower() + $subject.Substring(1))`n`n$body`n`n(cherry picked from commit $h)")
  $done = $false
  foreach ($m in $msgs) {
    $f = New-TemporaryFile; [IO.File]::WriteAllText($f, $m)
    $out = git commit -F $f 2>&1 | Out-String; $code = $LASTEXITCODE; Remove-Item $f
    if ($code -eq 0) { $done = $true; break }
    if ($out -notmatch 'commit-msg script failed|subject|type-empty') { Write-Host $out; Write-Host 'Commit falhou (hook pre-commit?).' -ForegroundColor Red; exit 5 }
    Write-Host '   commitlint recusou a mensagem original, usando prefixo chore:'
  }
  if (-not $done) { Write-Host 'Commit falhou.' -ForegroundColor Red; exit 5 }

  # O eslint --fix do pre-commit às vezes reordena imports em outros arquivos: só avisa.
  $newDirty = @(git diff --name-only | Where-Object { $preDirty -notcontains $_ })
  if ($newDirty.Count) { Write-Host "   AVISO: arquivos alterados após o commit (não mexi): $($newDirty -join ', ')" -ForegroundColor Yellow }

  $new = git log -1 --format=%h
  $n = @(git show --name-only --format= HEAD | Where-Object { $_ }).Count
  Write-Host "   OK $new  ($n/$($orig.Count) arquivos)" -ForegroundColor Green
  Add-Log $h $subject "aplicado ($new), $n/$($orig.Count) arquivos"
  Remove-Item $stateFile -ErrorAction SilentlyContinue
  return $true
}

# ---------------------------------------------------------------- main
$preDirty = @(git diff --name-only)

if ($List) { Get-Queue | ForEach-Object { '{0}  {1}' -f $_, (git log -1 --format=%s $_) }; exit 0 }

if ($Continue) {
  if (-not (Test-Path $stateFile)) { throw "Nenhum cherry-pick em andamento em $stateFile. Informe com: Set-Content $stateFile <hash>" }
  $h = (Get-Content $stateFile).Trim()
  [void](Complete-Pick $h $preDirty)
  if ($Until -and $h -like "$Until*") { Write-Host "Parado em $h (-Until)"; exit 0 }
  if (-not $All) { exit 0 }
}

if (-not ($Next -or $All)) { Write-Host 'Use -Next, -All, -Continue ou -List.'; exit 1 }

if (@(git diff --cached --name-only).Count) { throw 'Há alterações no stage. Finalize com -Continue ou limpe o stage antes.' }

foreach ($h in Get-Queue) {
  $preDirty = @(git diff --name-only)   # protege edições locais feitas durante a execução
  $subject = git log -1 --format=%s $h
  Write-Host "`n=== $h  $subject" -ForegroundColor Cyan

  # Não aplica se o commit mexe em arquivo com alteração local (seria misturado no commit)
  $touchLocal = @(Get-OrigFiles $h | Where-Object { $preDirty -contains $_ })
  if ($touchLocal.Count) {
    Write-Host "`nO commit $h altera arquivo(s) com alterações locais suas:" -ForegroundColor Red
    $touchLocal | ForEach-Object { Write-Host "   $_" }
    Write-Host '   Faça git stash dessas alterações e rode de novo.'
    exit 6
  }

  Set-Content $stateFile $h
  $pickOut = git cherry-pick -n $h 2>&1 | Out-String
  $pickCode = $LASTEXITCODE
  $pickOut -split "`n" | Select-String 'CONFLICT' | ForEach-Object { Write-Host "   $_" }
  $conf = @(git diff --name-only --diff-filter=U)

  # Auto-resolve: se a branch atual só mudou o que as migrações refazem, usa a versão da origem
  if ($conf.Count) {
    . (Join-Path $kit 'conflict-tools.ps1')
    foreach ($cf in $conf) {
      if ($cf -notmatch '\.(html|ts)$') { continue }
      if (-not (Get-RealV21Delta $cf).Count) { Resolve-TakeMain @($cf) | Out-Null; Write-Host "   auto (só migração): $cf" -ForegroundColor DarkGreen }
    }
    $conf = @(git diff --name-only --diff-filter=U)
    if (-not $conf.Count) { $pickCode = 0 }
  }
  if ($pickCode -ne 0 -and -not $conf.Count) {
    Write-Host "`ncherry-pick falhou sem conflito:`n$pickOut" -ForegroundColor Red
    Remove-Item $stateFile -ErrorAction SilentlyContinue
    exit 7
  }
  if ($conf.Count) {
    Write-Host "`nCONFLITO em $($conf.Count) arquivo(s):" -ForegroundColor Yellow
    $conf | ForEach-Object { Write-Host "   $_" }
    Write-Host 'Resolva, faça git add e rode: cherry-pick-run.ps1 -Continue [-All]'
    exit 2
  }
  [void](Complete-Pick $h $preDirty)
  if ($Until -and $h -like "$Until*") { Write-Host "Parado em $h (-Until)"; break }
  if (-not $All) { break }
}
Write-Host "`nPendentes: $(@(Get-Queue).Count)"
