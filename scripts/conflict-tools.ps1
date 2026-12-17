<#
  Ajuda a resolver conflitos dos cherry-picks. Carregue com:
    . <kit>/scripts/conflict-tools.ps1

  Show-Conflicts [-Context 2]   # hunks de todos os arquivos em conflito, com contexto
  Get-V21Delta <arquivo>        # o que a branch de destino mudou no arquivo além de migração/formatação
  Resolve-TakeMain <arquivos>   # usa a versão do commit da main (seguro quando o delta é só migração)
  Resolve-Hunks <arquivo> <escolhas>  # 'ours' | 'theirs' | 'both' | scriptblock { param($ours,$theirs) ... }
#>

function Get-PickCommit { (Get-Content (Join-Path (git rev-parse --git-dir) 'cherry-pick-run.current')).Trim() }

function Show-Conflicts([int]$Context = 2) {
  foreach ($f in git diff --name-only --diff-filter=U) {
    Write-Host "=========== $f" -ForegroundColor Cyan
    $l = Get-Content $f; $i = 0; $show = $false
    foreach ($x in $l) {
      $i++
      if ($x -match '^<<<<<<<') { $show = $true; '  before: ' + (($l[[Math]::Max(0, $i - 1 - $Context)..($i - 2)] | ForEach-Object { $_.Trim() }) -join ' | ') }
      if ($show) { '{0}: {1}' -f $i, $x }
      if ($x -match '^>>>>>>>') { $show = $false; '  after: ' + (($l[$i..($i + $Context - 1)] | ForEach-Object { $_.Trim() }) -join ' | ') }
    }
  }
}

# Linhas que a branch de destino mudou no arquivo (HEAD vs pai do commit da main), ignorando
# espaços e as mudanças típicas da migração (control flow, self-closing, standalone, CommonModule,
# ícones, quebras de linha de atributos).
function Get-V21Delta([string]$File) {
  $h = Get-PickCommit
  $a = New-TemporaryFile; $b = New-TemporaryFile
  [IO.File]::WriteAllText($a, ((git show "${h}^:$File" 2>$null) -join "`n"))
  [IO.File]::WriteAllText($b, ((git show "HEAD:$File" 2>$null) -join "`n"))
  $noise = '^\s*[-+]\s*(@(if|for|else|switch|case|default)\b.*\{|\}\s*(@else.*\{)?|\} @else.*\{|<ng-container\s+\*ng(If|For).*>|</ng-container>|<ng-template\s+#\w+>|</ng-template>|standalone:\s*true,?|CommonModule,?|import \{ CommonModule.*|\s*)\s*$'
  $lines = git diff --no-index --ignore-all-space --ignore-blank-lines -U0 $a $b 2>$null |
    Where-Object { $_ -match '^[-+][^-+]' -and $_ -notmatch $noise }
  Remove-Item $a, $b
  # *ngIf/*ngFor removidos de uma tag e a mesma tag sem eles adicionada contam como migração
  $minus = @($lines | Where-Object { $_ -like '-*' } | ForEach-Object { ($_.Substring(1) -replace '\s*\*ng(If|For)="[^"]*"', '' -replace '\s*/>', '>' -replace '\s+', ' ').Trim() })
  $plus = @($lines | Where-Object { $_ -like '+*' } | ForEach-Object { ($_.Substring(1) -replace '\s*/>', '>' -replace '\s+', ' ').Trim() })
  $lines | Where-Object {
    $norm = ($_.Substring(1) -replace '\s*\*ng(If|For)="[^"]*"', '' -replace '\s*/>', '>' -replace '\s+', ' ').Trim()
    if ($_ -like '-*') { $plus -notcontains $norm } else { $minus -notcontains $norm }
  }
}

# Filtro extra usado pelo runner para decidir auto-resolução
$script:MigrationNoise = '\*ng(If|For)=|po-icon-|\ban an-|^\s*[-+]\s*(\}|@)|^\s*[-+]\s*"\s*>?\s*$|^\s*[-+].*\)\s*\{\s*$'

function Get-RealV21Delta([string]$File) { @(Get-V21Delta $File | Where-Object { $_ -notmatch $script:MigrationNoise }) }

function Resolve-TakeMain([string[]]$Files) {
  foreach ($f in $Files) { git checkout --theirs -- $f; git add -- $f; Write-Host "main: $f" }
}

# Resolve hunk a hunk. Funciona com LF e CRLF.
function Resolve-Hunks([string]$File, [object[]]$Choices) {
  $p = (Resolve-Path $File).Path
  $t = [IO.File]::ReadAllText($p)
  $script:i = -1
  $t = [regex]::Replace($t, '(?s)<<<<<<< [^\r\n]*\r?\n(.*?)=======\r?\n(.*?)>>>>>>> [^\r\n]*\r?\n', {
      param($m)
      $script:i++
      $c = $Choices[$script:i]
      if ($c -is [scriptblock]) { & $c $m.Groups[1].Value $m.Groups[2].Value }
      elseif ($c -eq 'ours') { $m.Groups[1].Value }
      elseif ($c -eq 'theirs') { $m.Groups[2].Value }
      else { $m.Groups[1].Value + $m.Groups[2].Value }
    })
  [IO.File]::WriteAllText($p, $t, (New-Object Text.UTF8Encoding($false)))
  $left = ([regex]::Matches($t, '(?m)^(<<<<<<<|=======|>>>>>>>)')).Count
  '{0}: {1}/{2} hunks, marcadores restantes {3}' -f (Split-Path $File -Leaf), ($script:i + 1), $Choices.Count, $left
  if (-not $left) { git add -- $File }
}
