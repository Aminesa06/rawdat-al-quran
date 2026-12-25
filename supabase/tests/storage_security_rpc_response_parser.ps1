Set-StrictMode -Version Latest

function Get-RpcJsonArrayElementCount {
  [CmdletBinding()]
  param(
    [Parameter(Mandatory = $true)]
    [AllowEmptyString()]
    [string]$Json
  )

  $document = $null
  try {
    try {
      $document = [System.Text.Json.JsonDocument]::Parse($Json)
    } catch {
      throw "RPC response is not valid JSON: $($_.Exception.Message)"
    }

    if ($document.RootElement.ValueKind -ne [System.Text.Json.JsonValueKind]::Array) {
      throw "RPC response JSON root must be an array; received $($document.RootElement.ValueKind)."
    }

    return $document.RootElement.GetArrayLength()
  } finally {
    if ($null -ne $document) {
      $document.Dispose()
    }
  }
}
