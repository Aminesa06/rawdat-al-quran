[CmdletBinding()]
param(
  [switch]$ReadOnlyPreflight,
  [switch]$JsonParserTest
)

$ErrorActionPreference = 'Stop'

function Read-ReportStoragePathsJson {
  param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Json)

  $trimmed = $Json.Trim()
  if ([string]::IsNullOrWhiteSpace($trimmed) -or $trimmed[0] -ne '[') {
    throw 'Unexpected reports response JSON root: expected Array.'
  }

  try {
    # Direct assignment is intentional: do not pipe ConvertFrom-Json into @(),
    # which can enumerate a one-element result differently across PowerShell
    # versions. The raw first character remains the authoritative root check.
    $parsed = ConvertFrom-Json -InputObject $Json -ErrorAction Stop
  } catch {
    throw "Invalid reports response JSON: $($_.Exception.Message)"
  }

  if ($null -eq $parsed) {
    # ConvertFrom-Json represents [] as $null in Windows PowerShell 5.1.
    if ($trimmed -ne '[]') {
      throw 'Unexpected reports response JSON: the array could not be represented safely.'
    }
    return @()
  }

  $rows = @($parsed)
  $paths = New-Object System.Collections.Generic.List[string]
  for ($index = 0; $index -lt $rows.Count; $index++) {
    $row = $rows[$index]
    if ($null -eq $row -or $row -is [string] -or
        $null -eq $row.PSObject.Properties['storage_path']) {
      throw "Unexpected reports response element at index ${index}: expected Object with storage_path."
    }
    $value = $row.PSObject.Properties['storage_path'].Value
    if ($null -eq $value -or $value -isnot [string]) {
      throw "Unexpected reports response element at index ${index}: storage_path is not a string."
    }
    [void]$paths.Add([string]$value)
  }
  return $paths.ToArray()
}

if ($JsonParserTest) {
  $cases = @(
    @{ Name = 'empty array'; Json = '[]'; Expected = 0; ShouldPass = $true },
    @{ Name = 'one row'; Json = '[{"storage_path":"custom/test/one.pdf"}]'; Expected = 1; ShouldPass = $true },
    @{ Name = 'multiple rows'; Json = '[{"storage_path":"custom/test/one.pdf"},{"storage_path":"custom/test/two.pdf"}]'; Expected = 2; ShouldPass = $true },
    @{ Name = 'object root'; Json = '{"storage_path":"custom/test/one.pdf"}'; Expected = $null; ShouldPass = $false },
    @{ Name = 'invalid JSON'; Json = '{'; Expected = $null; ShouldPass = $false },
    @{ Name = 'missing storage_path'; Json = '[{"other":"custom/test/one.pdf"}]'; Expected = $null; ShouldPass = $false },
    @{ Name = 'non-string storage_path'; Json = '[{"storage_path":123}]'; Expected = $null; ShouldPass = $false },
    @{ Name = 'null storage_path'; Json = '[{"storage_path":null}]'; Expected = $null; ShouldPass = $false },
    @{ Name = 'non-object element'; Json = '["custom/test/one.pdf"]'; Expected = $null; ShouldPass = $false }
  )
  foreach ($case in $cases) {
    try {
      $parsed = @(Read-ReportStoragePathsJson -Json $case.Json)
      if (-not $case.ShouldPass -or $parsed.Count -ne $case.Expected) {
        throw "case '$($case.Name)' produced an unexpected result."
      }
      Write-Output "PASS: $($case.Name) -> $($parsed.Count) row(s)."
    } catch {
      if ($case.ShouldPass) { throw }
      Write-Output "PASS: $($case.Name) rejected clearly."
    }
  }
  exit 0
}

# Explicit Local-only provisioning of one orphan reports object for the
# read-only authorization probe. This script does not create users, profiles,
# groups, reports, or database rows. It never overwrites an existing object.

$baseUrl = if ($env:SUPABASE_LOCAL_URL) { $env:SUPABASE_LOCAL_URL.TrimEnd('/') } else { 'http://127.0.0.1:54321' }
if ($baseUrl -notin @('http://127.0.0.1:54321', 'http://localhost:54321')) {
  throw 'Refusing probe fixture: SUPABASE_LOCAL_URL must be the local Supabase API endpoint.'
}

function Read-LocalEnvValue([string]$Name) {
  $envPath = Join-Path $PSScriptRoot '..\.env.local'
  if (-not (Test-Path -LiteralPath $envPath)) { return $null }
  foreach ($line in Get-Content -LiteralPath $envPath) {
    if ($line -match "^\s*$([regex]::Escape($Name))\s*=\s*(.*?)\s*$") {
      $value = $Matches[1].Trim()
      if (($value.StartsWith('"') -and $value.EndsWith('"')) -or
          ($value.StartsWith("'") -and $value.EndsWith("'"))) {
        $value = $value.Substring(1, $value.Length - 2)
      }
      return $value
    }
  }
  return $null
}

