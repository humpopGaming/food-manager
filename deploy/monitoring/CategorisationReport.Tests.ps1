# Pester tests for CategorisationReport.psm1 (works with Pester 3.4 and 5).
Import-Module (Join-Path $PSScriptRoot 'CategorisationReport.psm1') -Force

function New-Outcome($outcome, $source, $similarity, $from, $to, $model = 'aaaaaaaaaaaa') {
    $o = [ordered]@{ outcome = $outcome; source = $source; similarity = $similarity; suggestedKey = 'dairy'; modelSha = $model; seedSha = 'bbbbbbbbbbbb' }
    if ($from) { $o.fromKey = $from; $o.toKey = $to }
    [pscustomobject]$o
}
function New-Name($name, $sender, $day = '2026-03-01', $outcome = 'corrected', $from = 'dairy', $to = 'frozen') {
    $o = [ordered]@{ name = $name; outcome = $outcome; fromKey = $from; senderHash = $sender; day = $day }
    if ($to) { $o.toKey = $to }
    [pscustomobject]$o
}

$outcomes = @(
    (New-Outcome 'accepted' 'seed' 0.8),
    (New-Outcome 'accepted' 'seed' 0.6),
    (New-Outcome 'corrected' 'category_name' 0.4 'dairy' 'frozen' 'cccccccccccc'),
    (New-Outcome 'late_correction' 'seed' 0.8 'dairy' 'bakery'),
    (New-Outcome 'not_sure' 'seed' 0.2),
    (New-Outcome 'late_correction' 'seed' 0.2 'uncategorised' 'produce')
)

Describe 'Get-CategorisationReport' {
    $report = Get-CategorisationReport -Outcomes $outcomes -SharedNames @() -Environment 'local' -From '2026-03-01' -To '2026-03-30'

    It 'counts outcomes and the accepted rate' {
        $report.env | Should Be 'local'
        $report.from | Should Be '2026-03-01'
        $report.to | Should Be '2026-03-30'
        $report.totals.outcomes | Should Be 6
        $report.totals.accepted | Should Be 2
        $report.totals.corrected | Should Be 1
        $report.totals.notSure | Should Be 1
        $report.totals.lateCorrection | Should Be 2
        $report.totals.acceptedRate | Should Be 0.5
    }
    It 'shows a phone whose model did not load as its own unknown version' {
        $failed = New-Outcome 'not_sure' 'none' 0 $null $null 'unknown'
        $failed.seedSha = 'unknown'
        $r = Get-CategorisationReport -Outcomes @($failed) -SharedNames @() -Environment 'local' -From '2026-03-01' -To '2026-03-01'
        "$($r.byVersion[0].modelSha)/$($r.byVersion[0].seedSha)" | Should Be 'unknown/unknown'
        $r.wrongBySource.Count | Should Be 0
    }
    It 'splits by the app''s confidence buckets' {
        ($report.byConfidence | ForEach-Object { $_.bucket }) -join ',' | Should Be 'low,medium,high'
        $report.byConfidence[0].corrected | Should Be 1
        $report.byConfidence[0].notSure | Should Be 1
        $report.byConfidence[1].accepted | Should Be 1
        $report.byConfidence[2].accepted | Should Be 1
        $report.byConfidence[2].lateCorrection | Should Be 1
    }
    It 'attributes wrong suggestions to their source and Category keys' {
        ($report.wrongBySource | ForEach-Object { "$($_.source)=$($_.wrong)/$($_.share)" }) -join ',' | Should Be 'category_name=1/0.5,seed=1/0.5'
        "$($report.correctedAwayFrom[0].key)=$($report.correctedAwayFrom[0].count)" | Should Be 'dairy=2'
        ($report.correctedTo | ForEach-Object { $_.key }) -join ',' | Should Be 'bakery,frozen'
        "$($report.notSureFiledTo[0].key)=$($report.notSureFiledTo[0].count)" | Should Be 'produce=1'
    }
    It 'counts the nearest Category of not-sure Items, leaving out those with none' {
        $near = foreach ($key in 'bakery', 'dairy', 'bakery') {
            New-Outcome 'not_sure' 'seed' 0.4 | Add-Member -NotePropertyName nearestKey -NotePropertyValue $key -PassThru
        }
        $r = Get-CategorisationReport -Outcomes (@($near) + $outcomes) -SharedNames @() -Environment 'local' -From 'a' -To 'b'
        ($r.notSureNearest | ForEach-Object { "$($_.key)=$($_.count)" }) -join ',' | Should Be 'bakery=2,dairy=1'
    }
    It 'reports the accepted rate by model and seed version' {
        $report.byVersion.Count | Should Be 2
        $v = $report.byVersion | Where-Object { $_.modelSha -eq 'aaaaaaaaaaaa' }
        $v.outcomes | Should Be 5
        $v.acceptedRate | Should Be 0.6667
    }
    It 'keeps every section an array when there is no data' {
        $json = Get-CategorisationReport -Outcomes @() -SharedNames @() -Environment 'dev' -From 'a' -To 'b' | ConvertTo-Json -Depth 5 -Compress
        $json | Should Match '"wrongBySource":\[\]'
        $json | Should Match '"sharedNames":\[\]'
        $json | Should Match '"byVersion":\[\]'
        $json | Should Match '"notSureNearest":\[\]'
        $json | Should Match '"acceptedRate":0'
    }
}

