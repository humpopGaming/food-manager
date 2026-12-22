# Pester tests for ErrorScan.psm1 (Windows PowerShell 5.1 ships Pester 3.4; written to also pass on 5).
# Run: Invoke-Pester deploy/monitoring/ErrorScan.Tests.ps1   (./deploy/test-all.ps1 does this)

$modulePath = Join-Path $PSScriptRoot 'ErrorScan.psm1'

$clientLine = "fail: FoodManager.Api.Services.CloudWatchLogEventSink[0]`n`tlogged-event origin=client " +
  '{"event":"logged-event","type":"client-error","source":"client","payload":{"message":"RecipeApiException(503)",' +
  '"errorType":"RecipeApiException","stackTrace":"#0      HttpPlannerRepository._send (package:food_manager/services/planner_repository.dart:101)\n#1 x",' +
  '"handled":true,"context":"planner.load","device":{"model":"Pixel 8","osVersion":"Android 16","appVersion":"0.1.045+151"}}}'

$serverLine = 'fail: x' + "`n`t" + 'logged-event origin=server {"event":"logged-event","type":"server-error","source":"server","payload":' +
  '{"message":"Item 12345678 not found","exceptionType":"System.InvalidOperationException",' +
  '"stackTrace":"   at FoodManager.Api.Controllers.ListController.Get(String id) in C:\\src\\ListController.cs:line 42"}}'

Describe 'ConvertFrom-LoggedEventMessage' {
  BeforeEach { Import-Module $modulePath -Force }

  It 'parses a client event' {
    $e = ConvertFrom-LoggedEventMessage -Message $clientLine -Timestamp 1000
    $e.Origin | Should Be 'client'
    $e.Type | Should Be 'client-error'
    $e.ErrorType | Should Be 'RecipeApiException'
    $e.Context | Should Be 'planner.load'
    $e.AppVersion | Should Be '0.1.045+151'
  }

  It 'parses a server event using exceptionType' {
    $e = ConvertFrom-LoggedEventMessage -Message $serverLine -Timestamp 1000
    $e.Origin | Should Be 'server'
    $e.ErrorType | Should Be 'System.InvalidOperationException'
  }

  It 'returns nothing for a line that is not a logged event' {
    ConvertFrom-LoggedEventMessage -Message 'START RequestId: abc' -Timestamp 1 | Should BeNullOrEmpty
  }

  It 'never carries device model or OS into the event' {
    $e = ConvertFrom-LoggedEventMessage -Message $clientLine -Timestamp 1000
    ($e | ConvertTo-Json -Depth 5) | Should Not Match 'Pixel'
  }
}

Describe 'Get-ErrorSignature' {
  BeforeEach { Import-Module $modulePath -Force }

  It 'is stable across line-number, id and device differences' {
    $a = ConvertFrom-LoggedEventMessage -Message $clientLine -Timestamp 1
    $b = ConvertFrom-LoggedEventMessage -Message ($clientLine -replace 'dart:101', 'dart:117' -replace 'Pixel 8', 'Other') -Timestamp 2
    (Get-ErrorSignature $a).Id | Should Be (Get-ErrorSignature $b).Id
  }

  It 'differs when the context differs' {
    $a = ConvertFrom-LoggedEventMessage -Message $clientLine -Timestamp 1
    $b = ConvertFrom-LoggedEventMessage -Message ($clientLine -replace 'planner.load', 'my_recipes.refresh') -Timestamp 2
    (Get-ErrorSignature $a).Id | Should Not Be (Get-ErrorSignature $b).Id
  }

  It 'ignores numeric ids inside the message' {
    $a = ConvertFrom-LoggedEventMessage -Message $serverLine -Timestamp 1
    $b = ConvertFrom-LoggedEventMessage -Message ($serverLine -replace '12345678', '99999999') -Timestamp 2
    (Get-ErrorSignature $a).Id | Should Be (Get-ErrorSignature $b).Id
  }

  It 'keeps the HTTP status in the signature (503 and 500 are different problems)' {
    $a = ConvertFrom-LoggedEventMessage -Message $clientLine -Timestamp 1
    $b = ConvertFrom-LoggedEventMessage -Message ($clientLine -replace '\(503\)', '(500)') -Timestamp 2
    (Get-ErrorSignature $a).Id | Should Not Be (Get-ErrorSignature $b).Id
  }
}

Describe 'Group-ErrorEvents' {
  BeforeEach { Import-Module $modulePath -Force }

  It 'groups repeats, counts them and tracks first/last seen and versions' {
    $events = @(
      (ConvertFrom-LoggedEventMessage -Message $clientLine -Timestamp 3000),
      (ConvertFrom-LoggedEventMessage -Message $clientLine -Timestamp 1000),
      (ConvertFrom-LoggedEventMessage -Message $serverLine -Timestamp 2000)
    )
    $g = @(Group-ErrorEvents -Events $events)
    $g.Count | Should Be 2
    $client = $g | Where-Object { $_.Origin -eq 'client' }
    $client.Count | Should Be 2
    $client.FirstSeen | Should Be 1000
    $client.LastSeen | Should Be 3000
    ($client.AppVersions -contains '0.1.045+151') | Should Be $true
  }

  It 'orders server errors before client errors, then by count' {
    $events = @(
      (ConvertFrom-LoggedEventMessage -Message $clientLine -Timestamp 1),
      (ConvertFrom-LoggedEventMessage -Message $clientLine -Timestamp 2),
      (ConvertFrom-LoggedEventMessage -Message $serverLine -Timestamp 3)
    )
    (@(Group-ErrorEvents -Events $events))[0].Origin | Should Be 'server'
  }

  It 'returns nothing (and does not throw) for an empty event list' {
    @(Group-ErrorEvents -Events @()).Count | Should Be 0
  }

  It 'flags 503 groups as possible capacity problems' {
    $g = @(Group-ErrorEvents -Events @((ConvertFrom-LoggedEventMessage -Message $clientLine -Timestamp 1)))
    $g[0].Hint | Should Match 'throttl'
  }
}

