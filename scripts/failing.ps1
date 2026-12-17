param(
  [Parameter(Mandatory)][string]$Project,      # ex.: sl-edi-po-mfe
  [string]$Pattern = '.'                       # ex.: 'features/processed-files|features/layouts'
)
# Roda os testes e mostra só as suítes que falharam e as linhas de Expected/Received.
Set-Location (git rev-parse --show-toplevel)
$o = npx nx test $Project "--testPathPatterns=$Pattern" --skip-nx-cache 2>&1 | Out-String
[regex]::Matches($o, '(?m)^\s*FAIL\s+\S+\s+(\S+\.spec\.ts)') | ForEach-Object { 'FAIL ' + $_.Groups[1].Value } | Select-Object -Unique
'--- detalhes'
[regex]::Matches($o, '(?m)^\s+(Expected|Received|> +\d+ \||TypeError|NullInjector).*$') | ForEach-Object { $_.Value.Trim() } |
  Where-Object { $_ -notmatch 'NG0956|detectChanges\(\)' } | Select-Object -First 30
($o -split "`n" | Select-String 'Tests:').Line
