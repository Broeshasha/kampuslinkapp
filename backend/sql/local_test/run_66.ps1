# Local test of SQL 66 + 67 on the PC's Postgres (NOT production). Creates a throw-away database
# kl_local_test_66, runs the shim, 66 twice, 67, the rollback, then deletes the throw-away database.
# Asks for the local postgres password (typed here, never shown, never saved).
$psql = 'C:\Program Files\PostgreSQL\18\bin\psql.exe'
$sql = Split-Path $PSScriptRoot -Parent
$log = Join-Path $PSScriptRoot 'run_66.log'
$sec = Read-Host 'Local postgres password' -AsSecureString
$env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
$db = 'kl_local_test_66'
function Invoke-Psql($d, $args2) { & $psql -U postgres -h localhost -d $d -v ON_ERROR_STOP=1 @args2 2>&1 | ForEach-Object { "$_" } }
Remove-Item $log -ErrorAction SilentlyContinue
& {
  Invoke-Psql 'postgres' @('-c', "drop database if exists $db")
  Invoke-Psql 'postgres' @('-c', "create database $db")
  '== shim';      Invoke-Psql $db @('-f', (Join-Path $PSScriptRoot 'shim_push.sql'))
  '== 66 first';  Invoke-Psql $db @('-1', '-f', (Join-Path $sql '66_PUSH_TEST.sql'))
  '== 66 again';  Invoke-Psql $db @('-1', '-f', (Join-Path $sql '66_PUSH_TEST.sql'))
  '== 67';        Invoke-Psql $db @('-1', '-f', (Join-Path $sql '67_TEST_PUSH_TEST.sql'))
  '== rollback';  Invoke-Psql $db @('-1', '-f', (Join-Path $sql '66_ROLLBACK_PUSH_TEST.sql'))
  '== after rollback, service_role can call (expect f)'
  Invoke-Psql $db @('-At', '-c', "select has_function_privilege('service_role', 'public.push_test_targets(uuid, text)', 'execute')")
  Invoke-Psql 'postgres' @('-c', "drop database $db")
} | Tee-Object -FilePath $log
$env:PGPASSWORD = $null
Write-Host "Done. Tell Claude: local test done."
