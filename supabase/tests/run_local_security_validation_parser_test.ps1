[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'run_local_security_validation_parser.ps1')

function Assert-Throws([scriptblock]$Action, [string]$Name) {
  try { & $Action; throw "Expected rejection did not occur: $Name" }
  catch { if ($_.Exception.Message -like 'Expected rejection did not occur:*') { throw }; Write-Host "PASS: $Name" -ForegroundColor Green }
}

$realStdout = @'
   Local  | Local DB | Time (UTC)
   -------|----------|----------
   `0001` | `0001`   | `0001`
   `0002` | `0002`   | `0002`
   `0003` | `0003`   | `0003`
   `0004` | `0004`   | `0004`
   `0005` | `0005`   | `0005`
   `0006` | `0006`   | `0006`
   `0007` | `0007`   | `0007`
   `0008` | `0008`   | `0008`
   `0009` | `0009`   | `0009`
   `0010` | `0010`   | `0010`
   `0011` | `0011`   | `0011`
   `0012` | `0012`   | `0012`
   `0013` | `0013`   | `0013`
   `0014` | `0014`   | `0014`
   `0015` | `0015`   | `0015`
   `0016` | `0016`   | `0016`
   `0017` | `0017`   | `0017`
   `0018` | `0018`   | `0018`
   `0019` | `0019`   | `0019`
   `0020` | `0020`   | `0020`
   `0021` | `0021`   | `0021`
   `0022` | `0022`   | `0022`
   `0023` | `0023`   | `0023`
   `0024` | `0024`   | `0024`
   `0025` | `0025`   | `0025`
'@
$realStderr = @'
Target: local stack (127.0.0.1:54322)
Skipping migration 0005_reports_storage_bucket.sql.accidental-instructions.bak... (file name must match pattern "<timestamp>_name.sql")
'@

$result = Assert-LocalMigrationListOutput -Stdout $realStdout -Stderr $realStderr -ExitCode 0
if ($result.Target -ne 'local stack (127.0.0.1:54322)' -or $result.RowCount -ne 25) { throw 'Real CLI fixture was not parsed correctly.' }
Write-Host 'PASS: real CLI-shaped Local output accepted.' -ForegroundColor Green

$realJsonStdout = @'
{"migrations":[{"local":"0001","remote":"0001","time":"0001"},{"local":"0002","remote":"0002","time":"0002"},{"local":"0003","remote":"0003","time":"0003"},{"local":"0004","remote":"0004","time":"0004"},{"local":"0005","remote":"0005","time":"0005"},{"local":"0006","remote":"0006","time":"0006"},{"local":"0007","remote":"0007","time":"0007"},{"local":"0008","remote":"0008","time":"0008"},{"local":"0009","remote":"0009","time":"0009"},{"local":"0010","remote":"0010","time":"0010"},{"local":"0011","remote":"0011","time":"0011"},{"local":"0012","remote":"0012","time":"0012"},{"local":"0013","remote":"0013","time":"0013"},{"local":"0014","remote":"0014","time":"0014"},{"local":"0015","remote":"0015","time":"0015"},{"local":"0016","remote":"0016","time":"0016"},{"local":"0017","remote":"0017","time":"0017"},{"local":"0018","remote":"0018","time":"0018"},{"local":"0019","remote":"0019","time":"0019"},{"local":"0020","remote":"0020","time":"0020"},{"local":"0021","remote":"0021","time":"0021"},{"local":"0022","remote":"0022","time":"0022"},{"local":"0023","remote":"0023","time":"0023"},{"local":"0024","remote":"0024","time":"0024"},{"local":"0025","remote":"0025","time":"0025"}],"message":"Migrations listed","target":{"kind":"local","host":"127.0.0.1","port":54322}}
'@
$jsonResult = Assert-LocalMigrationListOutput -Stdout $realJsonStdout -Stderr $realStderr -ExitCode 0
if ($jsonResult.Target -ne 'local stack (127.0.0.1:54322)' -or $jsonResult.RowCount -ne 25) { throw 'Real JSON CLI fixture was not parsed correctly.' }
Write-Host 'PASS: real CLI-shaped JSON output accepted.' -ForegroundColor Green
Assert-Throws { Assert-LocalMigrationListOutput -Stdout ($realJsonStdout -replace '"kind":"local"', '"kind":"remote"') -Stderr $realStderr } 'JSON remote target rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout ($realJsonStdout -replace '"local":"0025","remote":"0025"', '"local":"0024","remote":"0025"') -Stderr $realStderr } 'JSON missing Local migration rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout ($realJsonStdout -replace '"local":"0025","remote":"0025"', '"local":"0025","remote":"0024"') -Stderr $realStderr } 'JSON missing Local DB migration rejected'

Assert-Throws { Assert-LocalMigrationListOutput -Stdout $realStdout -Stderr 'Target: remote project' } 'remote target rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout $realStdout -Stderr 'status output without target' } 'unknown target rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout ($realStdout -replace '  `0025` \| `0025`   \| `0025`', '') -Stderr $realStderr } 'missing Local and Local DB migration rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout ($realStdout -replace '  `0025` \| `0025`   \| `0025`', '  `0024` | `0025` | `0025`') -Stderr $realStderr } 'missing Local migration rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout ($realStdout -replace '  `0025` \| `0025`   \| `0025`', '  `0025` | `0024` | `0025`') -Stderr $realStderr } 'missing Local DB migration rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout ($realStdout -replace '  `0025` \| `0025`   \| `0025`', '  `0025` | `0025` | `0025` | extra') -Stderr $realStderr } 'malformed row rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout ($realStdout -replace '  `0025` \| `0025`   \| `0025`', '  `0024` | `0024` | `0024`') -Stderr $realStderr } 'duplicate migration rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout ($realStdout -replace '  `0025` \| `0025`   \| `0025`', '  `0025` | `` | `0025`') -Stderr $realStderr } 'missing Local DB value rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout $realStdout -Stderr $realStderr -ExitCode 1 } 'nonzero exit code rejected'
Assert-Throws { Assert-LocalMigrationListOutput -Stdout ($realStdout -replace '   -------\|----------\|----------', '   --------|not-a-separator|----------') -Stderr $realStderr } 'unknown pipe row rejected'

Write-Host 'All migration-list parser tests passed.' -ForegroundColor Green
