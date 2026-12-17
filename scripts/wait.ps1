param([int]$Max = 110)
# Acompanha o runner em segundo plano: retorna assim que surgir um evento novo no log
# (commit, conflito, falha, fim), checando a cada 5s, ou após $Max segundos.
$log = Join-Path (git rev-parse --git-dir) 'cherry-pick-run.log'
$pattern = 'OK [0-9a-f]{7}|CONFLITO|falharam|Commit falhou|FORA DO COMMIT|altera arquivo|Pendentes:|Parado em|cherry-pick falhou'
$start = @(Select-String -Path $log -Pattern $pattern -ErrorAction SilentlyContinue).Count
$sw = [Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt $Max) {
  Start-Sleep -Seconds 5
  if (@(Select-String -Path $log -Pattern $pattern -ErrorAction SilentlyContinue).Count -gt $start) { break }
}
Get-Content $log | Select-String -Pattern "^(== |=== )[0-9a-f]{7}|$pattern|Tests:|auto \(|aceita|conhecidas|AVISO" |
  ForEach-Object { $_.Line.Trim() } | Select-Object -Last 8
'--- tail'
Get-Content $log -Tail 3
