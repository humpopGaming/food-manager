<#
.SYNOPSIS
  Reports how well Categorisation is doing, from the quality data of one environment (spec 033).
  Read-only.

.EXAMPLE
  ./deploy/monitoring/categorisation-report.ps1 -Env dev -Days 30 -OutFile $env:TEMP\cat-report.json -CsvOut $env:TEMP\cat-names.csv

.NOTES
  dev/prod: `aws dynamodb query`, one per day and kind (needs dynamodb:Query only).
  local: the Development-only export of an API running on this machine.
  How to read it: docs/CATEGORISATION-IMPROVEMENT.md.
#>
param(
  [ValidateSet('local', 'dev', 'prod')][string]$Env = 'dev',
  [ValidateRange(1, 366)][int]$Days = 30,
  [string]$ApiBaseUrl = 'https://localhost:5001',
  [Parameter(Mandatory)][string]$OutFile,
  [string]$CsvOut,
  [string]$Region = 'eu-west-1',
  # The AWS CLI to run (a test stands in for it).
  [string]$AwsCommand = 'aws'
)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $PSScriptRoot 'CategorisationReport.psm1') -Force

$today = [DateTime]::UtcNow.Date
$dayList = @(for ($back = $Days - 1; $back -ge 0; $back--) { $today.AddDays(-$back).ToString('yyyy-MM-dd') })

function Read-Local {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  $url = "$($ApiBaseUrl.TrimEnd('/'))/dev/categorisation/export?days=$Days"
  try {
    $response = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 60
  }
  catch {
    throw "Could not read $url. Is the API running on this machine in Development? $($_.Exception.Message)"
  }
  # Decoded here: Windows PowerShell guesses the wrong encoding for non-ASCII names.
  [Text.Encoding]::UTF8.GetString($response.RawContentStream.ToArray()) | ConvertFrom-Json
}

# One AWS CLI process per day and kind, several at a time: one after another, 90 days take minutes.
function Read-Aws {
  $table = "ddb-foodmgr-catquality-$Env-euw1"
  $work = Join-Path ([IO.Path]::GetTempPath()) "catquality-report-$PID"
  New-Item -ItemType Directory -Force $work | Out-Null
  $env:PYTHONUTF8 = '1'
  $env:AWS_CLI_OUTPUT_ENCODING = 'UTF-8'
  try {
    $queries = foreach ($day in $dayList) {
      foreach ($kind in 'OUTCOME', 'NAME') {
        $base = Join-Path $work "$kind-$day"
        # A file, because Windows PowerShell 5.1 strips the quotes from JSON arguments.
        [IO.File]::WriteAllText("$base.values", "{`":pk`":{`"S`":`"$kind#$day`"}}")
        @{ kind = $kind; day = $day; base = $base }
      }
    }
    $running = New-Object System.Collections.Generic.List[object]
    $finish = {
      param($q)
      $q.process.WaitForExit()
      if ($q.process.ExitCode -ne 0) {
        throw "Could not read $table ($($q.kind) $($q.day)). Check your AWS credentials. $(Get-Content "$($q.base).err" -Raw)"
      }
    }
    foreach ($q in $queries) {
      while ($running.Count -ge 8) { & $finish $running[0]; $running.RemoveAt(0) }
      $values = 'file://' + "$($q.base).values".Replace('\', '/')
      $arguments = @('dynamodb', 'query', '--table-name', $table, '--key-condition-expression', '"PK = :pk"',
        '--expression-attribute-values', "`"$values`"", '--region', $Region, '--output', 'json')
      $q.process = Start-Process -FilePath $AwsCommand -ArgumentList $arguments -NoNewWindow -PassThru `
        -RedirectStandardOutput "$($q.base).json" -RedirectStandardError "$($q.base).err"
      [void]$q.process.Handle  # without this, Windows PowerShell loses the exit code
      $running.Add($q)
    }
    foreach ($q in $running) { & $finish $q }

    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $outcomes = New-Object System.Collections.Generic.List[object]
    $names = New-Object System.Collections.Generic.List[object]
    foreach ($q in $queries) {
      $page = [IO.File]::ReadAllText("$($q.base).json", [Text.Encoding]::UTF8) | ConvertFrom-Json
      foreach ($item in @($page.Items)) {
        # Expired rows can outlive their time until DynamoDB sweeps them.
        if (-not $item -or [long]$item.ExpiresAtEpoch.N -le $now) { continue }
        $data = $item.Data.S | ConvertFrom-Json
        if ($q.kind -eq 'OUTCOME') { $outcomes.Add($data); continue }
        $data | Add-Member -NotePropertyName senderHash -NotePropertyValue $item.SenderHash.S
        $data | Add-Member -NotePropertyName day -NotePropertyValue $q.day
        $names.Add($data)
      }
    }
    [pscustomobject]@{ outcomes = $outcomes.ToArray(); sharedNames = $names.ToArray() }
  }
  finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
  }
}

function Write-Section($title, $rows) {
  Write-Host "`n$title" -ForegroundColor Cyan
  if (@($rows).Count -eq 0) { Write-Host '  (none)'; return }
  Write-Host (@($rows) | Format-Table -AutoSize -Wrap | Out-String).TrimEnd()
}

try {
  $source = if ($Env -eq 'local') { Read-Local } else { Read-Aws }
  $report = Get-CategorisationReport -Outcomes @($source.outcomes) -SharedNames @($source.sharedNames) `
    -Environment $Env -From $dayList[0] -To $dayList[-1]

  Set-Content -Path $OutFile -Value ($report | ConvertTo-Json -Depth 5) -Encoding UTF8
  if ($CsvOut) { Export-SharedNamesCsv -Rows $report.sharedNames -Path $CsvOut }

  Write-Host "Categorisation quality, $Env, $($report.from) to $($report.to)"
  Write-Section 'Totals' $report.totals
  Write-Section 'By confidence' $report.byConfidence
  Write-Section 'Wrong suggestions by source' $report.wrongBySource
  Write-Section 'Corrected away from' $report.correctedAwayFrom
  Write-Section 'Corrected to' $report.correctedTo
  Write-Section 'Not sure, nearest Category' $report.notSureNearest
  Write-Section 'Not sure, then filed under' $report.notSureFiledTo
  Write-Section 'By model and seed version' $report.byVersion
  Write-Section 'Shared names (senderDays = one sender on one day)' $report.sharedNames
  Write-Host "`nWrote $OutFile$(if ($CsvOut) { " and $CsvOut" })"
  exit 0
}
catch {
  Write-Host "Report failed: $($_.Exception.Message)" -ForegroundColor Red
  exit 1
}
