function Assert-LocalMigrationListOutput {
  [CmdletBinding()]
  param(
    [AllowNull()][string]$Stdout,
    [AllowNull()][string]$Stderr,
    [int]$ExitCode = 0,
    [int]$FirstMigration = 1,
    [int]$LastMigration = 25
  )

  if ($ExitCode -ne 0) { throw "Cannot validate migration history: supabase migration list exited with code $ExitCode." }
  $stdoutText = if ($null -eq $Stdout) { '' } else { $Stdout }
  $stderrText = if ($null -eq $Stderr) { '' } else { $Stderr }
  $expectedTarget = 'local stack (127.0.0.1:54322)'
  $stderrTargetMatches = [regex]::Matches($stderrText, '(?im)^\s*Target:\s*(.*?)\s*$')
  $stderrTargetValues = @($stderrTargetMatches | ForEach-Object { $_.Groups[1].Value.Trim() })
  if ($stderrTargetValues.Count -gt 1 -or ($stderrTargetValues.Count -eq 1 -and $stderrTargetValues[0] -ne $expectedTarget)) {
    throw 'Refusing to run: migration-list Target in stderr is not the exact local stack 127.0.0.1:54322.'
  }

  $rows = @()
  $trimmedStdout = $stdoutText.Trim()
  if ($trimmedStdout.StartsWith('{')) {
    try { $json = $trimmedStdout | ConvertFrom-Json -ErrorAction Stop }
    catch { throw 'Cannot validate migration history: stdout JSON is malformed.' }
    if ($null -eq $json.migrations -or $null -eq $json.target) { throw 'Cannot validate migration history: JSON output lacks migrations or target.' }
    if ([string]$json.target.kind -ne 'local' -or [string]$json.target.host -ne '127.0.0.1' -or [int]$json.target.port -ne 54322) {
      throw 'Refusing to run: JSON migration-list target is not the exact local stack 127.0.0.1:54322.'
    }
    foreach ($migration in @($json.migrations)) {
      if ($null -eq $migration.local -or $null -eq $migration.remote -or $null -eq $migration.time) { throw 'Cannot validate migration history: JSON migration record is incomplete.' }
      $local = ([string]$migration.local).Trim().Trim('`')
      $localDb = ([string]$migration.remote).Trim().Trim('`')
      $time = ([string]$migration.time).Trim().Trim('`')
      if ($local -notmatch '^\d{4}$' -or $localDb -notmatch '^\d{4}$' -or $time -notmatch '^\d{4}$') { throw 'Cannot validate migration history: JSON migration record contains an invalid version.' }
      $rows += [pscustomobject]@{ Local = $local; LocalDb = $localDb; Time = $time }
    }
  } else {
    $targetMatches = [regex]::Matches("$stdoutText`n$stderrText", '(?im)^\s*Target:\s*(.*?)\s*$')
    if ($targetMatches.Count -eq 0) { throw 'Cannot prove Local target: migration-list output has no recognizable Target line.' }
    $targetValues = @($targetMatches | ForEach-Object { $_.Groups[1].Value.Trim() })
    if ($targetValues.Count -ne 1 -or $targetValues[0] -ne $expectedTarget) { throw 'Refusing to run: migration-list Target is not the exact local stack 127.0.0.1:54322.' }
    $headerPattern = '(?m)^\s*Local\s*\|\s*Local DB\s*\|\s*Time \(UTC\)\s*$'
    if ([regex]::Matches($stdoutText, $headerPattern).Count -ne 1) { throw 'Cannot validate migration history: expected exactly one "Local | Local DB | Time (UTC)" table header in stdout.' }
    $lines = $stdoutText -split "`r?`n"
    $headerIndex = -1
    for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^\s*Local\s*\|\s*Local DB\s*\|\s*Time \(UTC\)\s*$') { $headerIndex = $i; break } }
    if ($headerIndex -lt 0) { throw 'Cannot validate migration history: table header was not found.' }
    for ($i = $headerIndex + 1; $i -lt $lines.Count; $i++) {
      $line = $lines[$i]
      if ([string]::IsNullOrWhiteSpace($line) -or $line -notmatch '\|') { continue }
      $parts = @($line -split '\|')
      if ($parts.Count -ne 3) { throw "Cannot validate migration history: malformed table row at stdout line $($i + 1)." }
      $values = @($parts | ForEach-Object { $_.Trim().Trim('`').Trim() })
      if (($values | Where-Object { $_ -notmatch '^[\-─━]{3,}$' }).Count -eq 0) { continue }
      if ($values -contains '' -or $values[0] -notmatch '^\d{4}$' -or $values[1] -notmatch '^\d{4}$' -or $values[2] -notmatch '^\d{4}$') { throw "Cannot validate migration history: unparseable table row at stdout line $($i + 1)." }
      $rows += [pscustomobject]@{ Local = $values[0]; LocalDb = $values[1]; Time = $values[2] }
    }
  }

  if ($rows.Count -eq 0) { throw 'Cannot validate migration history: migration output has no parseable rows.' }
  if (@($rows | Group-Object Local | Where-Object Count -gt 1).Count -gt 0 -or @($rows | Group-Object LocalDb | Where-Object Count -gt 1).Count -gt 0) { throw 'Cannot validate migration history: duplicate migration row detected.' }
  foreach ($row in $rows) { if ($row.Local -ne $row.LocalDb) { throw "Cannot validate migration history: Local and Local DB differ for migration $($row.Local)." } }
  $required = @($FirstMigration..$LastMigration | ForEach-Object { '{0:D4}' -f $_ })
  $localVersions = @($rows | Select-Object -ExpandProperty Local)
  $dbVersions = @($rows | Select-Object -ExpandProperty LocalDb)
  $missingLocal = @($required | Where-Object { $localVersions -notcontains $_ })
  $missingDb = @($required | Where-Object { $dbVersions -notcontains $_ })
  if ($missingLocal.Count -gt 0) { throw "Refusing to run: migration history is missing required Local file version(s): $($missingLocal -join ', ')." }
  if ($missingDb.Count -gt 0) { throw "Refusing to run: migration history is missing required Local DB version(s): $($missingDb -join ', ')." }
  [pscustomobject]@{ Target = $expectedTarget; RowCount = $rows.Count; FirstMigration = '{0:D4}' -f $FirstMigration; LastMigration = '{0:D4}' -f $LastMigration }
}
