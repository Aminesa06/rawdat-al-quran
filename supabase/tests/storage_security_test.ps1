[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

# Local-only behavioral test for the reports Storage bucket.
# Required environment variables:
#   SUPABASE_LOCAL_PUBLISHABLE_KEY
#   SUPABASE_LOCAL_SECRET_KEY (local-only cleanup of report fixtures)
#   SUPABASE_STORAGE_ADMIN_TOKEN
#   SUPABASE_STORAGE_MAIN_TOKEN
#   SUPABASE_STORAGE_SECONDARY_TOKEN
#   SUPABASE_STORAGE_INSTRUCTOR_TOKEN
#   SUPABASE_STORAGE_INACTIVE_TOKEN
#   SUPABASE_STORAGE_OWN_GROUP_ID
#   SUPABASE_STORAGE_OTHER_GROUP_ID
#
# Tokens must belong to local Supabase users whose profiles/groups already exist.
# This file never creates users, changes policies, or contacts a remote project.

$baseUrl = if ($env:SUPABASE_LOCAL_URL) {
  $env:SUPABASE_LOCAL_URL.TrimEnd('/')
} else {
  'http://127.0.0.1:54321'
}

if ($baseUrl -cne 'http://127.0.0.1:54321') {
  throw 'NOT LOCAL: refusing to run'
}

$publishableKey = $env:SUPABASE_LOCAL_PUBLISHABLE_KEY
$secretKey = $env:SUPABASE_LOCAL_SECRET_KEY
$adminToken = $env:SUPABASE_STORAGE_ADMIN_TOKEN
$mainToken = $env:SUPABASE_STORAGE_MAIN_TOKEN
$secondaryToken = $env:SUPABASE_STORAGE_SECONDARY_TOKEN
$instructorToken = $env:SUPABASE_STORAGE_INSTRUCTOR_TOKEN
$inactiveToken = $env:SUPABASE_STORAGE_INACTIVE_TOKEN
$ownGroupId = $env:SUPABASE_STORAGE_OWN_GROUP_ID
$otherGroupId = $env:SUPABASE_STORAGE_OTHER_GROUP_ID
$fixtureStatePath = Join-Path $PSScriptRoot 'storage_test_fixture_state_v2.json'
$runManifestPath = Join-Path $PSScriptRoot 'storage_security_run_manifest.json'

function Get-RpcJsonArrayElementCount {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory = $true)]
    [AllowEmptyString()]
    [string]$Json
  )

  if ([string]::IsNullOrWhiteSpace($Json)) {
    throw 'RPC response body is empty; expected a JSON array.'
  }

  $trimmed = $Json.Trim()
  if ($trimmed.Length -lt 2 -or
      $trimmed[0] -ne '[' -or
      $trimmed[$trimmed.Length - 1] -ne ']') {
    throw 'RPC response JSON root must be an array.'
  }

  try {
    $parsed = ConvertFrom-Json -InputObject $trimmed -ErrorAction Stop
  } catch {
    throw "RPC response is not valid JSON: $($_.Exception.Message)"
  }

  # Windows PowerShell 5.1 converts [] to $null. The lexical root check above
  # distinguishes that valid empty array from an empty/invalid response.
  if ($trimmed -eq '[]') {
    return 0
  }

  if ($null -eq $parsed) {
    throw 'RPC response array contains an unexpected null value.'
  }

  return @($parsed).Count
}

$required = @{
  SUPABASE_LOCAL_PUBLISHABLE_KEY = $publishableKey
  SUPABASE_LOCAL_SECRET_KEY = $secretKey
  SUPABASE_STORAGE_ADMIN_TOKEN = $adminToken
  SUPABASE_STORAGE_MAIN_TOKEN = $mainToken
  SUPABASE_STORAGE_SECONDARY_TOKEN = $secondaryToken
  SUPABASE_STORAGE_INSTRUCTOR_TOKEN = $instructorToken
  SUPABASE_STORAGE_INACTIVE_TOKEN = $inactiveToken
  SUPABASE_STORAGE_OWN_GROUP_ID = $ownGroupId
  SUPABASE_STORAGE_OTHER_GROUP_ID = $otherGroupId
}

foreach ($entry in $required.GetEnumerator()) {
  if ([string]::IsNullOrWhiteSpace($entry.Value)) {
    throw "Missing required environment variable: $($entry.Key)"
  }
}

