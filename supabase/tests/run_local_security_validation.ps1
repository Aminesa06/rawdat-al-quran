[CmdletBinding()]
param(
  [switch]$RunStorageRuntime,
  [switch]$RunFlutterUnit,
  [switch]$RunReportDeleteProbe
)

$ErrorActionPreference = 'Stop'

# Local-only runner. It never applies migrations, resets the database, or creates
# fixtures. Runtime fixture provisioning must be performed separately with an
# explicitly owned fixture manifest.

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$configPath = Join-Path $projectRoot 'supabase/config.jsonc'
$parserPath = Join-Path $PSScriptRoot 'run_local_security_validation_parser.ps1'
if (-not (Test-Path -LiteralPath $parserPath)) {
  throw "Missing migration-list parser: $parserPath"
}
. $parserPath
$baseUrl = if ($env:SUPABASE_LOCAL_URL) { $env:SUPABASE_LOCAL_URL.TrimEnd('/') } else { 'http://127.0.0.1:54321' }

if ($baseUrl -notin @('http://127.0.0.1:54321', 'http://localhost:54321')) {
  throw "Refusing to run: SUPABASE_LOCAL_URL must target local API port 54321."
}
if (-not (Test-Path -LiteralPath $configPath)) {
  throw "Missing local Supabase config: $configPath"
}
$config = Get-Content -LiteralPath $configPath -Raw
if ($config -notmatch '"project_id"\s*:\s*"rawdat_al_quran"' -or
    $config -notmatch '"port"\s*:\s*54321' -or
    $config -notmatch '"port"\s*:\s*54322') {
  throw 'Refusing to run: local project or expected API/DB ports were not confirmed.'
}
if ($env:SUPABASE_LINKED -eq 'true' -or $env:SUPABASE_DB_URL -match '(?i)(supabase\.co|pooler\.supabase|postgresql://(?!127\.0\.0\.1|localhost))') {
  throw 'Refusing to run: linked or non-local database settings detected.'
}

function Test-LocalPort([string]$HostName, [int]$Port) {
  $client = [Net.Sockets.TcpClient]::new()
  try {
    $task = $client.ConnectAsync($HostName, $Port)
    if (-not $task.Wait(1500)) { return $false }
    return $client.Connected
  } catch { return $false }
  finally { $client.Dispose() }
}

if (-not (Test-LocalPort '127.0.0.1' 54321)) { throw 'Local API 127.0.0.1:54321 is unreachable.' }
if (-not (Test-LocalPort '127.0.0.1' 54322)) { throw 'Local PostgreSQL 127.0.0.1:54322 is unreachable.' }

