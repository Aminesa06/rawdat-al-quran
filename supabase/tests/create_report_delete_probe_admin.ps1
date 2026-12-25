[CmdletBinding()]
param(
  [string]$ManifestPath = (Join-Path $PSScriptRoot 'report_delete_probe_admin_fixture_manifest.json')
)

$ErrorActionPreference = 'Stop'
$baseUrl = if ($env:SUPABASE_LOCAL_URL) { $env:SUPABASE_LOCAL_URL.TrimEnd('/') } else { 'http://127.0.0.1:54321' }
if ($baseUrl -ne 'http://127.0.0.1:54321') {
  throw 'BLOCKED: SUPABASE_LOCAL_URL must be exactly http://127.0.0.1:54321.'
}

function Read-DotEnvValue([string]$Name) {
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

$secretKey = if ($env:SUPABASE_LOCAL_SECRET_KEY) { $env:SUPABASE_LOCAL_SECRET_KEY } else { Read-DotEnvValue 'SUPABASE_SERVICE_ROLE_KEY' }
$publishableKey = if ($env:SUPABASE_LOCAL_PUBLISHABLE_KEY) { $env:SUPABASE_LOCAL_PUBLISHABLE_KEY } else { Read-DotEnvValue 'SUPABASE_ANON_KEY' }
if ([string]::IsNullOrWhiteSpace($secretKey) -or [string]::IsNullOrWhiteSpace($publishableKey)) {
  throw 'BLOCKED: Local management and publishable keys are required in memory.'
}
if (Test-Path -LiteralPath $ManifestPath) {
  throw 'Refusing to create: the independent fixture manifest already exists.'
}

function Assert-LocalUrl([string]$Url) {
  if (-not $Url.StartsWith($baseUrl, [System.StringComparison]::Ordinal)) {
    throw 'BLOCKED: request URL is not the confirmed Local API endpoint.'
  }
}

function Invoke-LocalJson {
  param(
    [ValidateSet('GET','POST')][string]$Method,
    [string]$Path,
    [hashtable]$Headers,
    $Body
  )
  $url = "$baseUrl$Path"
  Assert-LocalUrl $url
  $params = @{ Method = $Method; Uri = $url; Headers = $Headers; ContentType = 'application/json' }
  if ($null -ne $Body) { $params.Body = ($Body | ConvertTo-Json -Depth 10 -Compress) }
  try { return Invoke-RestMethod @params } catch { throw "Local request failed at '$Path': $($_.Exception.Message)" }
}

function Write-Manifest($Manifest) {
  $Manifest | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $ManifestPath -Encoding UTF8
}

function Short-Id([string]$Value) {
  if ($Value.Length -le 8) { return $Value }
  return $Value.Substring(0, 8) + '…'
}

$runId = [Guid]::NewGuid().ToString('N')
$marker = 'rawdat-report-delete-probe-admin-v1'
$email = "report.delete.probe.admin.$runId@rawdat.local"
$username = "report_delete_probe_admin_$runId"
$password = 'Aa1!' + ([Guid]::NewGuid().ToString('N'))
$createdAt = [DateTime]::UtcNow.ToString('o')
$adminHeaders = @{ apikey = $secretKey; Authorization = "Bearer $secretKey" }
$userHeaders = @{ apikey = $publishableKey }
$manifest = [ordered]@{
  version = 1
  fixture_marker = $marker
  run_id = $runId
  auth_user_id = $null
  email = $email
  username = $username
  purpose = 'report_delete_authorization_probe_admin'
  created_at = $createdAt
  auth_status = 'not_created'
  profile_status = 'not_started'
  jwt_status = 'not_started'
}

try {
  Assert-LocalUrl "$baseUrl/auth/v1/health"
  $health = Invoke-WebRequest -Method Get -Uri "$baseUrl/auth/v1/health" -UseBasicParsing -TimeoutSec 10
  if ($health.StatusCode -lt 200 -or $health.StatusCode -ge 300) { throw "BLOCKED: Local Auth health returned HTTP $($health.StatusCode)." }

  $existing = Invoke-LocalJson -Method GET -Path '/auth/v1/admin/users?per_page=1000' -Headers $adminHeaders -Body $null
  if (@($existing.users | Where-Object { $_.email -ceq $email }).Count -ne 0) {
    throw 'Refusing to create: generated synthetic email already exists.'
  }

  $auth = Invoke-LocalJson -Method POST -Path '/auth/v1/admin/users' -Headers $adminHeaders -Body @{
    email = $email
    password = $password
    email_confirm = $true
    user_metadata = @{
      fixture_marker = $marker
      run_id = $runId
      fixture_username = $username
      purpose = 'report_delete_authorization_probe_admin'
    }
  }
  $userId = [string]$auth.id
  if ([string]::IsNullOrWhiteSpace($userId)) { throw 'FAIL: Auth creation returned no user id.' }
  $manifest.auth_user_id = $userId
  $manifest.auth_status = 'created'
  Write-Manifest $manifest

  $profile = Invoke-LocalJson -Method POST -Path '/rest/v1/profiles' -Headers (@{ apikey = $secretKey; Authorization = "Bearer $secretKey"; Prefer = 'return=representation' }) -Body @{
    id = $userId
    username = $username
    full_name = 'Local Report Delete Probe Admin'
    role = 'admin'
    is_active = $true
    session_version = 1
  }
  $manifest.profile_status = 'created'
  Write-Manifest $manifest

  $encodedId = [Uri]::EscapeDataString($userId)
  $rows = @(Invoke-LocalJson -Method GET -Path "/rest/v1/profiles?id=eq.$encodedId&select=id,username,role,is_active,session_version" -Headers $adminHeaders -Body $null)
  if ($rows.Count -ne 1 -or [string]$rows[0].id -ne $userId -or [string]$rows[0].role -ne 'admin' -or $rows[0].is_active -ne $true -or [int]$rows[0].session_version -ne 1) {
    throw 'FAIL: Created Profile did not match the Auth user or required Admin fields.'
  }

  $login = Invoke-LocalJson -Method POST -Path '/auth/v1/token?grant_type=password' -Headers $userHeaders -Body @{ email = $email; password = $password }
  $token = [string]$login.access_token
  if ([string]::IsNullOrWhiteSpace($token)) { throw 'FAIL: Local sign-in returned no access token.' }
  $env:SUPABASE_STORAGE_ADMIN_TOKEN = $token
  $identity = Invoke-LocalJson -Method GET -Path '/auth/v1/user' -Headers (@{ apikey = $publishableKey; Authorization = "Bearer $token" }) -Body $null
  if ([string]$identity.id -ne $userId -or [string]$identity.email -ne $email) { throw 'FAIL: Access JWT identity did not match the created Auth user.' }
  $manifest.jwt_status = 'verified_in_process_only'
  Write-Manifest $manifest

  Write-Output 'AUTH_USER=CREATED'
  Write-Output "AUTH_USER_ID=$(Short-Id $userId)"
  Write-Output 'PROFILE=CREATED_AND_VERIFIED'
  Write-Output 'ROLE=admin'
  Write-Output 'ACTIVE=YES'
  Write-Output 'JWT_IDENTITY=VERIFIED'
  Write-Output 'JWT_SCOPE=PROCESS_ONLY'
  Write-Output "MANIFEST=$ManifestPath"
} catch {
  if ($manifest.auth_status -eq 'created' -and (Test-Path -LiteralPath $ManifestPath)) {
    $manifest.profile_status = 'failed_or_incomplete'
    $manifest.jwt_status = 'not_verified'
    Write-Manifest $manifest
  }
  throw
}