$publishableKey = if ($env:SUPABASE_LOCAL_PUBLISHABLE_KEY) {
  $env:SUPABASE_LOCAL_PUBLISHABLE_KEY
} else {
  Read-LocalEnvValue 'SUPABASE_ANON_KEY'
}
$adminToken = $env:SUPABASE_STORAGE_ADMIN_TOKEN
if ([string]::IsNullOrWhiteSpace($publishableKey) -or [string]::IsNullOrWhiteSpace($adminToken)) {
  throw 'Refusing probe fixture: local publishable key and local Storage Admin JWT are required in the current process.'
}

$statePath = Join-Path $PSScriptRoot 'storage_test_fixture_state_v2.json'
$manifestPath = Join-Path $PSScriptRoot 'storage_security_run_manifest.json'
if (-not (Test-Path -LiteralPath $statePath -PathType Leaf) -or
    -not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
  throw 'Refusing probe fixture: current fixture state or run manifest is missing.'
}

$state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
$marker = 'rawdat-storage-security-fixture-v2'
if ($state.marker -ne $marker -or [string]::IsNullOrWhiteSpace($state.run_id) -or
    $manifest.fixture_marker -ne $marker -or $manifest.run_id -ne $state.run_id) {
  throw 'Refusing probe fixture: fixture marker or run_id does not match the current run.'
}

$groupId = [string]$manifest.groups.own.id
if ($groupId -notmatch '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$') {
  throw 'Refusing probe fixture: owned group id is missing or invalid.'
}

$suffix = [Guid]::NewGuid().ToString('N')
$path = "custom/$groupId/report-delete-probe-orphan-$($state.run_id)-$suffix.pdf"
if ($path -notmatch "^custom/$([regex]::Escape($groupId))/report-delete-probe-orphan-$([regex]::Escape($state.run_id))-[0-9a-f]{32}\.pdf$") {
  throw 'Refusing probe fixture: generated path failed the ownership pattern.'
}
if (@($manifest.objects | Where-Object { $_.path -eq $path }).Count -ne 0 -or
    @($manifest.report_paths | Where-Object { $_ -eq $path }).Count -ne 0) {
  throw 'Refusing probe fixture: generated path already exists in the current manifest.'
}

function New-Headers {
  return @{
    apikey = $publishableKey
    Authorization = "Bearer $adminToken"
  }
}

function Invoke-LocalRequest {
  param(
    [Parameter(Mandatory = $true)][ValidateSet('GET', 'POST')][string]$Method,
    [Parameter(Mandatory = $true)][string]$Url,
    [byte[]]$Body,
    [string]$ContentType = 'application/pdf',
    [switch]$NoOverwrite
  )
  try {
    $params = @{
      Method = $Method
      Uri = $Url
      Headers = (New-Headers)
      ErrorAction = 'Stop'
      UseBasicParsing = $true
    }
    if ($NoOverwrite) { $params.Headers['x-upsert'] = 'false' }
    if ($null -ne $Body) {
      $params.Body = $Body
      $params.ContentType = $ContentType
    }
    $response = Invoke-WebRequest @params
    return [pscustomobject]@{ Status = [int]$response.StatusCode; Body = [string]$response.Content }
  } catch {
    $webResponse = $_.Exception.Response
    if ($null -eq $webResponse) { throw }
    return [pscustomobject]@{ Status = [int]$webResponse.StatusCode; Body = '' }
  }
}

function Assert-StorageAdminUserToken {
  $identityResponse = Invoke-LocalRequest -Method GET -Url "$baseUrl/auth/v1/user" -ContentType 'application/json'
  if ($identityResponse.Status -ne 200) {
    throw "ReadOnlyPreflight authentication failed: /auth/v1/user returned HTTP $($identityResponse.Status). The Storage Admin token is invalid, expired, or not a user JWT."
  }
  try {
    $identity = $identityResponse.Body | ConvertFrom-Json
  } catch {
    throw 'ReadOnlyPreflight authentication failed: /auth/v1/user returned invalid JSON.'
  }
  if ([string]::IsNullOrWhiteSpace([string]$identity.id)) {
    throw 'ReadOnlyPreflight authentication failed: /auth/v1/user did not return a user id.'
  }

  $encodedUserId = [Uri]::EscapeDataString([string]$identity.id)
  $profileResponse = Invoke-LocalRequest -Method GET -Url "$baseUrl/rest/v1/profiles?id=eq.$encodedUserId&select=id,role,is_active" -ContentType 'application/json'
  if ($profileResponse.Status -ne 200) {
    throw "ReadOnlyPreflight authentication failed: profile lookup returned HTTP $($profileResponse.Status)."
  }
  try {
    $profiles = @($profileResponse.Body | ConvertFrom-Json)
  } catch {
    throw 'ReadOnlyPreflight authentication failed: profile lookup returned invalid JSON.'
  }
  if ($profiles.Count -ne 1 -or
      [string]$profiles[0].id -ne [string]$identity.id -or
      [string]$profiles[0].role -ne 'admin' -or
      $profiles[0].is_active -ne $true) {
    throw 'ReadOnlyPreflight authentication failed: token identity is not an active local admin fixture.'
  }
  return $identity
}