$telemetry = $env:SUPABASE_TELEMETRY_DISABLED
$tracking = $env:DO_NOT_TRACK
$env:SUPABASE_TELEMETRY_DISABLED = '1'
$env:DO_NOT_TRACK = '1'
try {
  $supabaseCommand = Get-Command supabase -CommandType Application -ErrorAction Stop
  $stdoutPath = [System.IO.Path]::GetTempFileName()
  $stderrPath = [System.IO.Path]::GetTempFileName()
  $migrationExitCode = $null
  $migrationStdout = ''
  $migrationStderr = ''
  try {
    # Start-Process keeps native stderr out of PowerShell's error stream. This is
    # compatible with Windows PowerShell 5.1 and PowerShell 7.
    $migrationProcess = Start-Process -FilePath $supabaseCommand.Source `
      -ArgumentList @('migration', 'list') `
      -NoNewWindow -Wait -PassThru `
      -RedirectStandardOutput $stdoutPath `
      -RedirectStandardError $stderrPath
    $migrationExitCode = $migrationProcess.ExitCode
    $migrationStdout = Get-Content -LiteralPath $stdoutPath -Raw -ErrorAction SilentlyContinue
    $migrationStderr = Get-Content -LiteralPath $stderrPath -Raw -ErrorAction SilentlyContinue
  } finally {
    Remove-Item -LiteralPath $stdoutPath, $stderrPath -Force -ErrorAction SilentlyContinue
  }
  if ($null -eq $migrationExitCode -or $migrationExitCode -ne 0) {
    $stdoutLength = if ($null -eq $migrationStdout) { 0 } else { $migrationStdout.Length }
    $stderrLength = if ($null -eq $migrationStderr) { 0 } else { $migrationStderr.Length }
    throw "supabase migration list failed with exit code $migrationExitCode (captured stdout length $stdoutLength, stderr length $stderrLength)."
  }
  $migrationEvidence = Assert-LocalMigrationListOutput `
    -Stdout $migrationStdout `
    -Stderr $migrationStderr `
    -ExitCode $migrationExitCode `
    -FirstMigration 1 `
    -LastMigration 25
  Write-Host 'PASS: Local migration target confirmed.' -ForegroundColor Green
  Write-Host "PASS: Migration history contains $($migrationEvidence.FirstMigration)-$($migrationEvidence.LastMigration)." -ForegroundColor Green
} finally {
  if ($null -eq $telemetry) { Remove-Item Env:SUPABASE_TELEMETRY_DISABLED -ErrorAction SilentlyContinue } else { $env:SUPABASE_TELEMETRY_DISABLED = $telemetry }
  if ($null -eq $tracking) { Remove-Item Env:DO_NOT_TRACK -ErrorAction SilentlyContinue } else { $env:DO_NOT_TRACK = $tracking }
}

$psql = Get-Command psql -ErrorAction SilentlyContinue
if ($null -eq $psql) {
  Write-Host 'psql is not available; checking the installed Supabase CLI for db query --local --file support.' -ForegroundColor Yellow
  $supabaseCommand = Get-Command supabase -CommandType Application -ErrorAction Stop
  $helpOut = [System.IO.Path]::GetTempFileName()
  $helpErr = [System.IO.Path]::GetTempFileName()
  try {
    $helpProcess = Start-Process -FilePath $supabaseCommand.Source `
      -ArgumentList @('db', 'query', '--help') `
      -NoNewWindow -Wait -PassThru `
      -RedirectStandardOutput $helpOut `
      -RedirectStandardError $helpErr
    $helpExitCode = $helpProcess.ExitCode
    $helpText = "$(Get-Content -LiteralPath $helpOut -Raw -ErrorAction SilentlyContinue)`n$(Get-Content -LiteralPath $helpErr -Raw -ErrorAction SilentlyContinue)"
  } finally {
    Remove-Item -LiteralPath $helpOut, $helpErr -Force -ErrorAction SilentlyContinue
  }
  $sqlFiles = @('qr_attendance_test.sql', 'student_csv_documents_security_test.sql', 'admin_documents_size_limit_test.sql')
  function Assert-CatalogSqlReadOnly([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { throw "Missing catalog test: $Path" }
    $sqlText = Get-Content -LiteralPath $Path -Raw
    # These are fixed catalog checks. Reject statement-level mutations, while
    # allowing valid SQL inside the read-only DO/transaction blocks and psql
    # directives such as \set. The SQL is still executed with ON_ERROR_STOP.
    $mutatingLines = @($sqlText -split "`r?`n" | Where-Object {
      $line = $_.Trim()
      $line -and $line -notmatch '^--' -and
        $line -match '^(INSERT|UPDATE|DELETE|CREATE|ALTER|DROP|GRANT|REVOKE|TRUNCATE|COPY|CALL)\b'
    })
    if ($mutatingLines.Count -gt 0) {
      throw "Refusing to run catalog test '$Path': mutating SQL statement detected."
    }
    return $sqlText
  }

  if ($helpExitCode -eq 0 -and $helpText -match '(?m)db query' -and $helpText -match '(?m)--file' -and $helpText -match '(?m)--local') {
    foreach ($sqlFile in $sqlFiles) {
      $path = Join-Path $PSScriptRoot $sqlFile
      $sqlText = Assert-CatalogSqlReadOnly $path

      $queryOut = [System.IO.Path]::GetTempFileName()
      $queryErr = [System.IO.Path]::GetTempFileName()
      try {
        $queryProcess = Start-Process -FilePath $supabaseCommand.Source `
          -ArgumentList @('db', 'query', '--local', '--file', $path) `
          -NoNewWindow -Wait -PassThru `
          -RedirectStandardOutput $queryOut `
          -RedirectStandardError $queryErr
        $queryExitCode = $queryProcess.ExitCode
        $queryStdout = Get-Content -LiteralPath $queryOut -Raw -ErrorAction SilentlyContinue
        $queryStderr = Get-Content -LiteralPath $queryErr -Raw -ErrorAction SilentlyContinue
      } finally {
        Remove-Item -LiteralPath $queryOut, $queryErr -Force -ErrorAction SilentlyContinue
      }
      if ($queryExitCode -ne 0) { throw "FAIL: Supabase CLI SQL test $sqlFile exited with code $queryExitCode." }
      if (("$queryStdout`n$queryStderr") -notmatch '(?im)^\s*Target:\s*local stack \(127\.0\.0\.1:54322\)\s*$') {
        throw "Refusing to accept SQL test '$sqlFile': exact Local target was not confirmed."
      }
      Write-Host "PASS: SQL catalog test $sqlFile via supabase db query --local --file" -ForegroundColor Green
    }
  } else {
    Write-Host 'Supabase CLI file-query capability was not confirmed; checking the local Docker PostgreSQL container.' -ForegroundColor Yellow
    $docker = Get-Command docker -CommandType Application -ErrorAction SilentlyContinue
    if ($null -eq $docker) { throw 'BLOCKED: psql is unavailable, CLI file-query is unsupported, and Docker CLI is unavailable.' }
    $dockerPath = [string](@($docker | Select-Object -First 1).Source)
    if ([string]::IsNullOrWhiteSpace($dockerPath)) { throw 'BLOCKED: Docker executable path could not be resolved safely.' }

    $listOut = [System.IO.Path]::GetTempFileName()
    $listErr = [System.IO.Path]::GetTempFileName()
    try {
      $listProcess = Start-Process -FilePath $dockerPath `
        -ArgumentList @('ps', '--filter', 'label=com.supabase.cli.project=rawdat_al_quran', '--format', '{{.ID}}|{{.Names}}|{{.Image}}') `
        -NoNewWindow -Wait -PassThru -RedirectStandardOutput $listOut -RedirectStandardError $listErr
      $listExitCode = $listProcess.ExitCode
      $containerLines = @(Get-Content -LiteralPath $listOut -ErrorAction SilentlyContinue | Where-Object { $_ -match '\|' })
    } finally {
      Remove-Item -LiteralPath $listOut, $listErr -Force -ErrorAction SilentlyContinue
    }
    if ($listExitCode -ne 0) { throw "BLOCKED: Docker is unavailable or inaccessible (docker ps exit code $listExitCode)." }
    # Match the Supabase PostgreSQL image itself, not postgres-meta, postgrest,
    # or another service whose image name merely contains "postgres".
    $dbCandidates = @($containerLines | Where-Object { ($_ -split '\|', 3)[2] -match '(?i)(?:^|/)supabase/postgres(?::|@)' })
    if ($dbCandidates.Count -ne 1) { throw "BLOCKED: expected exactly one PostgreSQL container for project rawdat_al_quran; found $($dbCandidates.Count)." }
    $containerId = ($dbCandidates[0] -split '\|', 3)[0]

    $portOut = [System.IO.Path]::GetTempFileName(); $portErr = [System.IO.Path]::GetTempFileName()
    try {
      $portProcess = Start-Process -FilePath $dockerPath -ArgumentList @('port', $containerId, '5432/tcp') -NoNewWindow -Wait -PassThru -RedirectStandardOutput $portOut -RedirectStandardError $portErr
      $portExitCode = $portProcess.ExitCode
      $publishedPort = Get-Content -LiteralPath $portOut -Raw -ErrorAction SilentlyContinue
    } finally { Remove-Item -LiteralPath $portOut, $portErr -Force -ErrorAction SilentlyContinue }
    # Docker reports the same local publish as 0.0.0.0:54322 and [::]:54322
    # on this machine. The migration target and host port checks above still
    # require the runner to reach the local service at 127.0.0.1:54322.
    if ($portExitCode -ne 0 -or $publishedPort -notmatch '(?m)^(127\.0\.0\.1|0\.0\.0\.0|\[::\]):54322\s*$') { throw 'BLOCKED: selected PostgreSQL container is not published on the expected local port 54322.' }

    $versionOut = [System.IO.Path]::GetTempFileName(); $versionErr = [System.IO.Path]::GetTempFileName()
    try {
      $versionProcess = Start-Process -FilePath $dockerPath -ArgumentList @('exec', $containerId, 'psql', '--version') -NoNewWindow -Wait -PassThru -RedirectStandardOutput $versionOut -RedirectStandardError $versionErr
      $versionExitCode = $versionProcess.ExitCode
    } finally { Remove-Item -LiteralPath $versionOut, $versionErr -Force -ErrorAction SilentlyContinue }
    if ($versionExitCode -ne 0) { throw 'BLOCKED: psql is not available inside the selected local PostgreSQL container.' }

    foreach ($sqlFile in $sqlFiles) {
      $path = Join-Path $PSScriptRoot $sqlFile
      $sqlText = Assert-CatalogSqlReadOnly $path
      $psi = New-Object System.Diagnostics.ProcessStartInfo
       $psi.FileName = $dockerPath
      $psi.Arguments = "exec -i $containerId psql -v ON_ERROR_STOP=1 -U postgres -d postgres"
      $psi.UseShellExecute = $false
      $psi.CreateNoWindow = $true
      $psi.RedirectStandardInput = $true
      $psi.RedirectStandardOutput = $true
      $psi.RedirectStandardError = $true
      $process = New-Object System.Diagnostics.Process
      $process.StartInfo = $psi
      [void]$process.Start()
      $process.StandardInput.Write($sqlText)
      $process.StandardInput.Close()
      $dockerStdout = $process.StandardOutput.ReadToEnd()
      $dockerStderr = $process.StandardError.ReadToEnd()
      $process.WaitForExit()
      if ($process.ExitCode -ne 0) { throw "FAIL: Docker PostgreSQL SQL test $sqlFile exited with code $($process.ExitCode)." }
      Write-Host "PASS: SQL catalog test $sqlFile via local PostgreSQL container" -ForegroundColor Green
    }
  }
} else {
  $sqlFiles = @(
    'qr_attendance_test.sql',
    'student_csv_documents_security_test.sql',
    'admin_documents_size_limit_test.sql'
  )
  foreach ($sqlFile in $sqlFiles) {
    $path = Join-Path $PSScriptRoot $sqlFile
    [void](Assert-CatalogSqlReadOnly $path)
    & $psql.Source -h 127.0.0.1 -p 54322 -U postgres -d postgres -v ON_ERROR_STOP=1 -f $path
    if ($LASTEXITCODE -ne 0) { throw "FAIL: SQL test $sqlFile exited with code $LASTEXITCODE." }
    Write-Host "PASS: SQL catalog test $sqlFile" -ForegroundColor Green
  }
}