Describe 'shared names' {
    $names = @(
        (New-Name 'rare' 'a'), (New-Name 'rare' 'a'), (New-Name 'rare' 'a'),
        (New-Name 'Oat Milk' 'a'), (New-Name 'Oat Milk' 'b'),
        (New-Name 'oat milk' 'a'),
        (New-Name 'common' 'a'), (New-Name 'common' 'b'), (New-Name 'common' 'c'), (New-Name 'common' 'd'),
        (New-Name 'common' 'd' '2026-03-02'),
        (New-Name 'Oat Milk' 'a' '2026-03-01' 'unfiled' 'uncategorised' $null)
    )
    $rows = (Get-CategorisationReport -Outcomes @() -SharedNames $names -Environment 'local' -From 'a' -To 'b').sharedNames

    It 'groups by exact name, outcome and keys, sorted by sender-days then records' {
        ($rows | ForEach-Object { "$($_.name)/$($_.outcome)=$($_.records),$($_.senderDays)" }) -join ';' |
            Should Be 'common/corrected=5,5;Oat Milk/corrected=2,2;rare/corrected=3,1;oat milk/corrected=1,1;Oat Milk/unfiled=1,1'
    }
    It 'marks names seen from 5 or more sender-days' {
        $rows[0].seenWidely | Should Be $true
        $rows[1].seenWidely | Should Be $false
    }
    It 'leaves toKey empty for unfiled' {
        ($rows | Where-Object { $_.outcome -eq 'unfiled' }).toKey | Should BeNullOrEmpty
    }
}

Describe 'CSV output' {
    It 'neutralises formulas and doubles quotes' {
        foreach ($start in '=', '+', '-', '@', "`t", "`r") {
            ConvertTo-SafeCsvField "${start}1+1" | Should Be "`"'${start}1+1`""
        }
        ConvertTo-SafeCsvField 'say "cheese", <b>' | Should Be '"say ""cheese"", <b>"'
        ConvertTo-SafeCsvField '' | Should Be '""'
    }
    It 'writes one row per grouped name' {
        $rows = (Get-CategorisationReport -Outcomes @() -SharedNames @((New-Name '=cmd()' 'a')) -Environment 'local' -From 'a' -To 'b').sharedNames
        $path = Join-Path $TestDrive 'names.csv'
        Export-SharedNamesCsv -Rows $rows -Path $path
        $lines = @(Get-Content $path -Encoding UTF8)
        $lines[0] | Should Be '"name","outcome","fromKey","toKey","records","senderDays","seenWidely"'
        $lines[1] | Should Be '"''=cmd()","corrected","dairy","frozen","1","1","False"'
    }
}

$script = Join-Path $PSScriptRoot 'categorisation-report.ps1'