Describe 'Get-CapacityFindings' {
  BeforeEach { Import-Module $modulePath -Force }

  It 'reports nothing when there are no throttles or 5xx' {
    @(Get-CapacityFindings -Metrics @{ 'api.Throttles' = 0; 'alexa.Throttles' = 0; 'apigw.5xx' = 0 }).Count | Should Be 0
  }

  It 'reports throttling with the account limit in the text' {
    $f = @(Get-CapacityFindings -Metrics @{ 'api.Throttles' = 21; 'alexa.Throttles' = 0; 'apigw.5xx' = 16 } -ConcurrencyLimit 10)
    $f.Count | Should Be 1
    $f[0].Id | Should Be 'capacity-lambda-throttles'
    $f[0].Detail | Should Match '10'
  }

  It 'reports 5xx that throttling does not explain' {
    $f = @(Get-CapacityFindings -Metrics @{ 'api.Throttles' = 0; 'alexa.Throttles' = 0; 'apigw.5xx' = 4 })
    $f[0].Id | Should Be 'capacity-apigw-5xx-unexplained'
  }
}

Describe 'Format-IssueBody' {
  BeforeEach { Import-Module $modulePath -Force }

  It 'embeds a dedupe marker with the signature id and the environment' {
    $g = @(Group-ErrorEvents -Events @((ConvertFrom-LoggedEventMessage -Message $serverLine -Timestamp 1)))[0]
    $body = Format-IssueBody -Group $g -Env 'dev' -Hours 24
    $body | Should Match ([regex]::Escape("<!-- error-signature: $($g.Id) -->"))
    $body | Should Match 'dev'
  }
}

Describe 'ConvertFrom-IssueListJson' {
  BeforeEach { Import-Module $modulePath -Force }

  # `gh issue list --json` prints the whole list as one JSON array. Windows PowerShell 5.1's
  # ConvertFrom-Json emits that array as ONE object, so @(...) gave a one-element list and the
  # signature lookup never matched (duplicates #134-#140, 2026-12-15).
  $ghJson = '[{"number":130,"state":"OPEN","body":"<!-- error-signature: 4da419318f -->\nx","closedAt":null},' +
            '{"number":121,"state":"CLOSED","body":"<!-- error-signature: 1111111111 -->\ny","closedAt":"2026-12-01T00:00:00Z"}]'

  It 'returns one item per issue' {
    $list = @(ConvertFrom-IssueListJson -Json $ghJson)
    $list.Count | Should Be 2
    $list[0].number | Should Be 130
  }

  It 'accepts gh output arriving as several lines' {
    $list = @(ConvertFrom-IssueListJson -Json @('[{"number":1,"state":"OPEN",', '"body":"b","closedAt":null}]'))
    $list.Count | Should Be 1
  }

  It 'returns nothing for empty output' {
    @(ConvertFrom-IssueListJson -Json '').Count | Should Be 0
    @(ConvertFrom-IssueListJson -Json '[]').Count | Should Be 0
  }

  It 'finds the issue carrying a signature marker' {
    $list = ConvertFrom-IssueListJson -Json $ghJson
    $hit = @(Find-IssueBySignature -Issues $list -Id '4da419318f')
    $hit.Count | Should Be 1
    $hit[0].number | Should Be 130
  }

  It 'finds a marker after a byte-order mark' {
    $list = ConvertFrom-IssueListJson -Json ('[{"number":5,"state":"OPEN","body":"' + [char]0xFEFF + '<!-- error-signature: abcdef1234 -->"}]')
    @(Find-IssueBySignature -Issues $list -Id 'abcdef1234').Count | Should Be 1
  }

  It 'finds nothing for an unknown signature' {
    $list = ConvertFrom-IssueListJson -Json $ghJson
    @(Find-IssueBySignature -Issues $list -Id 'ffffffffff').Count | Should Be 0
  }
}

Describe 'categorisation quality data (spec 033, D-3)' {
    # The API stores a categorisation-outcome in its own table and never writes it as a logged-event
    # (EventsControllerTests), so infra/monitoring.tf's metric filters need no change. Belt and
    # braces: if one ever reached the logs it must still not become a group, and so never an issue.
    It 'is never grouped as an error' {
        $line = 'logged-event origin=client {"id":"1","type":"categorisation-outcome","payload":{"outcome":"accepted"}}'
        ConvertFrom-LoggedEventMessage -Message $line | Should BeNullOrEmpty
    }
}