if ($RunStorageRuntime) {
  $storageScript = Join-Path $PSScriptRoot 'storage_security_test.ps1'
  if (-not (Test-Path -LiteralPath $storageScript)) { throw 'Storage runtime script is missing.' }
  if ([string]::IsNullOrWhiteSpace($env:SUPABASE_LOCAL_PUBLISHABLE_KEY) -or
      [string]::IsNullOrWhiteSpace($env:SUPABASE_LOCAL_SECRET_KEY)) {
    throw 'Storage runtime requires local keys in the current PowerShell process; none were printed or read from files.'
  }
  & $storageScript
  if ($LASTEXITCODE -ne 0) { throw "FAIL: storage_security_test.ps1 exited with code $LASTEXITCODE." }
  Write-Host 'PASS: Storage runtime script completed.' -ForegroundColor Green
} else {
  Write-Host 'NOT RUN: Storage runtime fixture test (use -RunStorageRuntime only with owned local fixtures).' -ForegroundColor Cyan
}

if ($RunReportDeleteProbe) {
  $probeScript = Join-Path $PSScriptRoot 'run_report_delete_authorization_probe.ps1'
  if (-not (Test-Path -LiteralPath $probeScript -PathType Leaf)) { throw 'Report delete probe bridge is missing.' }
  & $probeScript
  if ($LASTEXITCODE -ne 0) { throw "FAIL/BLOCKED: report delete probe bridge exited with code $LASTEXITCODE." }
  Write-Host 'PASS: report delete authorization probe completed against local owned fixtures.' -ForegroundColor Green
} else {
  Write-Host 'NOT RUN: report delete authorization probe (use -RunReportDeleteProbe only with the current owned fixture manifest).' -ForegroundColor Cyan
}

if ($RunFlutterUnit) {
  & flutter test test/student_csv_transfer_service_test.dart --reporter expanded
  if ($LASTEXITCODE -ne 0) { throw "FAIL/BLOCKED: focused Flutter test exited with code $LASTEXITCODE." }
  Write-Host 'PASS: focused Flutter CSV test completed.' -ForegroundColor Green
} else {
  Write-Host 'NOT RUN: Flutter tests (use -RunFlutterUnit explicitly).' -ForegroundColor Cyan
}
