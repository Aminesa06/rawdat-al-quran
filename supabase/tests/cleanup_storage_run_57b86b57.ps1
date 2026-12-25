[CmdletBinding()]
param(
  [switch]$Execute
)

$ErrorActionPreference = 'Stop'
$runId = '57b86b57c8634c30a3f475f770f7a958'
$baseUrl = if ($env:SUPABASE_LOCAL_URL) { $env:SUPABASE_LOCAL_URL.TrimEnd('/') } else { 'http://127.0.0.1:54321' }
if ($baseUrl -notin @('http://127.0.0.1:54321', 'http://localhost:54321')) {
  throw 'BLOCKED: cleanup accepts only the local Supabase API endpoint.'
}

$secretKey = $env:SUPABASE_LOCAL_SECRET_KEY
if ([string]::IsNullOrWhiteSpace($secretKey)) {
  throw 'BLOCKED: SUPABASE_LOCAL_SECRET_KEY is required for local management reads.'
}

$manifestPath = Join-Path $PSScriptRoot 'storage_security_run_manifest.json'
$statePath = Join-Path $PSScriptRoot 'storage_test_fixture_state_v2.json'
$probeManifestPaths = @(
  (Join-Path $PSScriptRoot 'report_delete_probe_admin_fixture_manifest.json'),
  (Join-Path $PSScriptRoot 'report_delete_probe_admin_fixture_manifest_v2.json')
)
$executionLogPath = Join-Path $PSScriptRoot 'cleanup_storage_run_57b86b57.execution.json'

foreach ($path in @($manifestPath, $statePath) + $probeManifestPaths) {
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "BLOCKED: missing required manifest '$path'." }
}

$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
if ([string]$manifest.run_id -ne $runId -or [string]$state.run_id -ne $runId -or
    [string]$manifest.fixture_marker -ne [string]$state.marker) {
  throw 'BLOCKED: main manifest, fixture state, or run_id does not match.'
}

$probeManifests = @($probeManifestPaths | ForEach-Object { Get-Content -LiteralPath $_ -Raw | ConvertFrom-Json })
foreach ($probe in $probeManifests) {
  if ([string]$probe.fixture_marker -ne 'rawdat-report-delete-probe-admin-v1' -or
      [string]$probe.purpose -ne 'report_delete_authorization_probe_admin' -or
      [string]::IsNullOrWhiteSpace([string]$probe.auth_user_id)) {
    throw 'BLOCKED: a probe Admin manifest has an invalid marker, purpose, or Auth ID.'
  }
}

function Get-PropertyValue($Object, [string]$Name, [string]$Context) {
  if ($null -eq $Object) { throw "BLOCKED: missing object '$Context'." }
  $property = $Object.PSObject.Properties[$Name]
  if ($null -eq $property) { throw "BLOCKED: missing property '$Context.$Name'." }
  return $property.Value
}

function Invoke-ProcessCapture {
  param([string]$FilePath, [string]$Arguments, [string]$InputText)
  $info = New-Object System.Diagnostics.ProcessStartInfo
  $info.FileName = $FilePath
  $info.Arguments = $Arguments
  $info.UseShellExecute = $false
  $info.CreateNoWindow = $true
  $info.RedirectStandardOutput = $true
  $info.RedirectStandardError = $true
  $info.RedirectStandardInput = ($null -ne $InputText)
  $process = New-Object System.Diagnostics.Process
  $process.StartInfo = $info
  try {
    [void]$process.Start()
    if ($null -ne $InputText) { $process.StandardInput.Write($InputText); $process.StandardInput.Close() }
    $stdout = $process.StandardOutput.ReadToEnd()
    $stderr = $process.StandardError.ReadToEnd()
    $process.WaitForExit()
    return [pscustomobject]@{ ExitCode = $process.ExitCode; Stdout = $stdout; Stderr = $stderr }
  } finally { $process.Dispose() }
}

