<#
.SYNOPSIS
  Roda as migrações do Angular e do PO UI (equivalente a 15 -> 21) só nos arquivos do cherry-pick atual.

.DESCRIPTION
  1. Angular: geradores do @angular/core 21 via `nx g` (control-flow e common-to-standalone),
     só quando há algo para migrar, + remoção de `standalone: true`
     (migração do Angular 19, que não vem mais no pacote 21).
     Não roda cleanup-unused-imports nem self-closing-tags (lentos/instáveis).
     Não roda ngclass-to-class (a migrate/v21 manteve ngClass na maioria dos lugares).
  2. PO UI: mesmas substituições de ícones do schematic migration-v21 do @po-ui/ng-components
     (v16-v20 ficam cobertas pela v21), inclusive em specs.
     NÃO mexe em package.json nem roda npm install (o `nx migrate`/`ng update` fazem isso).

  Escopo padrão: arquivos .ts/.html no stage (o cherry-pick -n) em relação ao HEAD.

.EXAMPLE
  ./migrate-cherry-pick.ps1
  ./migrate-cherry-pick.ps1 -Paths apps/meu-mfe/src/app/features/minha-feature
#>
param(
  [string[]]$Paths
)

$ErrorActionPreference = 'Stop'
$env:NX_DAEMON = 'false'
Set-Location (git rev-parse --show-toplevel)

# Arquivos do cherry-pick (só o que está no stage), sem specs
$changed = @(git diff --cached --name-only --diff-filter=AM HEAD -- '*.ts' '*.html') |
  Where-Object { $_ -and $_ -notmatch '\.spec\.ts$' -and (Test-Path $_) } | Sort-Object -Unique

if (-not $Paths) {
  $Paths = $changed | ForEach-Object { (Split-Path $_ -Parent) -replace '\\', '/' } | Sort-Object -Unique
}
if (-not $Paths) { Write-Host 'Nenhum arquivo .ts/.html alterado.'; exit 0 }

# Sem -Paths: só os arquivos do commit. Com -Paths: tudo dentro das pastas informadas.
if ($PSBoundParameters.ContainsKey('Paths')) {
  $files = @(Get-ChildItem -Path $Paths -File -Recurse -Include *.ts, *.html |
    Where-Object { $_.Name -notmatch '\.spec\.ts$' } | ForEach-Object { $_.FullName })
} else {
  $files = @($changed | ForEach-Object { (Resolve-Path $_).Path })
}

Write-Host "Escopo: $($files.Count) arquivo(s)" -ForegroundColor Cyan

# ---------------------------------------------------------------- Angular
Write-Host "`n=== Angular ===" -ForegroundColor Cyan

function Get-CommonDir([string[]]$dirs) {
  if ($dirs.Count -eq 1) { return ($dirs[0] -replace '\\', '/').TrimEnd('/') }
  $parts = $dirs | ForEach-Object { ,(($_ -replace '\\', '/').TrimEnd('/') -split '/') }
  $common = @()
  for ($i = 0; $i -lt $parts[0].Count; $i++) {
    $seg = $parts[0][$i]
    if (@($parts | Where-Object { $_.Count -gt $i -and $_[$i] -eq $seg }).Count -ne $parts.Count) { break }
    $common += $seg
  }
  $common -join '/'
}

