[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$baseUrl = if ($env:SUPABASE_LOCAL_URL) { $env:SUPABASE_LOCAL_URL.TrimEnd('/') } else { 'http://127.0.0.1:54321' }
if ($baseUrl -ne 'http://127.0.0.1:54321') {
  throw 'BLOCKED: SUPABASE_LOCAL_URL must be exactly http://127.0.0.1:54321.'
}

$secretKey = $env:SUPABASE_LOCAL_SECRET_KEY
if ([string]::IsNullOrWhiteSpace($secretKey)) {
  throw 'BLOCKED: SUPABASE_LOCAL_SECRET_KEY is required in the current PowerShell process.'
}

$expectedMarker = 'rawdat-report-delete-probe-admin-v1'
$emailPattern = '^report\.delete\.probe\.admin\.[0-9a-f]{32}@rawdat\.local$'
$usernamePattern = '^report_delete_probe_admin_[0-9a-f]{32}$'
$runIdPattern = '^[0-9a-f]{32}$'

function Short-Id([string]$Value) {
  if ([string]::IsNullOrWhiteSpace($Value)) { return '<missing>' }
  if ($Value.Length -le 8) { return $Value }
  return $Value.Substring(0, 8) + '…'
}

function Invoke-LocalGet([string]$Url) {
  $headers = @{
    apikey = $secretKey
    Authorization = "Bearer $secretKey"
  }
  try {
    return Invoke-RestMethod -Method Get -Uri $Url -Headers $headers -ContentType 'application/json'
  } catch {
    throw "BLOCKED: Local GET failed for '$([Uri]$Url).AbsolutePath': $($_.Exception.Message)"
  }
}

try {
  $health = Invoke-WebRequest -Method Get -Uri "$baseUrl/auth/v1/health" -UseBasicParsing -TimeoutSec 10
  if ($health.StatusCode -lt 200 -or $health.StatusCode -ge 300) {
    throw "BLOCKED: Local Auth health returned HTTP $($health.StatusCode)."
  }

  $authResponse = Invoke-LocalGet "$baseUrl/auth/v1/admin/users?per_page=1000"
  $authCandidates = @($authResponse.users | Where-Object {
    $email = [string]$_.email
    $metadata = $_.user_metadata
    $marker = if ($metadata) { [string]$metadata.fixture_marker } else { '' }
    $runId = if ($metadata) { [string]$metadata.run_id } else { '' }
    (($email -match $emailPattern) -or
      ($marker -ceq $expectedMarker -and $runId -match $runIdPattern))
  })

  $profileQuery = [Uri]::EscapeDataString('like.report_delete_probe_admin_*')
  $profileResponse = Invoke-LocalGet "$baseUrl/rest/v1/profiles?username=$profileQuery&select=id,username,role,is_active,session_version"
  $profileCandidates = @($profileResponse | Where-Object {
    ([string]$_.username) -match $usernamePattern
  })

  $authById = @{}
  foreach ($user in $authCandidates) {
    $id = [string]$user.id
    if ($id) { $authById[$id] = $user }
  }
  $profileById = @{}
  foreach ($profile in $profileCandidates) {
    $id = [string]$profile.id
    if ($id) {
      if ($profileById.ContainsKey($id)) {
        throw "FAIL: Multiple matching profiles found for Auth ID $(Short-Id $id)."
      }
      $profileById[$id] = $profile
    }
  }

  if ($authCandidates.Count -eq 0 -and $profileCandidates.Count -eq 0) {
    Write-Output 'RESULT=NO_MATCH'
    Write-Output 'AUTH_USERS=0'
    Write-Output 'PROFILES=0'
    exit 0
  }
  if ($authCandidates.Count -gt 1 -or $profileCandidates.Count -gt 1) {
    Write-Output 'RESULT=MULTIPLE_MATCHES'
  }

  foreach ($user in $authCandidates) {
    $id = [string]$user.id
    if ($profileById.ContainsKey($id)) {
      $profile = $profileById[$id]
      $valid = ([string]$profile.id -ceq $id -and
        [string]$profile.role -ceq 'admin' -and
        $profile.is_active -eq $true -and
        [int]$profile.session_version -eq 1)
      if ($valid) {
        Write-Output "MATCH=AUTH_AND_PROFILE ID=$(Short-Id $id) ROLE=admin ACTIVE=YES SESSION_VERSION=1"
      } else {
        Write-Output "MATCH=AUTH_AND_PROFILE_INCONSISTENT ID=$(Short-Id $id)"
      }
    } else {
      Write-Output "MATCH=AUTH_WITHOUT_PROFILE ID=$(Short-Id $id)"
    }
  }

  foreach ($profile in $profileCandidates) {
    $id = [string]$profile.id
    if (-not $authById.ContainsKey($id)) {
      Write-Output "MATCH=PROFILE_WITHOUT_AUTH ID=$(Short-Id $id)"
    }
  }

  Write-Output "AUTH_CANDIDATES=$($authCandidates.Count)"
  Write-Output "PROFILE_CANDIDATES=$($profileCandidates.Count)"
  Write-Output 'READ_ONLY=YES'
} catch {
  if ($_.Exception.Message -like 'BLOCKED:*' -or $_.Exception.Message -like 'FAIL:*') {
    throw
  }
  throw "BLOCKED: $($_.Exception.Message)"
}
