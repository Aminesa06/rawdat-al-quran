[CmdletBinding()]
param(
  [switch]$AdminOnly
)

$ErrorActionPreference = 'Stop'

# Local-only fixture preparation for storage_security_test.ps1.
# The state file contains IDs and marker names only; no passwords or tokens.

$baseUrl = if ($env:SUPABASE_LOCAL_URL) { $env:SUPABASE_LOCAL_URL } else { 'http://127.0.0.1:54321' }
$allowedLocalUrls = @('http://127.0.0.1:54321', 'http://localhost:54321')
if ($baseUrl -notin $allowedLocalUrls) {
  throw "Refusing to run: SUPABASE_LOCAL_URL must be exactly http://127.0.0.1:54321 or http://localhost:54321."
}

try {
  $parsedUrl = [Uri]$baseUrl
} catch {
  throw 'Refusing to run: SUPABASE_LOCAL_URL is not a valid URL.'
}
if ($parsedUrl.Scheme -ne 'http' -or
    $parsedUrl.Port -ne 54321 -or
    $parsedUrl.UserInfo -ne '' -or
    $parsedUrl.Query -ne '' -or
    $parsedUrl.Fragment -ne '' -or
    $parsedUrl.AbsolutePath -ne '/') {
  throw 'Refusing to run: SUPABASE_LOCAL_URL contains an unsupported scheme, port, user info, query, fragment, or path.'
}

# Clear only fixture outputs from a previous full run. Local Supabase keys remain intact.
if (-not $AdminOnly) {
  $env:SUPABASE_STORAGE_ADMIN_TOKEN = $null
  $env:SUPABASE_STORAGE_MAIN_TOKEN = $null
  $env:SUPABASE_STORAGE_SECONDARY_TOKEN = $null
  $env:SUPABASE_STORAGE_INSTRUCTOR_TOKEN = $null
  $env:SUPABASE_STORAGE_INACTIVE_TOKEN = $null
  $env:SUPABASE_STORAGE_OWN_GROUP_ID = $null
  $env:SUPABASE_STORAGE_OTHER_GROUP_ID = $null
}

$publishableKey = $env:SUPABASE_LOCAL_PUBLISHABLE_KEY
$secretKey = $env:SUPABASE_LOCAL_SECRET_KEY
if ([string]::IsNullOrWhiteSpace($publishableKey) -or [string]::IsNullOrWhiteSpace($secretKey)) {
  throw 'Set SUPABASE_LOCAL_PUBLISHABLE_KEY and SUPABASE_LOCAL_SECRET_KEY from Supabase Local first.'
}

$statePath = Join-Path $PSScriptRoot 'storage_test_fixture_state_v2.json'
$marker = 'rawdat-storage-security-fixture-v2'
$passwordLength = 30

function New-PublishableHeaders([string]$userJwt) {
  return @{
    apikey = $publishableKey
    Authorization = "Bearer $userJwt"
  }
}

function New-SecretHeaders {
  return @{
    apikey = $secretKey
  }
}

