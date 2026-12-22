# Pure logic for the error-log scan (no AWS or GitHub calls here, so it is unit-testable).
# scan-errors.ps1 fetches the logs/metrics and calls these; file-issues.ps1 turns the result into
# GitHub issues. Design + gate: .claude/skills/error-scan/SKILL.md.
#
# Privacy: events are reduced to type/context/stack/app-version. Device model, OS, raw messages
# and anything a user typed never leave this module (the app already sanitises payloads; this is
# the second layer).

Set-StrictMode -Version Latest

function ConvertFrom-LoggedEventMessage {
  <# Parses one CloudWatch message holding `logged-event origin=<client|server> {json}`. $null if it isn't one. #>
  param([Parameter(Mandatory)][string]$Message, [long]$Timestamp = 0)

  $m = [regex]::Match($Message, 'logged-event origin=(client|server) (\{.*\})', 'Singleline')
  if (-not $m.Success) { return $null }
  try { $json = $m.Groups[2].Value | ConvertFrom-Json } catch { return $null }
  if ($null -eq $json -or $null -eq $json.payload) { return $null }
  # Categorisation quality data (spec 033) is not an error, even if a line ever carried one.
  if ($json.type -eq 'categorisation-outcome') { return $null }
  $p = $json.payload

  function prop($o, $name) { if ($o -and ($o.PSObject.Properties.Name -contains $name)) { [string]$o.$name } else { '' } }

  $device = if ($p.PSObject.Properties.Name -contains 'device') { $p.device } else { $null }
  $errorType = prop $p 'errorType'
  if (-not $errorType) { $errorType = prop $p 'exceptionType' }

  [pscustomobject]@{
    Timestamp  = $Timestamp
    Origin     = $m.Groups[1].Value
    Type       = [string]$json.type
    ErrorType  = $errorType
    Context    = prop $p 'context'
    Message    = prop $p 'message'
    StackTrace = prop $p 'stackTrace'
    AppVersion = prop $device 'appVersion'
  }
}

function Get-NormalisedMessage {
  param([string]$Message)
  $t = $Message
  $t = [regex]::Replace($t, '\{[^{}]*\}', '{}')                       # JSON bodies
  $t = [regex]::Replace($t, '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}', '<guid>')
  $t = [regex]::Replace($t, '"[^"]*"', '"…"')                          # quoted user-ish strings
  $t = [regex]::Replace($t, '\b\d{4,}\b', '<n>')                       # long numeric ids (keeps 3-digit HTTP statuses)
  $t.Trim()
}

function Get-TopFrame {
  param([string]$StackTrace)
  $d = [regex]::Match($StackTrace, 'package:food_manager/[\w/\.]+\.dart')
  if ($d.Success) { return $d.Value }
  $n = [regex]::Match($StackTrace, 'at\s+([^\s(]+)\(')
  if ($n.Success) { return $n.Groups[1].Value }
  ''
}

function Get-HttpStatus {
  param([string]$Message)
  $m = [regex]::Match($Message, '\((\d{3})\)')
  if ($m.Success) { return [int]$m.Groups[1].Value }
  0
}

function Get-ErrorSignature {
  param([Parameter(Mandatory)]$Event)
  $norm = Get-NormalisedMessage $Event.Message
  $frame = Get-TopFrame $Event.StackTrace
  $key = "$($Event.Origin)|$($Event.Type)|$($Event.ErrorType)|$($Event.Context)|$norm|$frame"
  $sha = [System.Security.Cryptography.SHA1]::Create()
  $hash = ($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($key)) | ForEach-Object { $_.ToString('x2') }) -join ''
  [pscustomobject]@{ Id = $hash.Substring(0, 10); Key = $key; Message = $norm; Frame = $frame }
}

function Group-ErrorEvents {
  param([Parameter(Mandatory)][AllowEmptyCollection()][object[]]$Events)

  $groups = @{}
  foreach ($e in $Events) {
    if ($null -eq $e) { continue }
    $sig = Get-ErrorSignature $e
    if (-not $groups.ContainsKey($sig.Id)) {
      $status = Get-HttpStatus $e.Message
      $hint = ''
      if ($status -in 429, 502, 503, 504) {
        $hint = "HTTP $status from the API: if these cluster in one minute, check Lambda throttles (account concurrency limit) before looking at code."
      }
      $where = if ($e.Context) { $e.Context } elseif ($sig.Frame) { $sig.Frame } else { $e.Type }
      $groups[$sig.Id] = [pscustomobject]@{
        Id          = $sig.Id
        Origin      = $e.Origin
        Type        = $e.Type
        ErrorType   = $e.ErrorType
        Context     = $e.Context
        Frame       = $sig.Frame
        Message     = $sig.Message
        Title       = "$($e.ErrorType) at $where".Trim()
        Count       = 0
        FirstSeen   = [long]::MaxValue
        LastSeen    = [long]0
        AppVersions = New-Object System.Collections.Generic.List[string]
        Sample      = if ($e.StackTrace.Length -gt 1200) { $e.StackTrace.Substring(0, 1200) } else { $e.StackTrace }
        Hint        = $hint
      }
    }
    $g = $groups[$sig.Id]
    $g.Count++
    if ($e.Timestamp -lt $g.FirstSeen) { $g.FirstSeen = $e.Timestamp }
    if ($e.Timestamp -gt $g.LastSeen) { $g.LastSeen = $e.Timestamp }
    if ($e.AppVersion -and -not $g.AppVersions.Contains($e.AppVersion)) { $g.AppVersions.Add($e.AppVersion) }
  }

  # Server errors first (page-worthy), then the noisiest.
  $groups.Values | Sort-Object @{ Expression = { if ($_.Origin -eq 'server') { 0 } else { 1 } } }, @{ Expression = 'Count'; Descending = $true }
}

