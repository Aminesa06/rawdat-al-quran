[CmdletBinding()]
param(
  [switch]$ConfirmLocalCleanup
)

$ErrorActionPreference = 'Stop'

if (-not $ConfirmLocalCleanup) {
  throw 'Cleanup is manual only. Re-run with -ConfirmLocalCleanup after reviewing the manifest.'
}

$baseUrl = if ($env:SUPABASE_LOCAL_URL) { $env:SUPABASE_LOCAL_URL.TrimEnd('/') } else { 'http://127.0.0.1:54321' }
if ($baseUrl -notin @('http://127.0.0.1:54321', 'http://localhost:54321')) {
  throw 'Refusing cleanup: SUPABASE_LOCAL_URL must be the local Supabase API endpoint.'
}

$secretKey = $env:SUPABASE_LOCAL_SECRET_KEY
if ([string]::IsNullOrWhiteSpace($secretKey)) {
  throw 'Refusing cleanup: SUPABASE_LOCAL_SECRET_KEY is missing.'
}

$statePath = Join-Path $PSScriptRoot 'storage_test_fixture_state_v2.json'
$manifestPath = Join-Path $PSScriptRoot 'storage_security_run_manifest.json'
if (-not (Test-Path -LiteralPath $statePath -PathType Leaf) -or
    -not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
  throw 'Refusing cleanup: fixture state or run manifest is missing.'
}

$state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
if ($state.marker -ne 'rawdat-storage-security-fixture-v2' -or
    $manifest.fixture_marker -ne $state.marker -or
    [string]::IsNullOrWhiteSpace($state.run_id) -or
    $manifest.run_id -ne $state.run_id) {
  throw 'Refusing cleanup: fixture marker or run_id does not match.'
}

if ($null -eq $manifest.report_probe -or
    [string]::IsNullOrWhiteSpace($manifest.report_probe.orphan_path) -or
    [string]::IsNullOrWhiteSpace($manifest.report_probe.registered_report_path)) {
  throw 'Refusing cleanup: the report-delete probe manifest section is missing.'
}
if (@($manifest.objects | Where-Object { $_.path -eq $manifest.report_probe.orphan_path }).Count -ne 1) {
  throw 'Refusing cleanup: the report-delete probe orphan is not uniquely owned by this run.'
}
if (@($manifest.report_paths | Where-Object { $_ -eq $manifest.report_probe.registered_report_path }).Count -ne 1) {
  throw 'Refusing cleanup: the registered report probe path is not uniquely owned by this run.'
}

$headers = @{ apikey = $secretKey }

function Invoke-LocalRequest {
  param(
    [Parameter(Mandatory = $true)][ValidateSet('GET', 'DELETE')][string]$Method,
    [Parameter(Mandatory = $true)][string]$Url
  )
  try {
    $response = Invoke-WebRequest -Method $Method -Uri $Url -Headers $headers -UseBasicParsing -ErrorAction Stop
    return [pscustomobject]@{ Status = [int]$response.StatusCode; Body = [string]$response.Content }
  } catch {
    $webResponse = $_.Exception.Response
    if ($null -eq $webResponse) { throw }
    return [pscustomobject]@{ Status = [int]$webResponse.StatusCode; Body = '' }
  }
}

function Assert-Deleted([string]$Description, [string]$Url, [int[]]$Expected = @(200, 204)) {
  $response = Invoke-LocalRequest -Method DELETE -Url $Url
  if ($Expected -notcontains $response.Status) {
    throw "$Description failed with HTTP $($response.Status)."
  }
}

function Assert-Absent([string]$Description, [string]$Url) {
  $response = Invoke-LocalRequest -Method GET -Url $Url
  if ($response.Status -notin @(400, 404)) {
    throw "$Description remains accessible with HTTP $($response.Status)."
  }
}

function Encode-Filter([string]$Value) {
  return [Uri]::EscapeDataString($Value)
}

foreach ($reportPath in @($manifest.report_paths)) {
  $encoded = Encode-Filter $reportPath
  Assert-Deleted "Delete owned report metadata '$reportPath'" "$baseUrl/rest/v1/reports?storage_path=eq.$encoded"
  $remaining = Invoke-LocalRequest -Method GET -Url "$baseUrl/rest/v1/reports?storage_path=eq.$encoded&select=storage_path"
  if ($remaining.Status -ne 200 -or (@($remaining.Body | ConvertFrom-Json)).Count -ne 0) {
    throw "Report metadata remains for owned path '$reportPath'."
  }
}

foreach ($object in @($manifest.objects)) {
  if ($object.state -ne 'created') { continue }
  $segments = ($object.path -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }
  $path = $segments -join '/'
  Assert-Deleted "Delete owned Storage object '$($object.path)'" "$baseUrl/storage/v1/object/reports/$path"
  Assert-Absent "Verify owned Storage object '$($object.path)'" "$baseUrl/storage/v1/object/reports/$path"
}

foreach ($assignment in @($manifest.assignments)) {
  if (-not [bool]$assignment.created) { continue }
  Assert-Deleted 'Delete owned instructor assignment' "$baseUrl/rest/v1/group_instructors?group_id=eq.$($assignment.group_id)&instructor_id=eq.$($assignment.instructor_id)"
  $remaining = Invoke-LocalRequest -Method GET -Url "$baseUrl/rest/v1/group_instructors?group_id=eq.$($assignment.group_id)&instructor_id=eq.$($assignment.instructor_id)&select=group_id"
  if ($remaining.Status -ne 200 -or (@($remaining.Body | ConvertFrom-Json)).Count -ne 0) {
    throw 'Owned instructor assignment remains after cleanup.'
  }
}

foreach ($group in @($manifest.groups.PSObject.Properties)) {
  Assert-Deleted "Delete owned group '$($group.Value.id)'" "$baseUrl/rest/v1/groups?id=eq.$($group.Value.id)"
  $remaining = Invoke-LocalRequest -Method GET -Url "$baseUrl/rest/v1/groups?id=eq.$($group.Value.id)&select=id"
  if ($remaining.Status -ne 200 -or (@($remaining.Body | ConvertFrom-Json)).Count -ne 0) {
    throw "Owned group '$($group.Value.id)' remains after cleanup."
  }
}

foreach ($user in @($manifest.users.PSObject.Properties)) {
  $userId = $user.Value.id
  Assert-Deleted "Delete owned profile '$userId'" "$baseUrl/rest/v1/profiles?id=eq.$userId"
  $profileRemaining = Invoke-LocalRequest -Method GET -Url "$baseUrl/rest/v1/profiles?id=eq.$userId&select=id"
  if ($profileRemaining.Status -ne 200 -or (@($profileRemaining.Body | ConvertFrom-Json)).Count -ne 0) {
    throw "Owned profile '$userId' remains after cleanup."
  }
  Assert-Deleted "Delete owned Auth user '$userId'" "$baseUrl/auth/v1/admin/users/$userId"
  $remaining = Invoke-LocalRequest -Method GET -Url "$baseUrl/auth/v1/admin/users/$userId"
  if ($remaining.Status -ne 404) {
    throw "Owned Auth user '$userId' remains after cleanup."
  }
}

Write-Host 'Local Storage fixture cleanup completed and ownership checks passed.' -ForegroundColor Green
