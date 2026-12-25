[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# Read-only inspection of locally owned Storage fixtures.
# This script never signs in, invokes test/cleanup scripts, or writes project files.

$baseUrl = if ($env:SUPABASE_LOCAL_URL) {
  $env:SUPABASE_LOCAL_URL.TrimEnd('/')
} else {
  'http://127.0.0.1:54321'
}

if ($baseUrl -notin @('http://127.0.0.1:54321', 'http://localhost:54321')) {
  throw 'BLOCKED: SUPABASE_LOCAL_URL must be the local API endpoint 127.0.0.1:54321 or localhost:54321.'
}

$scriptRoot = $PSScriptRoot
$runManifestPath = Join-Path $scriptRoot 'storage_security_run_manifest.json'
$fixtureStatePath = Join-Path $scriptRoot 'storage_test_fixture_state_v2.json'

if (-not (Test-Path -LiteralPath $runManifestPath -PathType Leaf) -or
    -not (Test-Path -LiteralPath $fixtureStatePath -PathType Leaf)) {
  throw 'BLOCKED: required local fixture manifests are missing.'
}

$runManifest = Get-Content -LiteralPath $runManifestPath -Raw | ConvertFrom-Json
$fixtureState = Get-Content -LiteralPath $fixtureStatePath -Raw | ConvertFrom-Json
if ([string]::IsNullOrWhiteSpace([string]$runManifest.run_id) -or
    [string]$runManifest.run_id -ne [string]$fixtureState.run_id -or
    [string]$runManifest.fixture_marker -ne [string]$fixtureState.marker) {
  throw 'BLOCKED: local fixture manifest marker or run_id does not match.'
}

function Invoke-ProcessCapture {
  param(
    [Parameter(Mandatory = $true)][string]$FilePath,
    [Parameter(Mandatory = $true)][string]$Arguments,
    [string]$InputText
  )

  $startInfo = New-Object System.Diagnostics.ProcessStartInfo
  $startInfo.FileName = $FilePath
  $startInfo.Arguments = $Arguments
  $startInfo.UseShellExecute = $false
  $startInfo.CreateNoWindow = $true
  $startInfo.RedirectStandardOutput = $true
  $startInfo.RedirectStandardError = $true
  $startInfo.RedirectStandardInput = ($null -ne $InputText)

  $process = New-Object System.Diagnostics.Process
  $process.StartInfo = $startInfo
  try {
    [void]$process.Start()
    if ($null -ne $InputText) {
      $process.StandardInput.Write($InputText)
      $process.StandardInput.Close()
    }
    $stdout = $process.StandardOutput.ReadToEnd()
    $stderr = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    return [pscustomobject]@{
      ExitCode = $process.ExitCode
      Stdout = $stdout
      Stderr = $stderr
    }
  } finally {
    $process.Dispose()
  }
}

$databaseAvailable = $false
$databaseError = ''
$dbRows = @()
$registeredPaths = @($runManifest.objects | ForEach-Object { [string]$_.path } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
$registeredPathSet = @{}
foreach ($path in $registeredPaths) { $registeredPathSet[$path] = $true }
$runId = [string]$fixtureState.run_id
$ownGroupId = [string]$fixtureState.groups.own.id
$adminUserId = [string]$fixtureState.users.admin.id

function Get-ManifestBucket([string]$Path) {
  if ($Path -like 'admin-documents/*') {
    return 'admin_documents'
  }
  return 'reports'
}

try {
  $dockerCommand = Get-Command docker -CommandType Application -ErrorAction Stop |
  Select-Object -First 1
  if ($null -eq $dockerCommand) {
    throw 'Docker CLI is unavailable.'
  }

$docker = [string]$dockerCommand.Source
$list = Invoke-ProcessCapture -FilePath $docker `
  -Arguments 'ps --filter "label=com.supabase.cli.project=rawdat_al_quran" --format "{{.ID}}|{{.Image}}"'
if ($list.ExitCode -ne 0) {
  throw "BLOCKED: Docker local container discovery failed (exit code $($list.ExitCode))."
}

$candidates = @($list.Stdout -split "`r?`n" | Where-Object {
  $_ -match '^[0-9a-fA-F]+\|(?:.*/)?supabase/postgres(?::|@)'
})
if ($candidates.Count -ne 1) {
  throw "BLOCKED: expected exactly one rawdat_al_quran PostgreSQL container; found $($candidates.Count)."
}
$containerId = ($candidates[0] -split '\|', 2)[0]

$port = Invoke-ProcessCapture -FilePath $docker -Arguments "port $containerId 5432/tcp"
if ($port.ExitCode -ne 0 -or
    $port.Stdout -notmatch '(?m)^(127\.0\.0\.1|0\.0\.0\.0|\[::\]):54322\s*$') {
  throw 'BLOCKED: selected PostgreSQL container is not published on local port 54322.'
}

function Quote-SqlLiteral([string]$Value) {
  return "'" + $Value.Replace("'", "''") + "'"
}

$pathLiterals = @($registeredPaths | ForEach-Object { Quote-SqlLiteral $_ }) -join ', '
$runLiteral = Quote-SqlLiteral $runId
$groupLiteral = Quote-SqlLiteral $ownGroupId
$adminLiteral = Quote-SqlLiteral $adminUserId

# The query is fixed to one read-only transaction and returns JSON rows only.
# It intentionally includes exact manifest paths plus run-owned naming prefixes
# to detect unrecorded objects without guessing ownership of unrelated objects.
$sql = @"
BEGIN TRANSACTION READ ONLY;
SELECT json_build_object(
  'bucket_id', bucket_id,
  'name', name,
  'version', version,
  'created_at', created_at
)::text
FROM storage.objects
WHERE
  name IN ($pathLiterals)
  OR name LIKE ('%/' || $runLiteral || '-%')
  OR name LIKE ('monthly/' || $groupLiteral || '/%')
  OR name LIKE ('annual/school/%' || $runLiteral || '%.pdf')
  OR name LIKE ('admin-documents/' || $adminLiteral || '/%');
ROLLBACK;
"@

if ($sql -notmatch '(?is)^\s*BEGIN\s+TRANSACTION\s+READ\s+ONLY;.*ROLLBACK;\s*$') {
  throw 'BLOCKED: generated SQL did not pass the read-only transaction guard.'
}

$query = Invoke-ProcessCapture -FilePath $docker `
  -Arguments "exec -i $containerId psql -X -q -v ON_ERROR_STOP=1 -U postgres -d postgres -At" `
  -InputText $sql
if ($query.ExitCode -ne 0) {
  throw "BLOCKED: read-only local database query failed (exit code $($query.ExitCode))."
}

$dbRows = @()
foreach ($line in @($query.Stdout -split "`r?`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })) {
  try {
    $dbRows += ($line | ConvertFrom-Json -ErrorAction Stop)
  } catch {
    throw 'BLOCKED: local database returned an unparseable read-only result.'
  }
}
$databaseAvailable = $true
} catch {
  $databaseError = 'Local database read was unavailable; all dependent resources remain UNKNOWN.'
}

$dbByPath = @{}
foreach ($row in $dbRows) {
  $key = "{0}|{1}" -f [string]$row.bucket_id, [string]$row.name
  if ($dbByPath.ContainsKey($key)) {
    throw "BLOCKED: duplicate storage.objects rows were returned for '$key'."
  }
  $dbByPath[$key] = $row
}

function Get-StorageReadStatus([string]$BucketId, [string]$Path) {
  $encodedBucket = [Uri]::EscapeDataString($BucketId)
  $encodedPath = (($Path -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
  $url = "$baseUrl/storage/v1/object/$encodedBucket/$encodedPath"
  $secretKey = $env:SUPABASE_LOCAL_SECRET_KEY
  if ([string]::IsNullOrWhiteSpace($secretKey)) {
    return [pscustomobject]@{ State = 'UNKNOWN'; Reason = 'SUPABASE_LOCAL_SECRET_KEY is unavailable.' }
  }

  try {
    $response = Invoke-WebRequest -Method GET -Uri $url -Headers @{
      apikey = $secretKey
      Authorization = "Bearer $secretKey"
    } -UseBasicParsing -MaximumRedirection 0 -ErrorAction Stop
    if ([int]$response.StatusCode -eq 200) {
      return [pscustomobject]@{ State = 'PRESENT'; Reason = '' }
    }
    return [pscustomobject]@{ State = 'UNKNOWN'; Reason = "Storage GET returned HTTP $([int]$response.StatusCode)." }
  } catch {
    $webResponse = $_.Exception.Response
    if ($null -eq $webResponse) {
      return [pscustomobject]@{ State = 'UNKNOWN'; Reason = 'Storage GET had no HTTP response.' }
    }
    $status = [int]$webResponse.StatusCode
    $body = [string]$_.ErrorDetails.Message
    if ($status -eq 404) {
      return [pscustomobject]@{ State = 'MISSING'; Reason = '' }
    }
    if ($status -eq 400 -and -not [string]::IsNullOrWhiteSpace($body)) {
      try {
        $errorBody = ConvertFrom-Json -InputObject $body -ErrorAction Stop
        if ([string]$errorBody.statusCode -eq '404') {
          return [pscustomobject]@{ State = 'MISSING'; Reason = '' }
        }
      } catch { }
    }
    return [pscustomobject]@{ State = 'UNKNOWN'; Reason = "Storage GET returned HTTP $status." }
  }
}

$results = @()
foreach ($entry in @($runManifest.objects)) {
  $path = [string]$entry.path
  $bucket = Get-ManifestBucket -Path $path
  $key = "$bucket|$path"
  if (-not $databaseAvailable) {
    $results += [pscustomobject]@{ Bucket = $bucket; Path = $path; State = 'UNKNOWN'; Reason = $databaseError }
    continue
  }
  $dbPresent = $dbByPath.ContainsKey($key)
  $api = Get-StorageReadStatus -BucketId $bucket -Path $path
  $state = 'UNKNOWN'
  $reason = $api.Reason
  if ([string]::IsNullOrWhiteSpace($reason)) {
    if ($entry.state -eq 'created' -and $dbPresent -and $api.State -eq 'PRESENT') {
      $state = 'PRESENT'
    } elseif ($entry.state -eq 'created' -and -not $dbPresent -and $api.State -eq 'MISSING') {
      $state = 'MISSING'
    } elseif ($entry.state -eq 'deleted' -and -not $dbPresent -and $api.State -eq 'MISSING') {
      $state = 'CONFIRMED_DELETED'
    } elseif ($entry.state -eq 'deleted' -and ($dbPresent -or $api.State -eq 'PRESENT')) {
      $state = 'STILL_PRESENT'
    } else {
      $reason = 'Database row and Storage API result were inconsistent.'
    }
  }
  $results += [pscustomobject]@{ Bucket = $bucket; Path = $path; State = $state; Reason = $reason }
}

$knownCandidates = if ($databaseAvailable) { @($dbRows | Where-Object {
  $_.bucket_id -in @('reports', 'admin_documents') -and
  (([string]$_.name -like "*${runId}-*") -or
   ([string]$_.name -like "monthly/${ownGroupId}/*") -or
   ([string]$_.name -like "annual/school/*${runId}*.pdf") -or
   ([string]$_.name -like "admin-documents/${adminUserId}/*"))
}) } else { @() }
foreach ($candidate in $knownCandidates) {
  $candidatePath = [string]$candidate.name
  if (-not $registeredPathSet.ContainsKey($candidatePath)) {
    $candidateBucket = [string]$candidate.bucket_id
    $api = Get-StorageReadStatus -BucketId $candidateBucket -Path $candidatePath
    if ($api.State -eq 'PRESENT' -and $dbByPath.ContainsKey("$candidateBucket|$candidatePath")) {
      $results += [pscustomobject]@{ Bucket = $candidateBucket; Path = $candidatePath; State = 'UNRECORDED'; Reason = 'Matches the current fixture run naming scope but is absent from the manifest.' }
    } else {
      $results += [pscustomobject]@{ Bucket = $candidateBucket; Path = $candidatePath; State = 'UNKNOWN'; Reason = 'Unrecorded candidate could not be confirmed through both database and Storage reads.' }
    }
  }
}

$summary = @{}
foreach ($state in @('PRESENT', 'MISSING', 'CONFIRMED_DELETED', 'STILL_PRESENT', 'UNRECORDED', 'UNKNOWN')) {
  $summary[$state] = @($results | Where-Object State -eq $state).Count
}

Write-Host 'READ-ONLY STORAGE FIXTURE INSPECTION' -ForegroundColor Cyan
Write-Host "Local API: $baseUrl"
Write-Host "Registered created: $(@($runManifest.objects | Where-Object state -eq 'created').Count)"
Write-Host "Registered deleted: $(@($runManifest.objects | Where-Object state -eq 'deleted').Count)"
if (-not $databaseAvailable) {
  Write-Host 'DATABASE_READ: BLOCKED (no resource was classified as MISSING).' -ForegroundColor Yellow
}
foreach ($state in @('PRESENT', 'MISSING', 'CONFIRMED_DELETED', 'STILL_PRESENT', 'UNRECORDED', 'UNKNOWN')) {
  Write-Host ("{0}: {1}" -f $state, $summary[$state])
}
Write-Host "Ownership unresolved: $($summary['UNKNOWN'] + $summary['UNRECORDED'])"

if ($summary['UNKNOWN'] -gt 0 -or $summary['UNRECORDED'] -gt 0) {
  Write-Host 'CLEANUP DECISION: BLOCKED until UNKNOWN/UNRECORDED resources are resolved.' -ForegroundColor Yellow
} else {
  Write-Host 'CLEANUP DECISION: no unresolved ownership states found; no cleanup was performed.' -ForegroundColor Green
}