if (-not (Test-Path -LiteralPath $fixtureStatePath -PathType Leaf) -or
    -not (Test-Path -LiteralPath $runManifestPath -PathType Leaf)) {
  throw 'Fixture state manifest is missing; refusing to run Storage tests.'
}
$fixtureState = Get-Content -LiteralPath $fixtureStatePath -Raw | ConvertFrom-Json
if ($fixtureState.marker -ne 'rawdat-storage-security-fixture-v2' -or
    [string]::IsNullOrWhiteSpace($fixtureState.run_id)) {
  throw 'Fixture state manifest marker or run_id is invalid; refusing to run Storage tests.'
}
$runManifest = Get-Content -LiteralPath $runManifestPath -Raw | ConvertFrom-Json
if ($runManifest.fixture_marker -ne $fixtureState.marker -or
    $runManifest.run_id -ne $fixtureState.run_id) {
  throw 'Refusing to run: existing run manifest marker or run_id conflicts with fixture state.'
}

function Get-JsonObjectPropertyValue {
  param(
    [Parameter(Mandatory = $true)]$Object,
    [Parameter(Mandatory = $true)][string]$PropertyName,
    [Parameter(Mandatory = $true)][string]$Context
  )

  if ($null -eq $Object) {
    throw "Missing JSON object '$Context'; cannot read property '$PropertyName'."
  }

  $property = $Object.PSObject.Properties[$PropertyName]
  if ($null -eq $property) {
    throw "Missing JSON property '$Context.$PropertyName'; refusing to continue."
  }

  return $property.Value
}

if ($null -eq $runManifest.groups.own -or $runManifest.groups.own.id -ne $fixtureState.groups.own.id -or
    $null -eq $runManifest.groups.other -or $runManifest.groups.other.id -ne $fixtureState.groups.other.id) {
  throw 'Refusing to run: existing run manifest group ownership conflicts with fixture state.'
}
foreach ($role in @('admin', 'main', 'secondary', 'instructor', 'inactive')) {
  $stateUser = Get-JsonObjectPropertyValue -Object $fixtureState.users -PropertyName $role -Context 'fixtureState.users'
  $manifestUser = Get-JsonObjectPropertyValue -Object $runManifest.users -PropertyName $role -Context 'runManifest.users'
  if ($null -eq $stateUser -or $null -eq $manifestUser -or
      [string]$stateUser.id -ne [string]$manifestUser.id) {
    throw "Refusing to run: existing run manifest user ownership conflicts for '$role'."
  }
}
if ($null -eq $runManifest.objects -or $null -eq $runManifest.report_paths -or
    $null -eq $runManifest.report_probe) {
  throw 'Refusing to run: existing run manifest is incomplete.'
}

function Save-RunManifest {
  $runManifest | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $runManifestPath -Encoding UTF8
}

function Register-ManifestObject([string]$Path) {
  if (@($runManifest.objects | Where-Object { $_.path -eq $Path }).Count -eq 0) {
    $runManifest.objects += [ordered]@{ path = $Path; state = 'created' }
  }
  Save-RunManifest
}

function Register-ManifestReport([string]$Path) {
  if (@($runManifest.report_paths | Where-Object { $_ -eq $Path }).Count -eq 0) {
    $runManifest.report_paths += $Path
  }
  Save-RunManifest
}

function Mark-ManifestObjectDeleted([string]$Path) {
  foreach ($entry in $runManifest.objects) {
    if ($entry.path -eq $Path) { $entry.state = 'deleted' }
  }
  Save-RunManifest
}

function New-PublishableHeaders([string]$userJwt, [bool]$includeBearer = $true) {
  $headers = @{
    apikey = $publishableKey
  }
  if ($includeBearer) {
    $headers.Authorization = "Bearer $userJwt"
  }
  return $headers
}

function New-SecretHeaders {
  return @{
    apikey = $secretKey
    Authorization = "Bearer $secretKey"
  }
}