$encodedPath = (($path -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
$objectUrl = "$baseUrl/storage/v1/object/reports/$encodedPath"
$encodedFilter = [Uri]::EscapeDataString($path)
$reportUrl = "$baseUrl/rest/v1/reports?storage_path=eq.$encodedFilter&select=storage_path"

if ($ReadOnlyPreflight) {
  [void](Assert-StorageAdminUserToken)
  $preflight = Invoke-LocalRequest -Method GET -Url $reportUrl -ContentType 'application/json'
  if ($preflight.Status -ne 200) {
    throw "ReadOnlyPreflight failed: reports GET returned HTTP $($preflight.Status)."
  }
  $preflightPaths = @(Read-ReportStoragePathsJson -Json $preflight.Body)
  Write-Output "READ_ONLY_PREFLIGHT_PATH=$path"
  Write-Output "READ_ONLY_PREFLIGHT_HTTP_STATUS=$($preflight.Status)"
  Write-Output "READ_ONLY_PREFLIGHT_MATCHING_ROWS=$($preflightPaths.Count)"
  foreach ($matchingPath in $preflightPaths) {
    Write-Output "READ_ONLY_PREFLIGHT_MATCHING_PATH=$matchingPath"
  }
  exit 0
}

# Existence is checked before upload. Any response other than a clear missing
# object is treated as a collision or an unavailable service and aborts.
$existing = Invoke-LocalRequest -Method GET -Url $objectUrl
if ($existing.Status -notin @(400, 404)) {
  throw "Refusing probe fixture: generated object path is not proven unused (HTTP $($existing.Status))."
}

$existingReport = Invoke-LocalRequest -Method GET -Url $reportUrl -ContentType 'application/json'
if ($existingReport.Status -ne 200) {
  throw "Refusing probe fixture: could not verify absence of a matching report row (HTTP $($existingReport.Status))."
}
$reportRows = @(Read-ReportStoragePathsJson -Json $existingReport.Body)
if ($reportRows.Count -gt 0) {
  Write-Error "Refusing probe fixture: $($reportRows.Count) report row(s) already exist for the generated path."
  foreach ($matchingPath in $reportRows) {
    Write-Error "Matching storage_path: $matchingPath"
  }
  throw 'No Storage upload was attempted.'
}

$pdf = [System.Text.Encoding]::ASCII.GetBytes('%PDF-1.4`n% local orphan authorization probe`n')
$upload = Invoke-LocalRequest -Method POST -Url $objectUrl -Body $pdf -NoOverwrite
if ($upload.Status -notin @(200, 201)) {
  throw "Probe fixture upload failed with HTTP $($upload.Status); no manifest entry was written."
}

$verified = Invoke-LocalRequest -Method GET -Url $objectUrl
if ($verified.Status -ne 200) {
  throw "Probe fixture upload was not verified at the generated path (HTTP $($verified.Status)); no manifest entry was written."
}
$afterReport = Invoke-LocalRequest -Method GET -Url $reportUrl -ContentType 'application/json'
if ($afterReport.Status -ne 200) {
  throw "Probe fixture report-row verification failed after upload (HTTP $($afterReport.Status)); no manifest entry was written."
}
if ((@(Read-ReportStoragePathsJson -Json $afterReport.Body)).Count -ne 0) {
  throw 'Probe fixture unexpectedly has a matching report row; no manifest entry was written.'
}

$entry = [ordered]@{
  path = $path
  state = 'created'
  bucket_id = 'reports'
  run_id = [string]$manifest.run_id
  fixture_marker = [string]$manifest.fixture_marker
  owner_group_id = $groupId
  purpose = 'report_delete_authorization_probe_orphan'
}
$newManifest = [ordered]@{}
foreach ($property in $manifest.PSObject.Properties) {
  $newManifest[$property.Name] = $property.Value
}
$newManifest.objects = @($manifest.objects) + $entry
$newManifest.report_probe.orphan_path = $path
$newManifest.report_probe.orphan_version = $null
$newManifest | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $manifestPath -Encoding UTF8

Write-Host 'PASS: one owned local orphan probe object was uploaded and registered.' -ForegroundColor Green
Write-Host "Manifest updated for run $($manifest.run_id)." -ForegroundColor Cyan