Describe 'categorisation-report.ps1 against dev (a stand-in AWS CLI)' {
    # Answers every query with one live row and one expired row.
    $data = '{\"outcome\":\"corrected\",\"source\":\"seed\",\"similarity\":0.8,\"fromKey\":\"dairy\",\"toKey\":\"frozen\",\"modelSha\":\"a\",\"seedSha\":\"b\",\"name\":\"Creme\"}'
    $item = "{`"Data`":{`"S`":`"$data`"},`"SenderHash`":{`"S`":`"h`"},`"ExpiresAtEpoch`":{`"N`":`"9999999999`"}}"
    $answer = Join-Path $TestDrive 'answer.json'
    Set-Content -Path $answer -Value "{`"Items`":[$item,$($item.Replace('9999999999', '1'))]}" -Encoding Ascii
    $fake = Join-Path $TestDrive 'aws.cmd'
    Set-Content -Path $fake -Encoding Ascii -Value "@type `"$answer`""
    $broken = Join-Path $TestDrive 'broken.cmd'
    Set-Content -Path $broken -Encoding Ascii -Value "@echo Unable to locate credentials 1>&2`r`n@exit /b 255"

    It 'reads 90 days in under 2 minutes, skipping expired rows' {
        $out = Join-Path $TestDrive 'dev.json'
        $watch = [Diagnostics.Stopwatch]::StartNew()
        powershell -NoProfile -ExecutionPolicy Bypass -File $script -Env dev -Days 90 -AwsCommand $fake -OutFile $out | Out-Null
        $LASTEXITCODE | Should Be 0
        ($watch.Elapsed.TotalSeconds -lt 120) | Should Be $true
        $report = Get-Content $out -Raw -Encoding UTF8 | ConvertFrom-Json
        $report.totals.corrected | Should Be 90
        $report.sharedNames[0].senderDays | Should Be 90
    }
    It 'exits non-zero with a plain message when the source cannot be read' {
        $said = powershell -NoProfile -ExecutionPolicy Bypass -File $script -Env prod -Days 2 -AwsCommand $broken -OutFile (Join-Path $TestDrive 'x.json')
        $LASTEXITCODE | Should Be 1
        ($said -join ' ') | Should Match 'Report failed: Could not read ddb-foodmgr-catquality-prod-euw1'
    }
    It 'says so when the local API is not running' {
        $said = powershell -NoProfile -ExecutionPolicy Bypass -File $script -Env local -ApiBaseUrl 'http://localhost:1' -OutFile (Join-Path $TestDrive 'y.json')
        $LASTEXITCODE | Should Be 1
        ($said -join ' ') | Should Match 'Is the API running'
    }
}

# Needs the branch API running in Development on this machine: deploy/test-all.ps1 starts it.
# Never skipped, and only ever pointed at this machine.
Describe 'categorisation-report.ps1 against a local server' {
    $api = if ($env:CATQUALITY_API_BASE_URL) { $env:CATQUALITY_API_BASE_URL } else { 'https://localhost:5001' }

    It 'reports what the API stored, counting two senders' {
        ([Uri]$api).Host | Should Be 'localhost'
        $name = "Cr$([char]0xE8)me <b> =1"
        function Send($path, $body) {
            $bytes = [Text.Encoding]::UTF8.GetBytes(($body | ConvertTo-Json -Compress -Depth 4))
            Invoke-WebRequest -Uri "$api$path" -Method Post -Body $bytes -ContentType 'application/json' -UseBasicParsing | Out-Null
        }
        Invoke-WebRequest -Uri "$api/dev/categorisation/reset" -Method Post -UseBasicParsing | Out-Null
        $common = @{ schema = 1; similarity = 0.55; source = 'seed'; exactSeedMatch = $false; modelSha = '0a1b2c3d4e5f'; seedSha = 'abcdef012345'; addPath = 'typed'; appVersion = '0.1.057+1' }
        $shared = $common + @{ name = $name; outcome = 'corrected'; fromKey = 'dairy'; toKey = 'frozen' }
        Send '/categorisation/shared-names' $shared
        Send '/dev/categorisation/seed' ($shared + @{ senderHash = '0000000000000001' })
        Send '/events' @{ type = 'categorisation-outcome'; payload = $common + @{ outcome = 'corrected'; margin = 0.1; suggestedKey = 'dairy'; fromKey = 'dairy'; toKey = 'frozen'; categoriesBucket = '6-10'; correctionsBucket = '0'; secondsSinceAdd = 5 } }

        $out = Join-Path $TestDrive 'local.json'
        $csv = Join-Path $TestDrive 'local.csv'
        powershell -NoProfile -ExecutionPolicy Bypass -File $script -Env local -Days 2 -ApiBaseUrl $api -OutFile $out -CsvOut $csv | Out-Null

        $LASTEXITCODE | Should Be 0
        $report = Get-Content $out -Raw -Encoding UTF8 | ConvertFrom-Json
        $report.totals.corrected | Should Be 1
        $report.sharedNames[0].name | Should BeExactly $name
        $report.sharedNames[0].senderDays | Should Be 2
        @(Get-Content $csv -Encoding UTF8)[1] | Should Match ([regex]::Escape($name))
    }
}