function Invoke-LocalRequest {
  param(
    [Parameter(Mandatory = $true)][ValidateSet('GET', 'POST', 'DELETE')][string]$Method,
    [Parameter(Mandatory = $true)][string]$Url,
    [Parameter(Mandatory = $true)][hashtable]$Headers,
    [byte[]]$Body,
    [string]$ContentType
  )

  try {
    $params = @{
      Method = $Method
      Uri = $Url
      Headers = $Headers
      ErrorAction = 'Stop'
      UseBasicParsing = $true
      MaximumRedirection = 0
    }
    if ($null -ne $Body) {
      $params.Body = $Body
      $params.ContentType = $ContentType
    }
    $response = Invoke-WebRequest @params
    return [pscustomobject]@{
      Status = [int]$response.StatusCode
      Body = [string]$response.Content
    }
  } catch {
    $webResponse = $_.Exception.Response
    if ($null -eq $webResponse) {
      throw
    }

    $responseBodyText = [string]$_.ErrorDetails.Message
    if ([string]::IsNullOrWhiteSpace($responseBodyText)) {
      $responseStream = $webResponse.GetResponseStream()
      if ($null -ne $responseStream) {
        $reader = New-Object System.IO.StreamReader($responseStream)
        try {
          $responseBodyText = $reader.ReadToEnd()
        } finally {
          $reader.Dispose()
        }
      } else {
        $responseBodyText = ''
      }
    }
    return [pscustomobject]@{
      Status = [int]$webResponse.StatusCode
      Body = [string]$responseBodyText
    }
  }
}

function Invoke-Storage {
  param(
    [ValidateSet('GET', 'POST', 'DELETE')][string]$Method,
    [string]$Path,
    [string]$Token,
    [byte[]]$Body,
    [string]$ContentType = 'application/pdf',
    [bool]$Anonymous = $false
  )
  if ($Method -eq 'POST') {
    Assert-StoragePathUnused -BucketId 'reports' -Path $Path
  }
  return Invoke-StorageBucket -BucketId 'reports' -Method $Method -Path $Path `
    -Headers (New-PublishableHeaders -userJwt $Token -includeBearer (-not $Anonymous)) `
    -Body $Body -ContentType $ContentType
}

function Invoke-StorageBucket {
  param(
    [ValidateSet('GET', 'POST', 'DELETE')][string]$Method,
    [Parameter(Mandatory = $true)][string]$BucketId,
    [Parameter(Mandatory = $true)][string]$Path,
    [Parameter(Mandatory = $true)][hashtable]$Headers,
    [byte[]]$Body,
    [string]$ContentType = 'application/pdf'
  )
  $encodedPath = (($Path -split '/') | ForEach-Object { [Uri]::EscapeDataString($_) }) -join '/'
  $encodedBucket = [Uri]::EscapeDataString($BucketId)
  $url = "$baseUrl/storage/v1/object/$encodedBucket/$encodedPath"
  return Invoke-LocalRequest -Method $Method -Url $url -Headers $Headers -Body $Body -ContentType $ContentType
}

function Test-StorageNotFoundResponse {
  param([Parameter(Mandatory = $true)]$Response)

  if ($Response.Status -eq 404) {
    return $true
  }

  if ($Response.Status -eq 400 -and -not [string]::IsNullOrWhiteSpace($Response.Body)) {
    try {
      $errorBody = ConvertFrom-Json -InputObject $Response.Body -ErrorAction Stop
      return ([string]$errorBody.statusCode -eq '404')
    } catch {
      return $false
    }
  }

  return $false
}

function Assert-StoragePathUnused {
  param([Parameter(Mandatory = $true)][string]$BucketId, [Parameter(Mandatory = $true)][string]$Path)
  $response = Invoke-StorageBucket -BucketId $BucketId -Method GET -Path $Path -Headers (New-SecretHeaders)
  if (-not (Test-StorageNotFoundResponse -Response $response)) {
    throw "Refusing Storage POST: path '$Path' in bucket '$BucketId' was not proven unused (HTTP $($response.Status))."
  }
}

function Invoke-StorageReadAsLocalAdmin([string]$Path) {
  return Invoke-StorageBucket -BucketId 'reports' -Method GET -Path $Path -Headers (New-SecretHeaders)
}