function Quote-Sql([string]$Value) { return "'" + $Value.Replace("'", "''") + "'" }
function JsonArray([object[]]$Items) { return @($Items | ForEach-Object { $_ }) }

$dockerCommand = Get-Command docker -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($null -eq $dockerCommand) { throw 'BLOCKED: Docker CLI is unavailable; preflight cannot verify the local database.' }
$docker = [string]$dockerCommand.Source
$list = Invoke-ProcessCapture $docker 'ps --filter "label=com.supabase.cli.project=rawdat_al_quran" --format "{{.ID}}|{{.Image}}"' $null
if ($list.ExitCode -ne 0) { throw 'BLOCKED: Docker local container discovery failed.' }
$candidates = @($list.Stdout -split "`r?`n" | Where-Object { $_ -match '^[0-9a-fA-F]+\|(?:.*/)?supabase/postgres(?::|@)' })
if ($candidates.Count -ne 1) { throw 'BLOCKED: exactly one local PostgreSQL container was not identified.' }
$containerId = ($candidates[0] -split '\|', 2)[0]
$port = Invoke-ProcessCapture $docker "port $containerId 5432/tcp" $null
if ($port.ExitCode -ne 0 -or $port.Stdout -notmatch '(?m)^(127\.0\.0\.1|0\.0\.0\.0|\[::\]):54322\s*$') {
  throw 'BLOCKED: selected PostgreSQL container is not the local 54322 service.'
}

$mainUsers = @($manifest.users.PSObject.Properties | ForEach-Object { [string]$_.Value.id })
$probeUsers = @($probeManifests | ForEach-Object { [string]$_.auth_user_id })
$allUsers = @($mainUsers + $probeUsers | Sort-Object -Unique)
$groups = @($manifest.groups.PSObject.Properties | ForEach-Object { [string]$_.Value.id })
$assignment = @($manifest.assignments) | Select-Object -First 1
if ($null -eq $assignment) { throw 'BLOCKED: the main manifest has no assignment.' }
$reportPaths = @(JsonArray $manifest.report_paths)
$manifestObjects = @($manifest.objects | ForEach-Object {
  $bucket = if ([string]$_.path -like 'admin-documents/*') { 'admin_documents' } else { 'reports' }
  [pscustomobject]@{ Bucket = $bucket; Path = [string]$_.path; State = [string]$_.state }
})
$createdObjects = @($manifestObjects | Where-Object State -eq 'created')
$expectedObjectKeys = @($manifestObjects | ForEach-Object { "$($_.Bucket)|$($_.Path)" })

function New-EmptyExecutionLog {
  return [pscustomobject]@{
    version = 1
    run_id = $runId
    fixture_marker = [string]$manifest.fixture_marker
    deleted_objects = @()
    deleted_reports = @()
    deleted_assignments = @()
    deleted_groups = @()
    deleted_profiles = @()
    deleted_users = @()
  }
}

$executionLog = New-EmptyExecutionLog
if (Test-Path -LiteralPath $executionLogPath -PathType Leaf) {
  $executionLog = Get-Content -LiteralPath $executionLogPath -Raw | ConvertFrom-Json
  if ([int]$executionLog.version -ne 1 -or [string]$executionLog.run_id -ne $runId -or
      [string]$executionLog.fixture_marker -ne [string]$manifest.fixture_marker) {
    throw 'BLOCKED: execution log does not belong to this run.'
  }
}

$loggedObjectKeys = @($executionLog.deleted_objects)
$loggedReportPaths = @($executionLog.deleted_reports)
$loggedAssignmentKeys = @($executionLog.deleted_assignments)
$loggedGroupIds = @($executionLog.deleted_groups)
$loggedProfileIds = @($executionLog.deleted_profiles)
$loggedUserIds = @($executionLog.deleted_users)
$expectedLiveObjectKeys = @($createdObjects | ForEach-Object { "$($_.Bucket)|$($_.Path)" } |
  Where-Object { $loggedObjectKeys -notcontains $_ })
