[CmdletBinding()]
param(
  [string]$ObjectFile,
  [string]$PgFile
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ObjectFile)) {
  $ObjectFile = Join-Path $PSScriptRoot 'object.js'
}
if ([string]::IsNullOrWhiteSpace($PgFile)) {
  $PgFile = Join-Path $PSScriptRoot 'pg.js'
}

foreach ($file in @($ObjectFile, $PgFile)) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) {
    throw "Runtime file not found: $file"
  }
}

$object = Get-Content -LiteralPath $ObjectFile -Raw
$pg = Get-Content -LiteralPath $PgFile -Raw

function Assert-Contains([string]$Text, [string]$Needle, [string]$Message) {
  if ($Text.IndexOf($Needle, [StringComparison]::Ordinal) -lt 0) {
    throw $Message
  }
}

function Assert-NotContains([string]$Text, [string]$Needle, [string]$Message) {
  if ($Text.IndexOf($Needle, [StringComparison]::Ordinal) -ge 0) {
    throw $Message
  }
}

Assert-Contains $pg 'async authorizeReportDeleteCandidates(bucketId, objectNames, objectVersions)' 'Missing authorization method.'
Assert-Contains $pg 'public.authorize_report_delete_candidates($1, $2::text[], $3::text[])' 'Authorization SQL call is missing or changed.'
Assert-Contains $object 'this.bucketId === "reports" ? permissionDb.authorizeReportDeleteCandidates(' 'Single reports authorization branch is missing.'
Assert-Contains $object 'permissionDb.deleteObject(' 'Original non-reports single-delete path is missing.'
if ([regex]::Matches($object, 'permissionDb\.authorizeReportDeleteCandidates\(').Count -lt 3) {
  throw 'Expected single, plain-bulk, and versioned-bulk reports authorization branches.'
}
Assert-Contains $object 'permissionDb.deleteObjects(this.bucketId, existingPlainNames' 'Original non-reports bulk path is missing.'
Assert-Contains $object 'permissionDb.deleteObjectVersions(' 'Original non-reports versioned bulk path is missing.'
Assert-Contains $object 'superUserDb.deleteObject(' 'Actual single-object delete path is missing.'
Assert-Contains $object 'superUserDb.deleteObjects(' 'Actual bulk plain delete path is missing.'
Assert-Contains $object 'superUserDb.deleteObjectVersions(' 'Actual bulk versioned delete path is missing.'
Assert-Contains $pg 'RETURNING ${returningColumns}' 'Original RETURNING behavior is missing.'

foreach ($marker in @(
  'StorageDeleteDiagnostic',
  'readDeletePermissionDiagnostics',
  'serializeDeleteDiagnosticError',
  'isDeleteDiagnosticPath',
  'isDeleteDiagnosticTarget',
  'DELETE_DIAGNOSTIC_TARGET',
  'StorageDeleteDiagnosticNoDeleteBarrier'
)) {
  Assert-NotContains $object $marker "Diagnostic marker remains in object.js: $marker"
  Assert-NotContains $pg $marker "Diagnostic marker remains in pg.js: $marker"
}

if (Get-Command node -ErrorAction SilentlyContinue) {
  & node --check $ObjectFile
  if ($LASTEXITCODE -ne 0) { throw "node --check failed: $ObjectFile" }
  & node --check $PgFile
  if ($LASTEXITCODE -ne 0) { throw "node --check failed: $PgFile" }
} else {
  Write-Warning 'node was not found; static text checks passed, syntax checks were not run.'
}

Write-Host 'Storage runtime static verification passed.'
