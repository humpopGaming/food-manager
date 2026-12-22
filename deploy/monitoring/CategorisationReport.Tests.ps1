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