$expectedLiveReportPaths = @($reportPaths | Where-Object { $loggedReportPaths -notcontains $_ })
$expectedLiveAssignmentKeys = @("$($assignment.group_id)|$($assignment.instructor_id)" |
  Where-Object { $loggedAssignmentKeys -notcontains $_ })
$expectedLiveGroupIds = @($groups | Where-Object { $loggedGroupIds -notcontains $_ })
$expectedLiveUserIds = @($allUsers | Where-Object { $loggedUserIds -notcontains $_ })
$expectedLiveProfileIds = @($allUsers | Where-Object { $loggedProfileIds -notcontains $_ })

if ($reportPaths.Count -ne 54 -or $createdObjects.Count -ne 54 -or $allUsers.Count -ne 7 -or
    $groups.Count -ne 2 -or [string]::IsNullOrWhiteSpace([string]$assignment.group_id)) {
  throw 'BLOCKED: manifest counts do not match the required cleanup scope.'
}
$reportObjectCount = @($createdObjects | Where-Object Bucket -eq 'reports').Count
$adminObjectCount = @($createdObjects | Where-Object Bucket -eq 'admin_documents').Count
if ($reportObjectCount -ne 51 -or $adminObjectCount -ne 3) {
  throw 'BLOCKED: manifest live-object split is not 51 reports and 3 admin_documents.'
}

$reportLiterals = @($reportPaths | ForEach-Object { Quote-Sql $_ }) -join ', '
$objectLiterals = @($manifestObjects | ForEach-Object { Quote-Sql $_.Path }) -join ', '
$userLiterals = @($allUsers | ForEach-Object { Quote-Sql $_ }) -join ', '
$groupLiterals = @($groups | ForEach-Object { Quote-Sql $_ }) -join ', '
$assignmentGroup = Quote-Sql ([string]$assignment.group_id)
$assignmentInstructor = Quote-Sql ([string]$assignment.instructor_id)
$adminUserLiteral = Quote-Sql ([string]$manifest.users.admin.id)

