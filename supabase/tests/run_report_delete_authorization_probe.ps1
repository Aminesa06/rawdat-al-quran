[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# Local-only bridge for report_delete_authorization_probe_test.sql.
# It reads the owned Storage manifest, resolves the two Storage versions from
# the local PostgreSQL container, records them in that same run manifest, and
# passes only those bound values to psql. It never creates fixtures or cleans
# them up. It updates only the two version fields in the existing manifest.

$projectRoot = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$configPath = Join-Path $projectRoot 'supabase/config.jsonc'
$statePath = Join-Path $PSScriptRoot 'storage_test_fixture_state_v2.json'
$manifestPath = Join-Path $PSScriptRoot 'storage_security_run_manifest.json'
$sqlPath = Join-Path $PSScriptRoot 'report_delete_authorization_probe_test.sql'

if (-not (Test-Path -LiteralPath $configPath -PathType Leaf) -or
    -not (Test-Path -LiteralPath $statePath -PathType Leaf) -or
    -not (Test-Path -LiteralPath $manifestPath -PathType Leaf) -or
    -not (Test-Path -LiteralPath $sqlPath -PathType Leaf)) {
  throw 'Refusing probe: local config, fixture state, run manifest, or SQL test is missing.'
}

$config = Get-Content -LiteralPath $configPath -Raw
if ($config -notmatch '"project_id"\s*:\s*"rawdat_al_quran"' -or
    $config -notmatch '"port"\s*:\s*54321' -or
    $config -notmatch '"port"\s*:\s*54322') {
  throw 'Refusing probe: the expected rawdat_al_quran local project and ports were not confirmed.'
}
if ($env:SUPABASE_LOCAL_URL -and $env:SUPABASE_LOCAL_URL.TrimEnd('/') -notin @('http://127.0.0.1:54321', 'http://localhost:54321')) {
  throw 'Refusing probe: SUPABASE_LOCAL_URL is not a local API endpoint.'
}
if ($env:SUPABASE_LINKED -eq 'true' -or $env:SUPABASE_DB_URL -match '(?i)(supabase\.co|pooler\.supabase|postgresql://(?!127\.0\.0\.1|localhost))') {
  throw 'Refusing probe: linked or non-local database settings detected.'
}

$state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
if ($state.marker -ne 'rawdat-storage-security-fixture-v2' -or
    [string]::IsNullOrWhiteSpace($state.run_id) -or
    $manifest.fixture_marker -ne $state.marker -or
    $manifest.run_id -ne $state.run_id) {
  throw 'Refusing probe: fixture marker or run_id does not match the current owned run.'
}
if ($null -eq $manifest.report_probe -or
    [string]::IsNullOrWhiteSpace($manifest.report_probe.registered_report_path)) {
  throw 'Refusing probe: report_probe manifest section is missing.'
}

function Assert-SafeManifestValue([string]$Name, [string]$Value, [string]$Pattern) {
  if ([string]::IsNullOrWhiteSpace($Value) -or $Value -notmatch $Pattern) {
    throw "Refusing probe: manifest value '$Name' is missing or has an unsafe format."
  }
}

Assert-SafeManifestValue 'registered_report_path' ([string]$manifest.report_probe.registered_report_path) '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'

$ownedReportPaths = @($manifest.report_paths | ForEach-Object { [string]$_ })
$ownedGroupId = [string]$manifest.groups.own.id
Assert-SafeManifestValue 'owned_group_id' $ownedGroupId '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'

# Prefer the explicitly recorded probe path. If an older manifest has a stale
# report_probe path, allow exactly one replacement only when the same manifest
# proves that it is a live, custom-path object outside report_paths and under
# this run's owned group. The chosen value remains in memory; the manifest is
# never rewritten by this bridge.
$liveOrphanCandidates = @($manifest.objects | Where-Object {
  $_.state -eq 'created' -and
  $_.path -notin $ownedReportPaths -and
  $_.path -match "^custom/$([regex]::Escape($ownedGroupId))/[^/]+\.pdf$"
})
$probeOrphanPath = [string]$manifest.report_probe.orphan_path
$explicitOrphanEntries = @($manifest.objects | Where-Object {
  $_.path -eq $probeOrphanPath -and
  $_.state -eq 'created' -and
  $_.path -notin $ownedReportPaths
})
$explicitOrphanIsOwned = $false
if ($explicitOrphanEntries.Count -eq 1) {
  $orphanEntry = $explicitOrphanEntries[0]
  $explicitOrphanIsOwned = [string]$orphanEntry.bucket_id -eq 'reports' -and
    [string]$orphanEntry.run_id -eq [string]$state.run_id -and
    [string]$orphanEntry.fixture_marker -eq [string]$state.marker -and
    [string]$orphanEntry.owner_group_id -eq $ownedGroupId
}
if (-not $explicitOrphanIsOwned) {
  if ($liveOrphanCandidates.Count -ne 1) {
    throw "Refusing probe: the current run has no uniquely owned live orphan object (found $($liveOrphanCandidates.Count)); the manifest must be refreshed by an explicitly owned fixture run."
  }
  $probeOrphanPath = [string]$liveOrphanCandidates[0].path
}
Assert-SafeManifestValue 'orphan_path' $probeOrphanPath '^(monthly|annual|custom)/[^/]+/[^/]+\.pdf$'
if ($probeOrphanPath -eq $manifest.report_probe.registered_report_path) {
  throw 'Refusing probe: orphan and registered report paths are identical.'
}
if (@($manifest.report_paths | Where-Object { $_ -eq $manifest.report_probe.registered_report_path }).Count -ne 1) {
  throw 'Refusing probe: the current run does not own exactly one registered report path.'
}

$roleVariables = [ordered]@{
  admin_user_id = [string]$manifest.users.admin.id
  main_user_id = [string]$manifest.users.main.id
  secondary_user_id = [string]$manifest.users.secondary.id
  instructor_user_id = [string]$manifest.users.instructor.id
  inactive_user_id = [string]$manifest.users.inactive.id
}
foreach ($entry in $roleVariables.GetEnumerator()) {
  Assert-SafeManifestValue $entry.Key $entry.Value '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
}

$docker = Get-Command docker -CommandType Application -ErrorAction SilentlyContinue
if ($null -eq $docker) { throw 'BLOCKED: Docker CLI is unavailable in this PowerShell session.' }
$dockerPath = [string](@($docker | Select-Object -First 1).Source)

function Invoke-ProcessWithInput {
  param([string]$FilePath, [string[]]$Arguments, [string]$InputText)
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $FilePath
  $psi.Arguments = ($Arguments | ForEach-Object { if ($_ -match '^[A-Za-z0-9_./:@={}{}|%,-]+$') { $_ } else { throw "Unsafe native argument format: $_" } }) -join ' '
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardInput = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $process = New-Object System.Diagnostics.Process
  $process.StartInfo = $psi
  [void]$process.Start()
  $process.StandardInput.Write($InputText)
  $process.StandardInput.Close()
  $stdout = $process.StandardOutput.ReadToEnd()
  $stderr = $process.StandardError.ReadToEnd()
  $process.WaitForExit()
  return [pscustomobject]@{ ExitCode = $process.ExitCode; Stdout = $stdout; Stderr = $stderr }
}

$list = Invoke-ProcessWithInput -FilePath $dockerPath -Arguments @('ps','--filter','label=com.supabase.cli.project=rawdat_al_quran','--format','{{.ID}}|{{.Image}}') -InputText ''
if ($list.ExitCode -ne 0) { throw "BLOCKED: docker ps failed with exit code $($list.ExitCode)." }
$dbCandidates = @($list.Stdout -split "`r?`n" | Where-Object { $_ -match '(?i)\|(?:.*/)?supabase/postgres(?::|@)' })
if ($dbCandidates.Count -ne 1) { throw "BLOCKED: expected one rawdat_al_quran PostgreSQL container; found $($dbCandidates.Count)." }
$containerId = ($dbCandidates[0] -split '\|', 2)[0]
Assert-SafeManifestValue 'container_id' $containerId '^[0-9a-fA-F]+$'

$port = Invoke-ProcessWithInput -FilePath $dockerPath -Arguments @('port',$containerId,'5432/tcp') -InputText ''
if ($port.ExitCode -ne 0 -or $port.Stdout -notmatch '(?m)^(127\.0\.0\.1|0\.0\.0\.0|\[::\]):54322\s*$') {
  throw 'BLOCKED: selected PostgreSQL container is not published on local port 54322.'
}
$version = Invoke-ProcessWithInput -FilePath $dockerPath -Arguments @('exec',$containerId,'psql','--version') -InputText ''
if ($version.ExitCode -ne 0) { throw 'BLOCKED: psql is unavailable inside the selected local PostgreSQL container.' }

$query = @"
SELECT json_build_object(
  'orphan_version', (SELECT version FROM storage.objects WHERE bucket_id = 'reports' AND name = :'orphan_path'),
  'registered_report_version', (SELECT objects.version FROM storage.objects AS objects JOIN public.reports AS reports ON reports.storage_path = objects.name WHERE objects.bucket_id = 'reports' AND objects.name = :'registered_report_path' LIMIT 1)
)::text;
"@
$queryArgs = @('exec','-i',$containerId,'psql','--set=ON_ERROR_STOP=1','-At','-U','postgres','-d','postgres',"--set=orphan_path=$probeOrphanPath","--set=registered_report_path=$($manifest.report_probe.registered_report_path)")
$resolved = Invoke-ProcessWithInput -FilePath $dockerPath -Arguments $queryArgs -InputText $query
if ($resolved.ExitCode -ne 0) { throw 'FAIL: local fixture version lookup failed.' }
$resolvedJson = $resolved.Stdout.Trim() | ConvertFrom-Json
Assert-SafeManifestValue 'orphan_version' ([string]$resolvedJson.orphan_version) '^[^\s]+$'
Assert-SafeManifestValue 'registered_report_version' ([string]$resolvedJson.registered_report_version) '^[^\s]+$'

$manifest.report_probe.orphan_version = [string]$resolvedJson.orphan_version
$manifest.report_probe.registered_report_version = [string]$resolvedJson.registered_report_version
$manifest | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $manifestPath -Encoding UTF8

$sql = Get-Content -LiteralPath $sqlPath -Raw
$sqlArgs = @('exec','-i',$containerId,'psql','--set=ON_ERROR_STOP=1','-U','postgres','-d','postgres')
foreach ($entry in $roleVariables.GetEnumerator()) { $sqlArgs += "--set=$($entry.Key)=$($entry.Value)" }
$sqlArgs += "--set=orphan_path=$probeOrphanPath"
$sqlArgs += "--set=orphan_version=$($manifest.report_probe.orphan_version)"
$sqlArgs += "--set=registered_report_path=$($manifest.report_probe.registered_report_path)"
$sqlArgs += "--set=registered_report_version=$($manifest.report_probe.registered_report_version)"
$result = Invoke-ProcessWithInput -FilePath $dockerPath -Arguments $sqlArgs -InputText $sql
if ($result.ExitCode -ne 0) {
  $safeStderr = [string]$result.Stderr
  $safeStdout = [string]$result.Stdout
  foreach ($secretPattern in @(
    '(?i)(Bearer\s+)[^\s]+',
    '(?i)(postgres(?:ql)?://)[^\s]+',
    '(?i)(password\s*[=:]\s*)[^\s]+'
  )) {
    $safeStderr = [regex]::Replace($safeStderr, $secretPattern, '$1[REDACTED]')
    $safeStdout = [regex]::Replace($safeStdout, $secretPattern, '$1[REDACTED]')
  }
  $diagnostic = "FAIL: report authorization SQL test exited with code $($result.ExitCode).`nSTDERR:`n$($safeStderr.Trim())"
  if (-not [string]::IsNullOrWhiteSpace($safeStdout)) {
    $diagnostic += "`nSTDOUT:`n$($safeStdout.Trim())"
  }
  throw $diagnostic
}
Write-Host 'PASS: report authorization SQL test executed against the owned local fixture run.' -ForegroundColor Green