$root = (Get-Location).Path.TrimEnd('\') + '\'
$generators = [ordered]@{
  'control-flow-migration'         = @{ pattern = '\*ng(If|For|Switch)\b|\[ngSwitch\]'; ext = '*' }
  'common-to-standalone-migration' = @{ pattern = '\bCommonModule\b'; ext = '.ts' }
}

foreach ($g in $generators.Keys) {
  $cfg = $generators[$g]
  $hits = @($files | Where-Object { ($cfg.ext -eq '*' -or $_.EndsWith($cfg.ext)) -and ([IO.File]::ReadAllText($_) -match $cfg.pattern) })
  if (-not $hits.Count) { Write-Host "-> $g  (pulado: nada para migrar)" -ForegroundColor DarkGray; continue }

  # Um --path por grupo: pasta comum dos arquivos afetados (separando apps/ de src/).
  # Cada `nx g` analisa o projeto TS inteiro, então rodar por pasta multiplica o tempo.
  $dirs = $hits | ForEach-Object { (Split-Path $_ -Parent).Replace($root, '') -replace '\\', '/' } | Sort-Object -Unique
  $groups = $dirs | Group-Object { ($_ -split '/')[0] }
  foreach ($grp in $groups) {
    $genPath = Get-CommonDir @($grp.Group)
    if (-not $genPath) { $genPath = $grp.Name }
    Write-Host "-> $g  (--path=$genPath, $($hits.Count) arquivo(s))"
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $extra = @()
    if ($g -eq 'control-flow-migration') { $extra = @('--format=true') }
    npx nx g "@angular/core:$g" "--path=$genPath" @extra --no-interactive 2>&1 |
      Where-Object { $_ -notmatch 'always-auth|Preparing analysis|Scanning for' } |
      ForEach-Object { Write-Host "   $_" }
    if ($LASTEXITCODE -ne 0) { Write-Warning "$g falhou (seguindo)." }
    Write-Host ("   {0:n0}s" -f $sw.Elapsed.TotalSeconds) -ForegroundColor DarkGray
  }
}

# Substitui a migração v19 (explicit-standalone-flag), ausente no @angular/core 21
foreach ($f in $files) {
  $t = [IO.File]::ReadAllText($f)
  $n = [regex]::Replace($t, '(\r?\n)[ \t]*standalone:\s*true,?[ \t]*(?=\r?\n)', '')
  if ($n -ne $t) { [IO.File]::WriteAllText($f, $n, (New-Object Text.UTF8Encoding($false))); Write-Host "   standalone removido: $f" }
}

# ---------------------------------------------------------------- PO UI
Write-Host "`n=== PO UI (migration-v21, ícones) ===" -ForegroundColor Cyan

$js = @'
const fs = require('fs');
const c = require(process.cwd() + '/node_modules/@po-ui/ng-components/schematics/ng-update/v21/changes.js');
const rep = (rs, s) => { rs.forEach(({ replace, replaceWith }) => { s = s.replace(new RegExp(replace, 'gi'), replaceWith); }); return s; };
for (const f of process.argv.slice(2)) {
  const content = fs.readFileSync(f, 'utf8');
  let u = content;
  u = rep(c.poIconInsideReplaces, u);
  u = rep(c.poIconReplaces, u);
  u = rep(c.phIconReplaces, u);
  u = rep(c.phIconHifenReplaces, u);
  c.iconsReplaced.filter((i) => u.includes(i.replace)).forEach((i) => {
    const re = new RegExp('(class="\\s?)?' + i.replace + '(\\s?)?(?="|>|\\s|$|\'|")', 'gmi');
    u = rep([{ replace: re, replaceWith: i.fill ? `$1${i.replaceWith}$2` : `$1an ${i.replaceWith}$2` }], u);
  });
  if (u !== content) { fs.writeFileSync(f, u); console.log('   UPDATE ' + f); }
}
'@
$tmp = Join-Path $env:TEMP 'po-ui-v21-icons.js'
[IO.File]::WriteAllText($tmp, $js)
$poFiles = @($files) + @(git diff --cached --name-only --diff-filter=AM HEAD -- '*.spec.ts' | Where-Object { $_ -and (Test-Path $_) } | ForEach-Object { (Resolve-Path $_).Path })
if ($poFiles.Count) { node $tmp @poFiles }
Remove-Item $tmp

# O schematic do PO UI troca o literal 'po-icon' por '' e 'po-icon-x' por 'an an-x'.
# Em lógica (addClass, startsWith, includes...) isso quebra. Só avisa; corrija à mão.
$suspect = Select-String -Path $poFiles -Pattern "addClass\([^,]+,\s*''\)|addClass\([^)]*'an an-|startsWith\(''\)|includes\(''\)|classList\.add\('an an-" -ErrorAction SilentlyContinue
if ($suspect) {
  Write-Host "`n   AVISO: uso de classe de ícone em lógica após a migração do PO UI (revise):" -ForegroundColor Yellow
  $suspect | ForEach-Object { Write-Host ("   {0}:{1}: {2}" -f (Split-Path $_.Path -Leaf), $_.LineNumber, $_.Line.Trim()) }
}

# ---------------------------------------------------------------- Resumo
Write-Host "`n=== Resultado (não staged) ===" -ForegroundColor Cyan
git diff --stat -- $Paths