$sql = @"
BEGIN TRANSACTION READ ONLY;
SELECT json_build_object(
  'reports', COALESCE((SELECT json_agg(json_build_object('id', id, 'generated_by', generated_by, 'group_id', group_id, 'storage_path', storage_path)) FROM public.reports WHERE generated_by IN ($userLiterals) OR group_id IN ($groupLiterals)), '[]'::json),
  'objects', COALESCE((SELECT json_agg(json_build_object('bucket_id', bucket_id, 'name', name, 'version', version)) FROM storage.objects WHERE (bucket_id = 'reports' AND (name IN ($objectLiterals) OR name LIKE ('monthly/' || $assignmentGroup || '/%') OR name LIKE ('annual/school/%'))) OR (bucket_id = 'admin_documents' AND name LIKE ('admin-documents/' || $adminUserLiteral || '/%'))), '[]'::json),
  'users', COALESCE((SELECT json_agg(json_build_object('id', id)) FROM auth.users WHERE id IN ($userLiterals)), '[]'::json),
  'profiles', COALESCE((SELECT json_agg(json_build_object('id', id)) FROM public.profiles WHERE id IN ($userLiterals)), '[]'::json),
  'groups', COALESCE((SELECT json_agg(json_build_object('id', id)) FROM public.groups WHERE id IN ($groupLiterals)), '[]'::json),
  'assignments', COALESCE((SELECT json_agg(json_build_object('group_id', group_id, 'instructor_id', instructor_id)) FROM public.group_instructors WHERE group_id IN ($groupLiterals) OR instructor_id IN ($userLiterals)), '[]'::json),
  'dependencies', json_build_array(
    json_build_object('name','documents','count',(SELECT count(*) FROM public.documents WHERE storage_path IN ($objectLiterals))),
    json_build_object('name','weekly_schedules','count',(SELECT count(*) FROM public.weekly_schedules WHERE group_id IN ($groupLiterals) OR created_by IN ($userLiterals))),
    json_build_object('name','sessions','count',(SELECT count(*) FROM public.sessions WHERE group_id IN ($groupLiterals) OR created_by IN ($userLiterals))),
    json_build_object('name','students','count',(SELECT count(*) FROM public.students WHERE group_id IN ($groupLiterals))),
    json_build_object('name','student_transfers','count',(SELECT count(*) FROM public.student_transfers WHERE from_group_id IN ($groupLiterals) OR to_group_id IN ($groupLiterals) OR transferred_by IN ($userLiterals))),
    json_build_object('name','attendance','count',(SELECT count(*) FROM public.attendance a JOIN public.sessions s ON s.id = a.session_id WHERE s.group_id IN ($groupLiterals) OR a.recorded_by IN ($userLiterals) OR a.updated_by IN ($userLiterals))),
    json_build_object('name','memorization_records','count',(SELECT count(*) FROM public.memorization_records WHERE recorded_by IN ($userLiterals))),
    json_build_object('name','student_ratings','count',(SELECT count(*) FROM public.student_ratings WHERE rated_by IN ($userLiterals))),
    json_build_object('name','student_notes','count',(SELECT count(*) FROM public.student_notes WHERE author_id IN ($userLiterals))),
    json_build_object('name','reports','count',(SELECT count(*) FROM public.reports WHERE storage_path IN ($reportLiterals))),
    json_build_object('name','other_group_instructors','count',(SELECT count(*) FROM public.group_instructors WHERE (group_id = $assignmentGroup AND instructor_id <> $assignmentInstructor) OR (instructor_id = $assignmentInstructor AND group_id <> $assignmentGroup)))
  ),
  'triggers', COALESCE((SELECT json_agg(json_build_object('schema', n.nspname, 'table', c.relname, 'name', t.tgname)) FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace WHERE NOT t.tgisinternal AND ((n.nspname='auth' AND c.relname='users') OR (n.nspname='public' AND c.relname IN ('profiles','groups','group_instructors','reports')) OR (n.nspname='storage' AND c.relname='objects'))), '[]'::json)
)::text;
ROLLBACK;
"@

if ($sql -notmatch '(?is)^\s*BEGIN TRANSACTION READ ONLY;.*ROLLBACK;\s*$') { throw 'BLOCKED: SQL read-only guard failed.' }
$query = Invoke-ProcessCapture $docker "exec -i $containerId psql -X -q -v ON_ERROR_STOP=1 -U postgres -d postgres -At" $sql
if ($query.ExitCode -ne 0) { throw 'BLOCKED: local read-only preflight query failed.' }
$actual = $query.Stdout.Trim() | ConvertFrom-Json

function Get-Keys($Items, [string]$Format) { @($Items | ForEach-Object { $Format -f $_ }) }
function Compare-Set([string]$Name, [string[]]$Expected, [string[]]$Actual) {
  $e = @{}; $a = @{}
  foreach ($v in $Expected) { $e[$v] = $true }
  foreach ($v in $Actual) { $a[$v] = $true }
  $missing = @($Expected | Where-Object { -not $a.ContainsKey($_) })
  $extra = @($Actual | Where-Object { -not $e.ContainsKey($_) })
  Write-Host "${Name}: missing=$($missing.Count), extra=$($extra.Count), matching=$($Expected.Count - $missing.Count)"
  if ($missing.Count -gt 0) { Write-Host "  MISSING: $($missing -join ', ')" -ForegroundColor Yellow }
  if ($extra.Count -gt 0) { Write-Host "  EXTRA: $($extra -join ', ')" -ForegroundColor Red }
  return [pscustomobject]@{ Missing = $missing; Extra = $extra }
}

