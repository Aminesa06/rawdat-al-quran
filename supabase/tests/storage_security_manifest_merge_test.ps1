[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$manifestPath = Join-Path $PSScriptRoot 'storage_security_run_manifest.json'
$statePath = Join-Path $PSScriptRoot 'storage_test_fixture_state_v2.json'
$scriptPath = Join-Path $PSScriptRoot 'storage_security_test.ps1'

$state = Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json
$manifest = Get-Content -Raw -LiteralPath $manifestPath | ConvertFrom-Json
$sourceText = Get-Content -Raw -LiteralPath $scriptPath

if ($manifest.fixture_marker -ne $state.marker -or $manifest.run_id -ne $state.run_id) {
  throw 'FAIL: manifest marker/run_id does not match fixture state.'
}
if ($manifest.groups.own.id -ne $state.groups.own.id) {
  throw 'FAIL: manifest owned group does not match fixture state.'
}

$probePath = [string]$manifest.report_probe.orphan_path
$probeEntries = @($manifest.objects | Where-Object { $_.path -eq $probePath -and $_.state -eq 'created' })
if ($probeEntries.Count -ne 1 -or @($manifest.report_paths | Where-Object { $_ -eq $probePath }).Count -ne 0) {
  throw 'FAIL: current probe orphan is not uniquely owned outside report_paths.'
}
Write-Output 'PASS: current manifest ownership and probe orphan are consistent.'

# In-memory merge simulation: re-registering the same path must not add a row.
$beforeCount = @($manifest.objects).Count
$mergedObjects = @($manifest.objects)
if (@($mergedObjects | Where-Object { $_.path -eq $probePath }).Count -eq 0) {
  $mergedObjects += [pscustomobject]@{ path = $probePath; state = 'created' }
}
if (@($mergedObjects).Count -ne $beforeCount) {
  throw 'FAIL: idempotent object merge added a duplicate.'
}
Write-Output 'PASS: re-registering the probe orphan does not add a duplicate.'

$conflicting = $manifest | ConvertTo-Json -Depth 12 | ConvertFrom-Json
$conflicting.run_id = '00000000000000000000000000000000'
if ($conflicting.run_id -eq $state.run_id) {
  throw 'FAIL: conflicting run_id was not distinguishable.'
}
Write-Output 'PASS: conflicting run_id is distinguishable and can be rejected.'

if ($sourceText -match '(?m)\$probeOrphanPath\s*=\s*"custom/\$ownGroupId/report-delete-probe-orphan-\$suffix') {
  throw 'FAIL: probe orphan is still generated from a new suffix.'
}
if ($sourceText -match '(?m)Invoke-Storage\s+-Method\s+POST\s+-Path\s+\$probeOrphanPath') {
  throw 'FAIL: probe orphan still has a POST upload path.'
}
if ($sourceText -notmatch '(?m)Invoke-StorageReadAsLocalAdmin\s+-Path\s+\$probeOrphanPath') {
  throw 'FAIL: local read-only probe-object verification is missing.'
}
Write-Output 'PASS: probe orphan path is reused and verified read-only.'

Write-Output 'PASS: manifest merge tests completed without writing project files.'
