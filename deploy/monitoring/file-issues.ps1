<#
.SYNOPSIS
  Turns a scan-errors.ps1 report into GitHub issues, one per new error signature. Never fixes
  anything and never approves anything: a filed issue waits for /bug-triage, then for the
  maintainer to swap `factory:bug-triaged` for `factory:bug-approved` by hand.

.DESCRIPTION
  - Dedupes on the `<!-- error-signature: <id> -->` marker across ALL issues carrying the
    `auto-detected` label (open or closed).
  - Open issue already exists  -> adds a short "seen again" comment (once per run).
  - Only a closed issue exists -> files nothing; lists it as "seen again after close" in the
    output so a person/agent can judge whether it is a regression or an old app version.
  - Signature ids listed in error-scan-ignore.txt are skipped (known noise).
  - At most -MaxNew new issues per run, so a bad night cannot flood the tracker.
#>
param(
  [Parameter(Mandatory)][string]$Report,
  [int]$MaxNew = 5,
  [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'ErrorScan.psm1') -Force

$r = Get-Content $Report -Raw | ConvertFrom-Json
$ignoreFile = Join-Path $PSScriptRoot 'error-scan-ignore.txt'
$ignored = @()
if (Test-Path $ignoreFile) {
  $ignored = Get-Content $ignoreFile | ForEach-Object { ($_ -split '#')[0].Trim() } | Where-Object { $_ }
}

$label = 'auto-detected'
if (-not $DryRun) {
  # --force makes this succeed when the label already exists. Under Windows PowerShell 5.1 any
  # stderr from a native command is fatal while ErrorActionPreference is Stop, so relax it here:
  # a failed label create is not a reason to stop filing (gh issue create reports a missing label).
  $prevPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  & gh label create $label --force --description 'Filed by the automated error-log scan' --color 'c2e0c6' 2>&1 | Out-Null
  $ErrorActionPreference = $prevPref
}

$existing = @()
$json = & gh issue list --label $label --state all --limit 300 --json 'number,state,body,closedAt'
if ($LASTEXITCODE -ne 0) { throw 'gh issue list failed (not logged in?)' }
$existing = @(ConvertFrom-IssueListJson -Json $json)
Write-Host "Checked $($existing.Count) existing '$label' issue(s) for matching signatures."

function Find-Existing([string]$id) { Find-IssueBySignature -Issues $existing -Id $id }

# Normalise both kinds of finding into one list.
$items = @()
foreach ($c in @($r.capacity)) {
  $items += [pscustomobject]@{ Id = $c.Id; Title = $c.Title; Count = 0; Kind = 'capacity'; Raw = $c }
}
foreach ($g in @($r.groups)) {
  $items += [pscustomobject]@{ Id = $g.Id; Title = $g.Title; Count = $g.Count; Kind = 'group'; Raw = $g }
}

# 503/429-style client reports during a throttling window are symptoms of the capacity finding,
# not separate bugs: fold them into that one issue instead of filing one issue per symptom.
$throttled = @($r.capacity | Where-Object { $_.Id -eq 'capacity-lambda-throttles' }).Count -gt 0
$folded = @()
if ($throttled) { $folded = @($r.groups | Where-Object { $_.Hint }) }
$foldedIds = @($folded | ForEach-Object { $_.Id })

$filed = 0; $seen = @(); $reopenCandidates = @(); $skipped = @()
foreach ($it in $items) {
  if ($ignored -contains $it.Id) { continue }
  if ($it.Kind -eq 'group' -and $foldedIds -contains $it.Id) { continue }
  $hits = @(Find-Existing $it.Id)
  # Oldest first: the original (usually the triaged one) gets the "seen again" comment.
  $open = @($hits | Where-Object { $_.state -eq 'OPEN' } | Sort-Object { [int]$_.number })

  if ($open.Count -gt 0) {
    $n = $open[0].number
    $msg = if ($it.Kind -eq 'group') { "Seen again: $($it.Count) time(s) in the last $($r.hours) h on $($r.env)." } else { "Seen again on $($r.env) in the last $($r.hours) h." }
    if (-not $DryRun) { & gh issue comment $n --body $msg | Out-Null }
    $seen += "#$n ($($it.Id))"
    continue
  }
  if ($hits.Count -gt 0) {
    $reopenCandidates += "#$($hits[0].number) ($($it.Id), $($it.Title))"
    continue
  }
  if ($filed -ge $MaxNew) { $skipped += "$($it.Id) $($it.Title)"; continue }

  $body = if ($it.Kind -eq 'group') {
    # Rehydrate AppVersions: the report stores them as AppVersionList.
    $g = $it.Raw
    $g | Add-Member -NotePropertyName AppVersions -NotePropertyValue @($g.AppVersionList) -Force
    Format-IssueBody -Group $g -Env $r.env -Hours $r.hours
  }
  else {
    $b = Format-CapacityIssueBody -Finding $it.Raw -Env $r.env -Hours $r.hours
    if ($folded.Count) {
      $b += "`n`nClient errors that are symptoms of this (not filed separately):`n" +
        (($folded | ForEach-Object { "- ``$($_.Title)`` x$($_.Count) ($($_.Message))" }) -join "`n")
    }
    $b
  }

  $title = "[auto] $($it.Title)"
  if ($DryRun) { Write-Host "DRY RUN would file: $title [$($it.Id)]"; $filed++; continue }

  $tmp = New-TemporaryFile
  try {
    # UTF-8 without a byte-order mark (Set-Content -Encoding UTF8 adds one on 5.1).
    [System.IO.File]::WriteAllText($tmp.FullName, $body, (New-Object System.Text.UTF8Encoding $false))
    $url = & gh issue create --title $title --body-file $tmp --label 'bug' --label $label
    Write-Host "Filed $url  [$($it.Id)]"
    $filed++
  }
  finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
}

Write-Host "Done: $filed new issue(s)$(if ($DryRun) { ' (dry run)' })."
if ($seen.Count) { Write-Host "Commented on open issues: $($seen -join ', ')" }
if ($reopenCandidates.Count) { Write-Host "SEEN AGAIN AFTER CLOSE (regression or old app version? decide): $($reopenCandidates -join '; ')" }
if ($skipped.Count) { Write-Host "Not filed (over -MaxNew $MaxNew): $($skipped -join '; ')" }