function Invoke-ReportDeleteProbe {
  param(
    [string]$BucketId,
    [string[]]$ObjectNames,
    [string[]]$ObjectVersions,
    [string]$Token
  )
  $payload = @{
    p_bucket_id = $BucketId
    p_names = $ObjectNames
    p_versions = $ObjectVersions
  } | ConvertTo-Json -Compress
  $body = [System.Text.Encoding]::UTF8.GetBytes($payload)
  return Invoke-LocalRequest -Method POST -Url "$baseUrl/rest/v1/rpc/authorize_report_delete_candidates" `
    -Headers (New-PublishableHeaders -userJwt $Token) -Body $body -ContentType 'application/json'
}

function Insert-ReportFixture {
  param(
    [string]$StoragePath,
    $GroupId,
    [string]$GeneratedBy
  )
  $payload = @{
    report_type = 'monthly'
    period_start = '2099-01-01'
    period_end = '2099-01-31'
    group_id = $GroupId
    storage_path = $StoragePath
    summary_data = @{ storage_security_test = $true }
    generated_by = $GeneratedBy
    is_auto = $false
  } | ConvertTo-Json -Compress
  $body = [System.Text.Encoding]::UTF8.GetBytes($payload)
  $headers = New-PublishableHeaders -userJwt $adminToken
  $headers.Prefer = 'return=representation'
  return Invoke-LocalRequest -Method POST -Url "$baseUrl/rest/v1/reports" -Headers $headers -Body $body -ContentType 'application/json'
}

function Assert-Status {
  param([string]$Name, $Response, [int[]]$Expected)
  if ($Expected -notcontains $Response.Status) {
    throw "${Name}: expected HTTP $($Expected -join ', '), got $($Response.Status). Body: $($Response.Body)"
  }
  Write-Host "PASS: $Name (HTTP $($Response.Status))" -ForegroundColor Green
}

function Assert-Denied {
  param([string]$Name, $Response, [bool]$Anonymous = $false)
  $expected = if ($Anonymous) { @(400, 401, 403) } else { @(400, 403) }
  Assert-Status -Name $Name -Response $Response -Expected $expected
}

function Assert-ObjectPresent {
  param([string]$Name, [string]$Path, [string]$Token)
  Assert-Status $Name (Invoke-Storage -Method GET -Path $Path -Token $Token) @(200)
}

function Assert-ObjectAbsent {
  param([string]$Name, [string]$Path, [string]$Token)
  $response = Invoke-Storage -Method GET -Path $Path -Token $Token
  Assert-Status $Name $response @(400, 404)
}

function Assert-ObjectAbsentWithServiceRole {
  param([string]$Name, [string]$Path)
  $response = Invoke-StorageBucket -BucketId 'reports' -Method GET -Path $Path -Headers (New-SecretHeaders)
  if (-not (Test-StorageNotFoundResponse -Response $response)) {
    throw "${Name}: object was not proven absent (HTTP $($response.Status)). Body: $($response.Body)"
  }
  Write-Host "PASS: $Name (object not found)" -ForegroundColor Green
}

function Assert-DeleteDeniedAndPreserved {
  param([string]$Name, [string]$Path, [string]$Token)
  Assert-Denied "$Name delete" (Invoke-Storage -Method DELETE -Path $Path -Token $Token)
  Assert-ObjectPresent "$Name object remains" $Path $adminToken
}

function Assert-LocalAuth([string]$Name, [string]$Token) {
  $response = Invoke-LocalRequest -Method GET -Url "$baseUrl/auth/v1/user" -Headers (New-PublishableHeaders -userJwt $Token)
  Assert-Status -Name "$Name local authentication" -Response $response -Expected @(200)
  return ($response.Body | ConvertFrom-Json)
}

function Assert-LocalIdentity([string]$Name, $AuthUser, [string]$RoleKey) {
  $expected = Get-JsonObjectPropertyValue -Object $runManifest.users -PropertyName $RoleKey -Context 'runManifest.users'
  if ($null -eq $expected -or $AuthUser.id -ne $expected.id -or $AuthUser.email -ne $expected.email) {
    throw "${Name}: JWT identity does not match the owned fixture manifest entry for '$RoleKey'."
  }
  Write-Host "PASS: $Name JWT identity matches its fixture manifest" -ForegroundColor Green
}

function Assert-LocalRole([string]$Name, [string]$Token, [string]$ExpectedRole, $AuthUser) {
  $profileUrl = "$baseUrl/rest/v1/profiles?id=eq.$($AuthUser.id)&select=id,role"
  $response = Invoke-LocalRequest -Method GET -Url $profileUrl -Headers (New-PublishableHeaders -userJwt $Token)
  Assert-Status -Name "$Name profile lookup" -Response $response -Expected @(200)
  $profiles = @($response.Body | ConvertFrom-Json)
  if ($profiles.Count -ne 1 -or $profiles[0].role -ne $ExpectedRole) {
    throw "${Name}: expected local profile role '$ExpectedRole' for auth user $($AuthUser.id)."
  }
  Write-Host "PASS: $Name role is $ExpectedRole" -ForegroundColor Green
}

function Assert-LocalInactive([string]$Name, [string]$Token, $AuthUser) {
  $profileUrl = "$baseUrl/rest/v1/profiles?id=eq.$($AuthUser.id)&select=id,role,is_active"
  $response = Invoke-LocalRequest -Method GET -Url $profileUrl -Headers (New-PublishableHeaders -userJwt $Token)
  Assert-Status -Name "$Name inactive profile lookup" -Response $response -Expected @(200)
  $profiles = @($response.Body | ConvertFrom-Json)
  if ($profiles.Count -ne 1 -or
      $profiles[0].role -ne 'admin' -or
      $profiles[0].is_active -ne $false) {
    throw "${Name}: expected an inactive Admin profile for auth user $($AuthUser.id)."
  }
  Write-Host "PASS: $Name is inactive" -ForegroundColor Green
}

$adminUser = Assert-LocalAuth -Name 'Admin' -Token $adminToken
$mainUser = Assert-LocalAuth -Name 'Main Supervisor' -Token $mainToken
$secondaryUser = Assert-LocalAuth -Name 'Secondary Supervisor' -Token $secondaryToken
$instructorUser = Assert-LocalAuth -Name 'Instructor' -Token $instructorToken
$inactiveUser = Assert-LocalAuth -Name 'Inactive account' -Token $inactiveToken
Assert-LocalIdentity -Name 'Admin' -AuthUser $adminUser -RoleKey 'admin'
Assert-LocalIdentity -Name 'Main Supervisor' -AuthUser $mainUser -RoleKey 'main'
Assert-LocalIdentity -Name 'Secondary Supervisor' -AuthUser $secondaryUser -RoleKey 'secondary'
Assert-LocalIdentity -Name 'Instructor' -AuthUser $instructorUser -RoleKey 'instructor'
Assert-LocalIdentity -Name 'Inactive account' -AuthUser $inactiveUser -RoleKey 'inactive'
Assert-LocalRole -Name 'Admin' -Token $adminToken -ExpectedRole 'admin' -AuthUser $adminUser
Assert-LocalRole -Name 'Main Supervisor' -Token $mainToken -ExpectedRole 'main_supervisor' -AuthUser $mainUser
Assert-LocalRole -Name 'Secondary Supervisor' -Token $secondaryToken -ExpectedRole 'secondary_supervisor' -AuthUser $secondaryUser
Assert-LocalRole -Name 'Instructor' -Token $instructorToken -ExpectedRole 'instructor' -AuthUser $instructorUser
Assert-LocalInactive -Name 'Inactive account' -Token $inactiveToken -AuthUser $inactiveUser

$suffix = [Guid]::NewGuid().ToString('N')
$adminPath = "monthly/$ownGroupId/storage-security-admin-$suffix.pdf"
$adminDeletePath = "monthly/$ownGroupId/storage-security-admin-delete-$suffix.pdf"
$mainDeniedPath = "monthly/$ownGroupId/storage-security-main-$suffix.pdf"
$mainUploadDeniedPath = "monthly/$ownGroupId/storage-security-main-upload-denied-$suffix.pdf"
$secondaryDeniedPath = "monthly/$ownGroupId/storage-security-secondary-$suffix.pdf"
$secondaryUploadDeniedPath = "monthly/$ownGroupId/storage-security-secondary-upload-denied-$suffix.pdf"
$instructorDeniedPath = "monthly/$ownGroupId/storage-security-instructor-$suffix.pdf"
$instructorUploadDeniedPath = "monthly/$ownGroupId/storage-security-instructor-upload-denied-$suffix.pdf"
$inactiveDeniedPath = "monthly/$ownGroupId/storage-security-inactive-$suffix.pdf"
$anonymousDeniedPath = "monthly/$ownGroupId/storage-security-anonymous-$suffix.pdf"
$anonymousUploadDeniedPath = "monthly/$ownGroupId/storage-security-anonymous-upload-denied-$suffix.pdf"
$ownPath = $adminPath
$otherPath = "monthly/$otherGroupId/storage-security-$suffix.pdf"
$schoolPath = "annual/school/storage-security-$suffix.pdf"
$orphanPath = "custom/$ownGroupId/orphan-storage-security-$suffix.pdf"
$adminDocumentsPath = "admin-documents/$($adminUser.id)/storage-security-delete-denied-$suffix.pdf"
$probeOrphanPath = [string]$runManifest.report_probe.orphan_path
if ($probeOrphanPath -notmatch "^custom/$([regex]::Escape([string]$ownGroupId))/report-delete-probe-orphan-$([regex]::Escape([string]$fixtureState.run_id))-[0-9a-fA-F]{32}\.pdf$") {
  throw 'Refusing to run: the manifest orphan path does not belong to the current fixture run.'
}
$probeEntries = @($runManifest.objects | Where-Object {
  $_.path -eq $probeOrphanPath -and $_.state -eq 'created' -and
  ($null -eq $_.run_id -or [string]$_.run_id -eq [string]$fixtureState.run_id) -and
  ($null -eq $_.owner_group_id -or [string]$_.owner_group_id -eq [string]$ownGroupId)
})
if ($probeEntries.Count -ne 1 -or @($runManifest.report_paths | Where-Object { $_ -eq $probeOrphanPath }).Count -ne 0) {
  throw 'Refusing to run: the manifest must contain exactly one owned live probe orphan outside report_paths.'
}
$probeObjectCheck = Invoke-StorageReadAsLocalAdmin -Path $probeOrphanPath
if ($probeObjectCheck.Status -ne 200) {
  throw "Refusing to run: the manifest probe orphan was not found in local Storage (HTTP $($probeObjectCheck.Status))."
}
$pdf = [System.Text.Encoding]::ASCII.GetBytes('%PDF-1.4`n% local storage security test`n')

try {
  # Admin creates all objects. Ownership is recorded immediately in the run manifest.
  foreach ($entry in @(
    @{ Name = 'Admin'; Path = $adminPath },
    @{ Name = 'Admin delete'; Path = $adminDeletePath },
    @{ Name = 'Main Supervisor'; Path = $mainDeniedPath },
    @{ Name = 'Secondary Supervisor'; Path = $secondaryDeniedPath },
    @{ Name = 'Instructor'; Path = $instructorDeniedPath },
    @{ Name = 'Inactive Admin'; Path = $inactiveDeniedPath },
    @{ Name = 'Anonymous'; Path = $anonymousDeniedPath }
  )) {
    Assert-Status "$($entry.Name) fixture upload" (Invoke-Storage -Method POST -Path $entry.Path -Token $adminToken -Body $pdf) @(200)
    Register-ManifestObject $entry.Path
  }

  Assert-Status 'Admin uploads other-group report fixture' (Invoke-Storage -Method POST -Path $otherPath -Token $adminToken -Body $pdf) @(200)
  Register-ManifestObject $otherPath
  Assert-Status 'Admin uploads school report' (Invoke-Storage -Method POST -Path $schoolPath -Token $adminToken -Body $pdf) @(200)
  Register-ManifestObject $schoolPath

  Assert-Denied 'Admin cannot read orphan group report' (Invoke-Storage -Method GET -Path $ownPath -Token $adminToken)

  foreach ($path in @($adminPath, $adminDeletePath, $mainDeniedPath, $secondaryDeniedPath, $instructorDeniedPath, $inactiveDeniedPath, $anonymousDeniedPath)) {
    Assert-Status "Admin inserts matching report row '$path'" (Insert-ReportFixture -StoragePath $path -GroupId $ownGroupId -GeneratedBy $adminUser.id) @(201)
    Register-ManifestReport $path
  }
  Assert-Status 'Admin inserts matching other-group report row' (Insert-ReportFixture -StoragePath $otherPath -GroupId $otherGroupId -GeneratedBy $adminUser.id) @(201)
  Register-ManifestReport $otherPath
  Assert-Status 'Admin inserts matching school report row' (Insert-ReportFixture -StoragePath $schoolPath -GroupId $null -GeneratedBy $adminUser.id) @(201)
  Register-ManifestReport $schoolPath

  $probeResponse = Invoke-ReportDeleteProbe -BucketId 'admin_documents' -ObjectNames @($ownPath) -ObjectVersions @('not-a-reports-version') -Token $adminToken
  Assert-Status 'Report authorization probe rejects non-reports bucket' $probeResponse @(200)
  $probeRowCount = Get-RpcJsonArrayElementCount -Json $probeResponse.Body
  if ($probeRowCount -ne 0) {
    throw 'Report authorization probe returned a candidate for a non-reports bucket.'
  }

  Assert-Status 'Admin deletes report object' (Invoke-Storage -Method DELETE -Path $adminDeletePath -Token $adminToken) @(200)
  Assert-ObjectAbsent 'Admin delete removes report object' $adminDeletePath $adminToken
  Mark-ManifestObjectDeleted $adminDeletePath

  # Reads are now allowed only after the matching report row exists.
  Assert-Status 'Admin reads group report' (Invoke-Storage -Method GET -Path $ownPath -Token $adminToken) @(200)

  # Main supervisor: read only.
  Assert-Status 'Main supervisor reads report' (Invoke-Storage -Method GET -Path $ownPath -Token $mainToken) @(200)
  Assert-Denied 'Main supervisor cannot upload' (Invoke-Storage -Method POST -Path $mainUploadDeniedPath -Token $mainToken -Body $pdf)
  Assert-ObjectAbsentWithServiceRole 'Main supervisor upload did not create an object' $mainUploadDeniedPath
  Assert-DeleteDeniedAndPreserved 'Main supervisor cannot' $mainDeniedPath $mainToken

  # Secondary supervisor: own group only, no writes.
  Assert-Status 'Secondary supervisor reads own-group report' (Invoke-Storage -Method GET -Path $ownPath -Token $secondaryToken) @(200)
  Assert-Denied 'Secondary supervisor cannot read another group report' (Invoke-Storage -Method GET -Path $otherPath -Token $secondaryToken)
  Assert-Denied 'Secondary supervisor cannot upload' (Invoke-Storage -Method POST -Path $secondaryUploadDeniedPath -Token $secondaryToken -Body $pdf)
  Assert-ObjectAbsentWithServiceRole 'Secondary supervisor upload did not create an object' $secondaryUploadDeniedPath
  Assert-DeleteDeniedAndPreserved 'Secondary supervisor cannot' $secondaryDeniedPath $secondaryToken

  # Instructor: no Storage access.
  Assert-Denied 'Instructor cannot read report' (Invoke-Storage -Method GET -Path $ownPath -Token $instructorToken)
  Assert-Denied 'Instructor cannot upload' (Invoke-Storage -Method POST -Path $instructorUploadDeniedPath -Token $instructorToken -Body $pdf)
  Assert-ObjectAbsentWithServiceRole 'Instructor upload did not create an object' $instructorUploadDeniedPath
  Assert-DeleteDeniedAndPreserved 'Instructor cannot' $instructorDeniedPath $instructorToken

  # Inactive profiles must not gain Storage permissions from a valid Auth JWT.
  Assert-DeleteDeniedAndPreserved 'Inactive account cannot' $inactiveDeniedPath $inactiveToken

  # Anonymous: no read or upload access. apikey alone is intentionally used.
  Assert-Denied 'Anonymous cannot read report' (Invoke-Storage -Method GET -Path $ownPath -Token '' -Anonymous $true) $true
  Assert-Denied 'Anonymous cannot upload' (Invoke-Storage -Method POST -Path $anonymousUploadDeniedPath -Token '' -Body $pdf -Anonymous $true) $true
  Assert-ObjectAbsentWithServiceRole 'Anonymous upload did not create an object' $anonymousUploadDeniedPath
  Assert-Denied 'Anonymous cannot delete' (Invoke-Storage -Method DELETE -Path $anonymousDeniedPath -Token '' -Anonymous $true) $true
  Assert-ObjectPresent 'Anonymous delete leaves object present' $anonymousDeniedPath $adminToken

  # admin_documents DELETE is allowed only to Admin/Main and requires a
  # matching documents row. Use Secondary Supervisor as the unauthorized role.
  # The object is uploaded with the local service key only to create a synthetic
  # object; it is never used to prove the user's authorization.
  Assert-StoragePathUnused -BucketId 'admin_documents' -Path $adminDocumentsPath
  $adminDocumentsUpload = Invoke-StorageBucket -BucketId 'admin_documents' -Method POST `
    -Path $adminDocumentsPath -Headers (New-SecretHeaders) -Body $pdf
  Assert-Status 'Service key uploads admin_documents denial fixture' $adminDocumentsUpload @(200, 201)
  Register-ManifestObject $adminDocumentsPath
  $adminDocumentsBefore = Invoke-StorageBucket -BucketId 'admin_documents' -Method GET `
    -Path $adminDocumentsPath -Headers (New-SecretHeaders)
  Assert-Status 'admin_documents object exists before DELETE' $adminDocumentsBefore @(200)
  $adminDocumentsDelete = Invoke-StorageBucket -BucketId 'admin_documents' -Method DELETE `
    -Path $adminDocumentsPath -Headers (New-PublishableHeaders -userJwt $secondaryToken)
  Assert-Denied 'Secondary supervisor cannot delete admin_documents object' $adminDocumentsDelete
  $adminDocumentsAfter = Invoke-StorageBucket -BucketId 'admin_documents' -Method GET `
    -Path $adminDocumentsPath -Headers (New-SecretHeaders)
  Assert-Status 'admin_documents object remains after denied delete' $adminDocumentsAfter @(200)
  Write-Host "PASS: admin_documents denied DELETE preserved '$adminDocumentsPath'." -ForegroundColor Green

  # Path validation: admin has the role but malformed names must still be denied.
  [string[]]$invalidPaths = @(
    "monthly/${ownGroupId}/missing-extension",
    "monthly/${ownGroupId}/wrong.txt",
    "monthly/${ownGroupId}/upper.PDF",
    "monthly/${ownGroupId}/extra.pdf/part",
    "monthly//${suffix}.pdf",
    "monthly/${ownGroupId}/",
    "other/${ownGroupId}/wrong-type.pdf"
  )
  if ($invalidPaths.Count -ne 7) {
    throw "Invalid-path test definition must contain exactly 7 cases; found $($invalidPaths.Count)."
  }

  $invalidPathCaseCount = 0
  foreach ($invalidPathValue in $invalidPaths) {
    [string]$invalidPath = $invalidPathValue
    $invalidPathResponse = Invoke-Storage -Method POST -Path $invalidPath -Token $adminToken -Body $pdf
    Assert-Denied "Admin rejects invalid path '$invalidPath'" $invalidPathResponse
    Assert-ObjectAbsentWithServiceRole "Invalid path '$invalidPath' did not create an object" $invalidPath
    $invalidPathCaseCount++
  }
  if ($invalidPathCaseCount -ne 7) {
    throw "Invalid-path test executed $invalidPathCaseCount cases; expected 7."
  }

  # An orphan remains deletable by Admin even without a reports row.
  Assert-Status 'Admin uploads orphan report' (Invoke-Storage -Method POST -Path $orphanPath -Token $adminToken -Body $pdf) @(200)
  Register-ManifestObject $orphanPath
  Assert-Denied 'Admin cannot read orphan report before cleanup' (Invoke-Storage -Method GET -Path $orphanPath -Token $adminToken)
  Assert-Status 'Admin deletes orphan report' (Invoke-Storage -Method DELETE -Path $orphanPath -Token $adminToken) @(200)
  Assert-ObjectAbsent 'Admin delete removes orphan report' $orphanPath $adminToken
  Register-ManifestObject $orphanPath
  Mark-ManifestObjectDeleted $orphanPath

  # Reuse the separately provisioned, owned orphan for the read-only SQL probe.
  # It was verified above with a local management read. Never upload it here.
  Write-Host 'PASS: Reused the owned SQL authorization probe orphan; no upload performed.' -ForegroundColor Green
} catch {
  Write-Host "TEST FAILURE: $($_.Exception.Message)" -ForegroundColor Red
  Write-Host "Run manifest retained at: $runManifestPath" -ForegroundColor Yellow
  exit 1
}

Save-RunManifest
Write-Host 'Storage security test completed against local Supabase only.' -ForegroundColor Cyan
Write-Host "Run manifest retained at: $runManifestPath" -ForegroundColor Cyan
