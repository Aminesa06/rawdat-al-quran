[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)]
  [ValidatePattern('^report\.delete\.probe\.admin\.[0-9a-f]{32}@rawdat\.local$')]
  [string]$ExpectedEmail,

  [string]$ExpectedUsername
)

$ErrorActionPreference = 'Stop'

$baseUrl = if ($env:SUPABASE_LOCAL_URL) { $env:SUPABASE_LOCAL_URL.TrimEnd('/') } else { 'http://127.0.0.1:54321' }
if ($baseUrl -ne 'http://127.0.0.1:54321') {
  throw 'BLOCKED: SUPABASE_LOCAL_URL must be exactly http://127.0.0.1:54321.'
}

$secretKey = $env:SUPABASE_LOCAL_SECRET_KEY
if ([string]::IsNullOrWhiteSpace($secretKey)) {
  throw 'BLOCKED: SUPABASE_LOCAL_SECRET_KEY is required in the current PowerShell process.'
}

function Invoke-LocalRead {
  param(
    [Parameter(Mandatory = $true)][ValidateSet('GET')][string]$Method,
    [Parameter(Mandatory = $true)][string]$Url
  )

  $headers = @{
    apikey = $secretKey
    Authorization = "Bearer $secretKey"
  }

  try {
    return Invoke-RestMethod -Method $Method -Uri $Url -Headers $headers -ContentType 'application/json'
  } catch {
    throw "BLOCKED: Local read failed for endpoint '$([Uri]$Url).AbsolutePath': $($_.Exception.Message)"
  }
}

try {
  $health = Invoke-WebRequest -Method Get -Uri "$baseUrl/auth/v1/health" -UseBasicParsing -TimeoutSec 10
  if ($health.StatusCode -lt 200 -or $health.StatusCode -ge 300) {
    throw "BLOCKED: Local Auth health endpoint returned HTTP $($health.StatusCode)."
  }

  $usersResponse = Invoke-LocalRead -Method GET -Url "$baseUrl/auth/v1/admin/users?per_page=1000"
  $matches = @($usersResponse.users | Where-Object { $_.email -ceq $ExpectedEmail })

  if ($matches.Count -eq 0) {
    Write-Output 'AUTH_USER=NOT_FOUND'
    Write-Output 'PROFILE=NOT_CHECKED'
    Write-Output 'OWNERSHIP=NOT_VERIFIED'
    exit 0
  }
  if ($matches.Count -ne 1) {
    throw "FAIL: Expected exactly one Auth user for the supplied synthetic email; found $($matches.Count)."
  }

  $authUser = $matches[0]
  $authId = [string]$authUser.id
  if ([string]::IsNullOrWhiteSpace($authId)) {
    throw 'FAIL: Matching Auth user has no usable id.'
  }

  $metadata = $authUser.user_metadata
  $marker = if ($metadata) { [string]$metadata.fixture_marker } else { '' }
  $runId = if ($metadata) { [string]$metadata.run_id } else { '' }
  if ($marker -ne 'rawdat-report-delete-probe-admin-v1' -or
      $runId -notmatch '^[0-9a-f]{32}$') {
    throw 'FAIL: Auth user does not carry the expected synthetic fixture marker and run identity.'
  }

  $encodedId = [Uri]::EscapeDataString($authId)
  $profileUrl = "$baseUrl/rest/v1/profiles?id=eq.$encodedId&select=id,username,role,is_active,session_version"
  $profiles = @(Invoke-LocalRead -Method GET -Url $profileUrl)
  if ($profiles.Count -ne 1) {
    throw "FAIL: Expected exactly one matching profile for the Auth user; found $($profiles.Count)."
  }

  $profile = $profiles[0]
  if ([string]$profile.id -ne $authId) {
    throw 'FAIL: profiles.id does not match the Auth user id.'
  }
  if ($ExpectedUsername -and [string]$profile.username -cne $ExpectedUsername) {
    throw 'FAIL: Profile username does not match the supplied expected username.'
  }
  if ([string]$profile.role -cne 'admin') {
    throw 'FAIL: Profile role is not admin.'
  }
  if ($profile.is_active -ne $true) {
    throw 'FAIL: Profile is not active.'
  }
  if ([int]$profile.session_version -ne 1) {
    throw 'FAIL: Profile session_version is not 1.'
  }

  Write-Output 'LOCAL_API=PASS'
  Write-Output 'AUTH_USER=FOUND_UNIQUE'
  Write-Output 'AUTH_PROFILE_ID_MATCH=PASS'
  Write-Output 'FIXTURE_OWNERSHIP_METADATA=PASS'
  Write-Output 'PROFILE_ROLE=admin'
  Write-Output 'PROFILE_ACTIVE=YES'
  Write-Output 'PROFILE_SESSION_VERSION=1'
  Write-Output 'READ_ONLY=YES'
} catch {
  if ($_.Exception.Message -like 'BLOCKED:*' -or $_.Exception.Message -like 'FAIL:*') {
    throw
  }
  throw "BLOCKED: $($_.Exception.Message)"
}