$reportRows = @($actual.reports)
$objectRows = @($actual.objects)
$userRows = @($actual.users)
$profileRows = @($actual.profiles)
$groupRows = @($actual.groups)
$assignmentRows = @($actual.assignments)
$reportCompare = Compare-Set 'public.reports.storage_path' $expectedLiveReportPaths @($reportRows | ForEach-Object { [string]$_.storage_path })
$objectCompare = Compare-Set 'storage.objects.bucket/path' $expectedLiveObjectKeys @($objectRows | ForEach-Object { "$($_.bucket_id)|$($_.name)" })
$userCompare = Compare-Set 'auth.users.id' $expectedLiveUserIds @($userRows | ForEach-Object { [string]$_.id })
$profileCompare = Compare-Set 'profiles.id' $expectedLiveProfileIds @($profileRows | ForEach-Object { [string]$_.id })
$groupCompare = Compare-Set 'groups.id' $expectedLiveGroupIds @($groupRows | ForEach-Object { [string]$_.id })
$assignmentCompare = Compare-Set 'group_instructors' $expectedLiveAssignmentKeys @($assignmentRows | ForEach-Object { "$($_.group_id)|$($_.instructor_id)" })

$dependencyBlockers = @($actual.dependencies | Where-Object { [int]$_.count -gt 0 -and $_.name -ne 'reports' })
if ($dependencyBlockers.Count -gt 0) {
  Write-Host 'BLOCKED: protected or unrelated dependent rows exist.' -ForegroundColor Red
  $dependencyBlockers | ForEach-Object { Write-Host "  $($_.name): $($_.count)" -ForegroundColor Red }
}
if (@($actual.triggers).Count -gt 0) {
  Write-Host 'Non-internal triggers on target tables:'
  $actual.triggers | ForEach-Object { Write-Host "  $($_.schema).$($_.table): $($_.name)" }
}

$preflightFailed = ($reportCompare.Missing.Count -gt 0 -or $reportCompare.Extra.Count -gt 0 -or
  $objectCompare.Missing.Count -gt 0 -or $objectCompare.Extra.Count -gt 0 -or
  $userCompare.Missing.Count -gt 0 -or $userCompare.Extra.Count -gt 0 -or
  $profileCompare.Missing.Count -gt 0 -or $profileCompare.Extra.Count -gt 0 -or
  $groupCompare.Missing.Count -gt 0 -or $groupCompare.Extra.Count -gt 0 -or
  $assignmentCompare.Missing.Count -gt 0 -or $assignmentCompare.Extra.Count -gt 0 -or
  $dependencyBlockers.Count -gt 0)

if ($preflightFailed) { throw 'BLOCKED: preflight comparison failed; no deletion was attempted.' }

if (-not $Execute) {
  Write-Host 'DRY RUN: preflight passed; no deletion was performed.' -ForegroundColor Cyan
  exit 0
}

function Save-ExecutionLog {
  $temporaryLog = "$executionLogPath.$([Guid]::NewGuid().ToString('N')).tmp"
  $executionLog | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $temporaryLog -Encoding UTF8
  Move-Item -LiteralPath $temporaryLog -Destination $executionLogPath -Force
}

function Add-ExecutionRecord([string]$Collection, [string]$Value) {
  $property = $executionLog.PSObject.Properties[$Collection]
  if ($null -eq $property) { throw "BLOCKED: unknown execution-log collection '$Collection'." }
  $values = @($property.Value)
  if ($values -notcontains $Value) { $property.Value = @($values + $Value); Save-ExecutionLog }
}

Save-ExecutionLog

$headers = @{ apikey = $secretKey; Authorization = "Bearer $secretKey" }
$serviceHeaders = $headers
$needsAdmin = @($createdObjects | Where-Object {
    $_.Bucket -eq 'reports' -and $loggedObjectKeys -notcontains "$($_.Bucket)|$($_.Path)"
  }).Count -gt 0