function Get-CapacityFindings {
  <# $Metrics keys: 'api.Throttles', 'alexa.Throttles', 'apigw.5xx' (sums over the scan window). #>
  param([Parameter(Mandatory)][hashtable]$Metrics, [int]$ConcurrencyLimit = 0)

  $get = { param($k) if ($Metrics.ContainsKey($k)) { [double]$Metrics[$k] } else { 0 } }
  $throttles = (& $get 'api.Throttles') + (& $get 'alexa.Throttles')
  $fivexx = & $get 'apigw.5xx'
  $limitText = if ($ConcurrencyLimit -gt 0) { " The account's unreserved Lambda concurrency limit is $ConcurrencyLimit (the AWS default is 1000), shared by every function in the account, prod included." } else { '' }

  if ($throttles -gt 0) {
    [pscustomobject]@{
      Id     = 'capacity-lambda-throttles'
      Origin = 'infra'
      Title  = 'Lambda requests are being throttled (concurrency limit)'
      Detail = "Lambda reported $throttles throttled invocation(s) and API Gateway returned $fivexx 5xx in the window.$limitText Throttled requests reach the app as HTTP 503 `"Service Unavailable`"."
      Hint   = 'Fix is capacity, not code: raise the Lambda concurrent-executions quota (Service Quotas L-B99A9384). The app should also retry a 503 with backoff.'
    }
  }
  elseif ($fivexx -gt 0) {
    [pscustomobject]@{
      Id     = 'capacity-apigw-5xx-unexplained'
      Origin = 'infra'
      Title  = 'API Gateway returned 5xx with no Lambda throttling'
      Detail = "API Gateway returned $fivexx 5xx in the window and Lambda reported no throttles. Check the server errors above, Lambda init failures and timeouts."
      Hint   = ''
    }
  }
}

function ConvertTo-IsoTime {
  param([long]$EpochMs)
  [DateTimeOffset]::FromUnixTimeMilliseconds($EpochMs).UtcDateTime.ToString('yyyy-MM-dd HH:mm') + ' UTC'
}

function Format-IssueBody {
  param([Parameter(Mandatory)]$Group, [Parameter(Mandatory)][string]$Env, [int]$Hours = 24)
  @"
<!-- error-signature: $($Group.Id) -->
Found by the automated error-log scan (``/error-scan``), not reported by a person.

| | |
|---|---|
| Environment | $Env |
| Origin | $($Group.Origin) ($($Group.Type)) |
| Error | ``$($Group.ErrorType)`` |
| Where | ``$(if ($Group.Context) { $Group.Context } else { $Group.Frame })`` |
| Message (normalised) | ``$($Group.Message)`` |
| Seen | $($Group.Count) time(s) in the last $Hours h, first $(ConvertTo-IsoTime $Group.FirstSeen), last $(ConvertTo-IsoTime $Group.LastSeen) |
| App versions | $(if ($Group.AppVersions.Count) { $Group.AppVersions -join ', ' } else { 'n/a' }) |

$(if ($Group.Hint) { "**Note:** $($Group.Hint)`n" })
<details><summary>Sample stack</summary>

``````
$($Group.Sample)
``````
</details>

Next: ``/bug-triage`` investigates this, then the maintainer approves with ``factory:bug-approved``. Nothing is fixed automatically.
"@
}

function Format-CapacityIssueBody {
  param([Parameter(Mandatory)]$Finding, [Parameter(Mandatory)][string]$Env, [int]$Hours = 24)
  @"
<!-- error-signature: $($Finding.Id) -->
Found by the automated error-log scan (``/error-scan``), not reported by a person.

**Environment:** $Env, last $Hours h

$($Finding.Detail)

$(if ($Finding.Hint) { "**Note:** $($Finding.Hint)" })
"@
}

function ConvertFrom-IssueListJson {
  # Parses `gh issue list --json` output into one object per issue. Windows PowerShell 5.1's
  # ConvertFrom-Json emits a JSON array as a single object; piping it through ForEach-Object
  # unrolls it, so the result is the same on 5.1 and 7.
  param([AllowNull()][AllowEmptyString()][AllowEmptyCollection()][string[]]$Json)
  $text = ($Json -join "`n").Trim()
  if (-not $text) { return }
  $text | ConvertFrom-Json | ForEach-Object { $_ }
}

function Find-IssueBySignature {
  param([AllowNull()][object[]]$Issues, [Parameter(Mandatory)][string]$Id)
  $marker = "error-signature: $Id -->"
  @($Issues) | Where-Object { $_ -and $_.body -and ([string]$_.body).Contains($marker) }
}

Export-ModuleMember -Function ConvertFrom-IssueListJson, Find-IssueBySignature, ConvertFrom-LoggedEventMessage, Get-ErrorSignature, Group-ErrorEvents, Get-CapacityFindings, Format-IssueBody, Format-CapacityIssueBody