function Invoke-LocalRequest {
  param(
    [Parameter(Mandatory = $true)][ValidateSet('GET', 'POST', 'PATCH', 'PUT', 'DELETE')][string]$Method,
    [Parameter(Mandatory = $true)][string]$Url,
    [Parameter(Mandatory = $true)][hashtable]$Headers,
    [byte[]]$Body,
    [string]$ContentType = 'application/json'
  )

  try {
    $params = @{
      Method = $Method
      Uri = $Url
      Headers = $Headers
      ErrorAction = 'Stop'
      UseBasicParsing = $true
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

function Convert-JsonBody($Value) {
  return [System.Text.Encoding]::UTF8.GetBytes(($Value | ConvertTo-Json -Depth 10 -Compress))
}

function Invoke-AdminAuth {
  param([string]$Method, [string]$Path, $Body)
  $headers = New-SecretHeaders
  $bytes = if ($null -eq $Body) { $null } else { Convert-JsonBody $Body }
  return Invoke-LocalRequest -Method $Method -Url "$baseUrl/auth/v1/$Path" -Headers $headers -Body $bytes
}

function Invoke-LocalRest {
  param([string]$Method, [string]$Path, $Body)
  $headers = New-SecretHeaders
  $headers.Prefer = 'return=representation'
  $bytes = if ($null -eq $Body) { $null } else { Convert-JsonBody $Body }
  return Invoke-LocalRequest -Method $Method -Url "$baseUrl/rest/v1/$Path" -Headers $headers -Body $bytes
}

function Assert-Status([string]$Operation, $Response, [int[]]$Expected) {
  if ($Expected -notcontains $Response.Status) {
    $responseBody = if ($null -eq $Response.Body -or [string]::IsNullOrWhiteSpace([string]$Response.Body)) {
      '<empty response body>'
    } else {
      [string]$Response.Body
    }
    throw "$Operation failed with HTTP $($Response.Status). Response body: $responseBody"
  }
}

function New-RandomPassword {
  $bytes = New-Object byte[] $passwordLength
  $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
  try {
    $rng.GetBytes($bytes)
  } finally {
    $rng.Dispose()
  }
  $hex = [BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant()
  return 'Aa1!' + $hex
}

function Save-State($State) {
  $State | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $statePath -Encoding UTF8
}

function Set-StateProperty($Object, [string]$Name, $Value) {
  if ($null -ne $Object.PSObject.Properties[$Name]) {
    $Object.$Name = $Value
  } else {
    $Object | Add-Member -NotePropertyName $Name -NotePropertyValue $Value
  }
}

function Load-State {
  if (-not (Test-Path -LiteralPath $statePath)) {
    return $null
  }
  return Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json
}

function Find-AuthUser([string]$Email) {
  $response = Invoke-AdminAuth -Method GET -Path 'admin/users?per_page=1000&page=1' -Body $null
  Assert-Status 'List local Auth users' $response @(200)
  $users = @((ConvertFrom-Json $response.Body).users)
  return $users | Where-Object { $_.email -eq $Email } | Select-Object -First 1
}

function Ensure-AuthUser {
  param($State, [string]$Key, [string]$Email, [string]$Username)
  $entry = $State.users.$Key
  $password = New-RandomPassword
  $user = if ($null -ne $entry) {
    $response = Invoke-AdminAuth -Method GET -Path "admin/users/$($entry.id)" -Body $null
    if ($response.Status -eq 200) { ConvertFrom-Json $response.Body } else { $null }
  } else { $null }

  if ($null -ne $user -and
      ($user.email -ne $Email -or
       $user.user_metadata.$marker -ne $true -or
       $user.user_metadata.fixture_run_id -ne $State.run_id)) {
    throw "Refusing to use Auth user '$($entry.id)': email, fixture marker, or run ownership does not match."
  }

  if ($null -eq $user) {
    $existing = Find-AuthUser -Email $Email
    if ($null -ne $existing) {
      throw "Refusing to use existing Auth user '$Email' because it is not owned by this fixture manifest."
    } else {
      $body = @{
        email = $Email
        password = $password
        email_confirm = $true
        user_metadata = @{ $marker = $true; fixture_username = $Username; fixture_run_id = $State.run_id }
      }
      $response = Invoke-AdminAuth -Method POST -Path 'admin/users' -Body $body
      Assert-Status "Create local Auth user '$Username'" $response @(200, 201)
      $user = ConvertFrom-Json $response.Body
    }
  }

  $update = @{
    password = $password
    email_confirm = $true
    user_metadata = @{ $marker = $true; fixture_username = $Username; fixture_run_id = $State.run_id }
  }
  $response = Invoke-AdminAuth -Method PUT -Path "admin/users/$($user.id)" -Body $update
  Assert-Status "Reset local password for '$Username'" $response @(200)

  Set-StateProperty $State.users $Key ([pscustomobject]@{
    id = $user.id
    email = $Email
    username = $Username
  })
  Save-State $State
  return [pscustomobject]@{
    Id = $user.id
    Email = $Email
    Password = $password
  }
}

function Ensure-Profile {
  param($State, [string]$Key, [string]$UserId, [string]$Username, [string]$FullName, [string]$Role)
  $path = "profiles?id=eq.$UserId&select=id,username,full_name,role,is_active"
  $response = Invoke-LocalRest -Method GET -Path $path -Body $null
  Assert-Status "Read profile '$Username'" $response @(200)
  $rows = @((ConvertFrom-Json $response.Body))
  if ($rows.Count -eq 0) {
    $body = @{
      id = $UserId
      username = $Username
      full_name = $FullName
      role = $Role
      is_active = $true
    }
    $response = Invoke-LocalRest -Method POST -Path 'profiles' -Body $body
    Assert-Status "Create profile '$Username'" $response @(201)
  } else {
    $profile = $rows[0]
    if ($profile.id -ne $UserId -or
        $profile.username -ne $Username -or
        $profile.full_name -ne $FullName -or
        $profile.role -ne $Role -or
        $profile.is_active -ne $true) {
      throw "Refusing to modify profile '$UserId': existing id, username, full_name, role, or is_active does not match the fixture."
    }
  }
  Set-StateProperty $State.profiles $Key $UserId
  Save-State $State
}

function Ensure-InactiveProfile {
  param($State, [string]$Key, [string]$UserId, [string]$Username, [string]$FullName, [string]$Role)
  $path = "profiles?id=eq.$UserId&select=id,username,full_name,role,is_active"
  $response = Invoke-LocalRest -Method GET -Path $path -Body $null
  Assert-Status "Read inactive profile '$Username'" $response @(200)
  $rows = @((ConvertFrom-Json $response.Body))
  if ($rows.Count -eq 0) {
    $body = @{
      id = $UserId
      username = $Username
      full_name = $FullName
      role = $Role
      is_active = $false
    }
    $response = Invoke-LocalRest -Method POST -Path 'profiles' -Body $body
    Assert-Status "Create inactive profile '$Username'" $response @(201)
  } else {
    $profile = $rows[0]
    if ($profile.id -ne $UserId -or
        $profile.username -ne $Username -or
        $profile.full_name -ne $FullName -or
        $profile.role -ne $Role -or
        $profile.is_active -ne $false) {
      throw "Refusing to modify inactive profile '$UserId': existing identity or inactive state does not match the fixture."
    }
  }
  Set-StateProperty $State.profiles $Key $UserId
  Save-State $State
}

function Ensure-Group {
  param($State, [string]$Key, [string]$Name, [string]$Gender, $SecondarySupervisorId)
  $entry = $State.groups.$Key
  $group = $null
  if ($null -ne $entry) {
    $response = Invoke-LocalRest -Method GET -Path "groups?id=eq.$($entry.id)&select=id,name,gender,secondary_supervisor_id" -Body $null
    Assert-Status "Read group '$Name'" $response @(200)
    $group = @((ConvertFrom-Json $response.Body)) | Select-Object -First 1
  }
  if ($null -eq $group) {
    $encodedName = [Uri]::EscapeDataString($Name)
    $existingResponse = Invoke-LocalRest -Method GET -Path "groups?name=eq.$encodedName&select=id,name,gender,secondary_supervisor_id" -Body $null
    Assert-Status "Check unowned group '$Name'" $existingResponse @(200)
    $existingByName = @((ConvertFrom-Json $existingResponse.Body))
    if ($existingByName.Count -gt 0) {
      throw "Refusing to use existing group '$Name' without a matching fixture manifest entry."
    }
    $body = @{
      name = $Name
      gender = $Gender
      secondary_supervisor_id = $SecondarySupervisorId
    }
    $response = Invoke-LocalRest -Method POST -Path 'groups' -Body $body
    Assert-Status "Create group '$Name'" $response @(201)
    $group = @((ConvertFrom-Json $response.Body)) | Select-Object -First 1
  }
  if ($group.name -ne $Name -or $group.gender -ne $Gender -or $group.secondary_supervisor_id -ne $SecondarySupervisorId) {
    throw "Refusing to use group '$Name': existing ownership fields do not match this fixture."
  }
  Set-StateProperty $State.groups $Key ([pscustomobject]@{ id = $group.id; name = $Name })
  Save-State $State
  return $group.id
}

function Ensure-InstructorAssignment($State, [string]$Key, [string]$GroupId, [string]$InstructorId) {
  $path = "group_instructors?group_id=eq.$GroupId&instructor_id=eq.$InstructorId&select=group_id,instructor_id,role_type"
  $response = Invoke-LocalRest -Method GET -Path $path -Body $null
  Assert-Status 'Read instructor assignment' $response @(200)
  $rows = @((ConvertFrom-Json $response.Body))
  $created = $false
  if ($rows.Count -eq 0) {
    $response = Invoke-LocalRest -Method POST -Path 'group_instructors' -Body @{
      group_id = $GroupId
      instructor_id = $InstructorId
      role_type = 'primary'
    }
    Assert-Status 'Create instructor assignment' $response @(201)
    $created = $true
  } elseif ($rows[0].role_type -ne 'primary') {
    throw 'Refusing to modify an existing instructor assignment with a different role_type.'
  }
  Set-StateProperty $State.assignments $Key ([pscustomobject]@{
    group_id = $GroupId
    instructor_id = $InstructorId
    role_type = 'primary'
    created = $created
  })
  Save-State $State
}

function Sign-In([string]$Email, [string]$Password) {
  $headers = @{ apikey = $publishableKey }
  $body = Convert-JsonBody @{ email = $Email; password = $Password }
  $response = Invoke-LocalRequest -Method POST -Url "$baseUrl/auth/v1/token?grant_type=password" -Headers $headers -Body $body
  Assert-Status "Sign in local user '$Email'" $response @(200)
  return (ConvertFrom-Json $response.Body).access_token
}

function Invoke-AdminOnlyRecovery {
  $expectedId = '6650351c-2713-480f-a661-8ab6bc842704'
  $expectedEmail = 'storage.security.admin@rawdat.local'
  $expectedUsername = 'storage_security_admin'

  $state = Load-State
  if ($null -eq $state -or $null -eq $state.users -or $null -eq $state.users.admin) {
    throw 'Admin-only recovery requires an existing storage fixture state entry for the admin account.'
  }
  if ($state.users.admin.id -ne $expectedId) {
    throw 'Admin-only recovery refused: the state file admin UUID does not match the expected fixture UUID.'
  }

  $authResponse = Invoke-AdminAuth -Method GET -Path "admin/users/$expectedId" -Body $null
  Assert-Status 'Read Storage Security Admin Auth user' $authResponse @(200)
  $authUser = ConvertFrom-Json $authResponse.Body
  if ($authUser.id -ne $expectedId -or $authUser.email -ne $expectedEmail) {
    throw 'Admin-only recovery refused: the Auth user identity does not match the expected fixture account.'
  }

  $profilePath = "profiles?id=eq.$expectedId&select=id,username,role,is_active"
  $profileResponse = Invoke-LocalRest -Method GET -Path $profilePath -Body $null
  Assert-Status 'Read Storage Security Admin profile' $profileResponse @(200)
  $profiles = @((ConvertFrom-Json $profileResponse.Body))
  if ($profiles.Count -ne 1) {
    throw 'Admin-only recovery refused: exactly one matching Admin profile is required.'
  }
  $profile = $profiles[0]
  if ($profile.id -ne $expectedId -or
      $profile.username -ne $expectedUsername -or
      $profile.role -ne 'admin' -or
      $profile.is_active -ne $true) {
    throw 'Admin-only recovery refused: the Admin profile does not match the expected active fixture identity.'
  }

  $password = New-RandomPassword
  $updateBody = @{
    password = $password
    email_confirm = $true
  }
  $updateResponse = Invoke-AdminAuth -Method PUT -Path "admin/users/$expectedId" -Body $updateBody
  Assert-Status 'Reset Storage Security Admin password' $updateResponse @(200)

  $token = Sign-In $expectedEmail $password
  if ([string]::IsNullOrWhiteSpace($token)) {
    throw 'Admin-only recovery failed: local Admin sign-in returned an empty access token.'
  }

  $userResponse = Invoke-LocalRequest -Method GET -Url "$baseUrl/auth/v1/user" -Headers (New-PublishableHeaders -userJwt $token)
  Assert-Status 'Verify Storage Security Admin sign-in' $userResponse @(200)
  $verifiedUser = ConvertFrom-Json $userResponse.Body
  if ($verifiedUser.id -ne $expectedId -or $verifiedUser.email -ne $expectedEmail) {
    throw 'Admin-only recovery failed: the signed-in user does not match the expected Admin account.'
  }

  $env:SUPABASE_STORAGE_ADMIN_TOKEN = $token
  Write-Host 'Admin-only Storage Security recovery completed.' -ForegroundColor Green
  Write-Host 'The Admin JWT was stored only in the current PowerShell process.' -ForegroundColor Cyan
}

if ($AdminOnly) {
  try {
    Invoke-AdminOnlyRecovery
  } catch {
    Write-Host "Admin-only recovery failed: $($_.Exception.Message)" -ForegroundColor Red
    throw
  }
  return
}

try {
  $health = Invoke-LocalRequest -Method GET -Url "$baseUrl/auth/v1/settings" -Headers @{ apikey = $publishableKey }
  Assert-Status 'Check Supabase Local Auth' $health @(200)

  $state = Load-State
  if ($null -eq $state) {
    $state = [pscustomobject]@{
      version = 1
      marker = $marker
      users = [pscustomobject]@{}
      profiles = [pscustomobject]@{}
      groups = [pscustomobject]@{}
      assignments = [pscustomobject]@{}
      run_id = [Guid]::NewGuid().ToString('N')
    }
  } elseif ($state.marker -ne $marker) {
    throw 'The fixture state file has an unexpected marker; refusing to use it.'
  } elseif ([string]::IsNullOrWhiteSpace($state.run_id)) {
    throw 'The fixture state file has no run_id; refusing to modify legacy fixtures.'
  }

  $runSuffix = $state.run_id
  $adminAuth = Ensure-AuthUser $state 'admin' "storage.security.admin.$runSuffix@rawdat.local" "storage_security_admin_$runSuffix"
  $mainAuth = Ensure-AuthUser $state 'main' "storage.security.main.$runSuffix@rawdat.local" "storage_security_main_$runSuffix"
  $secondaryAuth = Ensure-AuthUser $state 'secondary' "storage.security.secondary.$runSuffix@rawdat.local" "storage_security_secondary_$runSuffix"
  $instructorAuth = Ensure-AuthUser $state 'instructor' "storage.security.instructor.$runSuffix@rawdat.local" "storage_security_instructor_$runSuffix"
  $inactiveAuth = Ensure-AuthUser $state 'inactive' "storage.security.inactive.$runSuffix@rawdat.local" "storage_security_inactive_$runSuffix"
  $adminId = $adminAuth.Id
  $mainId = $mainAuth.Id
  $secondaryId = $secondaryAuth.Id
  $instructorId = $instructorAuth.Id
  $inactiveId = $inactiveAuth.Id

  Ensure-Profile $state 'admin' $adminId "storage_security_admin_$runSuffix" 'Storage Security Admin' 'admin'
  Ensure-Profile $state 'main' $mainId "storage_security_main_$runSuffix" 'Storage Security Main Supervisor' 'main_supervisor'
  Ensure-Profile $state 'secondary' $secondaryId "storage_security_secondary_$runSuffix" 'Storage Security Secondary Supervisor' 'secondary_supervisor'
  Ensure-Profile $state 'instructor' $instructorId "storage_security_instructor_$runSuffix" 'Storage Security Instructor' 'instructor'
  Ensure-InactiveProfile $state 'inactive' $inactiveId "storage_security_inactive_$runSuffix" 'Storage Security Inactive' 'admin'

  $ownGroupId = Ensure-Group $state 'own' "__storage_security_owned_group__$runSuffix" 'male' $secondaryId
  $otherGroupId = Ensure-Group $state 'other' "__storage_security_other_group__$runSuffix" 'male' $null
  Ensure-InstructorAssignment -State $state -Key 'instructor_own_group' -GroupId $ownGroupId -InstructorId $instructorId

  $env:SUPABASE_LOCAL_URL = $baseUrl
  $env:SUPABASE_LOCAL_PUBLISHABLE_KEY = $publishableKey
  $env:SUPABASE_LOCAL_SECRET_KEY = $secretKey
  $env:SUPABASE_STORAGE_ADMIN_TOKEN = Sign-In $adminAuth.Email $adminAuth.Password
  $env:SUPABASE_STORAGE_MAIN_TOKEN = Sign-In $mainAuth.Email $mainAuth.Password
  $env:SUPABASE_STORAGE_SECONDARY_TOKEN = Sign-In $secondaryAuth.Email $secondaryAuth.Password
  $env:SUPABASE_STORAGE_INSTRUCTOR_TOKEN = Sign-In $instructorAuth.Email $instructorAuth.Password
  $env:SUPABASE_STORAGE_INACTIVE_TOKEN = Sign-In $inactiveAuth.Email $inactiveAuth.Password
  $env:SUPABASE_STORAGE_OWN_GROUP_ID = $ownGroupId
  $env:SUPABASE_STORAGE_OTHER_GROUP_ID = $otherGroupId

  Write-Host 'Local storage fixture preparation completed.' -ForegroundColor Green
  Write-Host 'Tokens were stored only in the current PowerShell process.' -ForegroundColor Cyan
  Write-Host "State file: $statePath" -ForegroundColor Cyan
} catch {
  Write-Host "Fixture preparation failed: $($_.Exception.Message)" -ForegroundColor Red
  Write-Host 'Resources created or confirmed before failure are recorded in the state file when available.' -ForegroundColor Yellow
  throw
}