$adminId = $null
$adminHeaders = $serviceHeaders
if ($needsAdmin) {
  foreach ($probe in $probeManifests) {
    $id = [string]$probe.auth_user_id
    $profileRows = @(Invoke-RestMethod -Method Get -Headers $serviceHeaders -Uri "$baseUrl/rest/v1/profiles?id=eq.$id&role=eq.admin&is_active=eq.true&select=id" -UseBasicParsing)
    if ($profileRows.Count -eq 1 -and [string]$profileRows[0].id -eq $id) { $adminId = $id; break }
  }
  if ([string]::IsNullOrWhiteSpace($adminId)) { throw 'BLOCKED: no active probe Admin found.' }

  $temporaryPassword = ([Guid]::NewGuid().ToString('N') + 'Aa1!')
  [void](Invoke-RestMethod -Method Put -Headers $serviceHeaders -ContentType 'application/json' -UseBasicParsing `
    -Uri "$baseUrl/auth/v1/admin/users/$adminId" -Body (@{ password = $temporaryPassword } | ConvertTo-Json -Compress))
  $adminUser = Invoke-RestMethod -Method Get -Headers $serviceHeaders -UseBasicParsing `
    -Uri "$baseUrl/auth/v1/admin/users/$adminId"
  if ([string]::IsNullOrWhiteSpace([string]$adminUser.email)) { throw 'BLOCKED: probe Admin email was not returned after password rotation.' }
  $session = Invoke-RestMethod -Method Post -Headers @{ apikey = $secretKey } -ContentType 'application/json' -UseBasicParsing `
    -Uri "$baseUrl/auth/v1/token?grant_type=password" -Body (@{ email = $adminUser.email; password = $temporaryPassword } | ConvertTo-Json -Compress)
  if ([string]::IsNullOrWhiteSpace([string]$session.access_token)) { throw 'BLOCKED: probe Admin sign-in returned no access token.' }
  $adminHeaders = @{ apikey = $secretKey; Authorization = "Bearer $($session.access_token)" }
}
function Invoke-LocalApi([string]$Method, [string]$Url) {
  try {
    $r = Invoke-WebRequest -Method $Method -Uri $Url -Headers $headers -UseBasicParsing -MaximumRedirection 0 -ErrorAction Stop
    return [pscustomobject]@{ Status = [int]$r.StatusCode; Body = [string]$r.Content }
  } catch {
    $wr = $_.Exception.Response
    if ($null -eq $wr) { throw }
    return [pscustomobject]@{ Status = [int]$wr.StatusCode; Body = [string]$_.ErrorDetails.Message }
  }
}
function EncPath([string]$Path) { (($Path -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/' }
function Assert-ReadAbsent([string]$Url, [string]$Description) {
  $r = Invoke-LocalApi 'GET' $Url
  if ($r.Status -eq 404) { return }
  if ($r.Status -eq 400) {
    try {
      $body = $r.Body | ConvertFrom-Json
      if ($null -ne $body -and [int]$body.statusCode -eq 404) { return }
    } catch { }
  }
  throw "FAIL: $Description remains present or absence was not proven (HTTP $($r.Status)). Body: $($r.Body)"
}
function Get-JsonArrayCount([string]$Body, [string]$Description) {
  if ([string]::IsNullOrWhiteSpace($Body)) { throw "FAIL: empty response while checking $Description." }
  $trimmed = $Body.Trim()
  if (-not $trimmed.StartsWith('[')) { throw "FAIL: expected JSON array while checking $Description." }
  if ($trimmed -eq '[]') { return 0 }
  try { $parsed = $trimmed | ConvertFrom-Json } catch { throw "FAIL: invalid JSON while checking $Description." }
  return @($parsed).Count
}
function Assert-RestAbsent([string]$Url, [string]$Description) {
  $r = Invoke-LocalApi 'GET' $Url
  if ($r.Status -ne 200) { throw "FAIL: could not verify absence of $Description (HTTP $($r.Status)). Body: $($r.Body)" }
  if ((Get-JsonArrayCount $r.Body $Description) -ne 0) {
    throw "FAIL: $Description remains present."
  }
}

foreach ($object in $createdObjects) {
  $objectKey = "$($object.Bucket)|$($object.Path)"
  if ($loggedObjectKeys -contains $objectKey) { continue }
  $url = "$baseUrl/storage/v1/object/$($object.Bucket)/$(EncPath $object.Path)"
  if ($object.Bucket -eq 'reports') { $headers = $adminHeaders }
  $r = Invoke-LocalApi 'DELETE' $url
  $headers = $serviceHeaders
  if ($r.Status -notin @(200, 204)) { throw "FAIL: Storage deletion failed for '$($object.Path)' (HTTP $($r.Status)). Body: $($r.Body)" }
  Assert-ReadAbsent $url "Storage object '$($object.Path)'"
  Add-ExecutionRecord 'deleted_objects' $objectKey
}

foreach ($reportPath in $reportPaths) {
  if ($loggedReportPaths -contains $reportPath) { continue }
  $filter = [Uri]::EscapeDataString($reportPath)
  $url = "$baseUrl/rest/v1/reports?storage_path=eq.$filter"
  $r = Invoke-LocalApi 'DELETE' $url
  if ($r.Status -notin @(200, 204)) { throw "FAIL: report deletion failed for '$reportPath' (HTTP $($r.Status)). Body: $($r.Body)" }
  $remaining = Invoke-LocalApi 'GET' "$url&select=id"
  if ($remaining.Status -ne 200 -or (Get-JsonArrayCount $remaining.Body "report '$reportPath'") -ne 0) { throw "FAIL: report remains for '$reportPath'." }
  Add-ExecutionRecord 'deleted_reports' $reportPath
}

$assignmentUrl = "$baseUrl/rest/v1/group_instructors?group_id=eq.$($assignment.group_id)&instructor_id=eq.$($assignment.instructor_id)"
$assignmentKey = "$($assignment.group_id)|$($assignment.instructor_id)"
if ($loggedAssignmentKeys -notcontains $assignmentKey) {
  $assignmentDelete = Invoke-LocalApi 'DELETE' $assignmentUrl
  if ($assignmentDelete.Status -notin @(200, 204)) { throw 'FAIL: instructor assignment deletion failed.' }
  Assert-RestAbsent "$assignmentUrl&select=group_id" 'instructor assignment'
  Add-ExecutionRecord 'deleted_assignments' $assignmentKey
}

foreach ($groupId in $groups) {
  if ($loggedGroupIds -contains $groupId) { continue }
  $url = "$baseUrl/rest/v1/groups?id=eq.$groupId"
  $r = Invoke-LocalApi 'DELETE' $url
  if ($r.Status -notin @(200, 204)) { throw "FAIL: group deletion failed for '$groupId'." }
  Assert-RestAbsent "$url&select=id" "group '$groupId'"
  Add-ExecutionRecord 'deleted_groups' $groupId
}

foreach ($profileId in $allUsers) {
  if ($loggedProfileIds -contains $profileId) { continue }
  $url = "$baseUrl/rest/v1/profiles?id=eq.$profileId"
  $r = Invoke-LocalApi 'DELETE' $url
  if ($r.Status -notin @(200, 204)) { throw "FAIL: profile deletion failed for '$profileId'." }
  Assert-RestAbsent "$url&select=id" "profile '$profileId'"
  Add-ExecutionRecord 'deleted_profiles' $profileId
}

foreach ($userId in $allUsers) {
  if ($loggedUserIds -contains $userId) { continue }
  $url = "$baseUrl/auth/v1/admin/users/$userId"
  $r = Invoke-LocalApi 'DELETE' $url
  if ($r.Status -notin @(200, 204)) { throw "FAIL: Auth user deletion failed for '$userId'." }
  $remaining = Invoke-LocalApi 'GET' $url
  if ($remaining.Status -ne 404) { throw "FAIL: Auth user '$userId' remains." }
  Add-ExecutionRecord 'deleted_users' $userId
}

Write-Host 'Cleanup completed and every deletion was verified.' -ForegroundColor Green
