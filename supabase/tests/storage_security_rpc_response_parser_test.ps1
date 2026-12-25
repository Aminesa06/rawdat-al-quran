[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$parserPath = Join-Path $PSScriptRoot 'storage_security_rpc_response_parser.ps1'
if (-not (Test-Path -LiteralPath $parserPath -PathType Leaf)) {
  throw "Missing RPC response parser: $parserPath"
}
. $parserPath

function Assert-Equal {
  param(
    [Parameter(Mandatory = $true)]$Expected,
    [Parameter(Mandatory = $true)]$Actual,
    [Parameter(Mandatory = $true)][string]$Name
  )
  if ($Expected -ne $Actual) {
    throw "${Name}: expected '$Expected', got '$Actual'."
  }
}

Assert-Equal -Name 'Empty array count' -Expected 0 -Actual (Get-RpcJsonArrayElementCount -Json '[]')
Assert-Equal -Name 'Single candidate count' -Expected 1 -Actual (Get-RpcJsonArrayElementCount -Json '[{"object_name":"x","object_version":"v"}]')

try {
  [void](Get-RpcJsonArrayElementCount -Json '{"object_name":"x"}')
  throw 'JSON object was accepted instead of being rejected.'
} catch {
  if ($_.Exception.Message -notmatch 'root must be an array') { throw }
}

try {
  [void](Get-RpcJsonArrayElementCount -Json '{not-json')
  throw 'Invalid JSON was accepted instead of being rejected.'
} catch {
  if ($_.Exception.Message -notmatch 'not valid JSON') { throw }
}

Write-Host 'PASS: RPC response parser tests (array, object rejection, invalid JSON rejection).' -ForegroundColor Green
