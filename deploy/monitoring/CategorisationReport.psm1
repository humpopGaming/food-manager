# Pure aggregation and escaping for categorisation-report.ps1 (spec 033,
# specs/033-categorisation-quality-data-richer/contracts/report-output.md). No I/O but the CSV.
# Windows PowerShell 5.1 syntax only.

$SeenWidelyAt = 5

function Get-ConfidenceBucket([double]$Similarity) {
    # The same bounds as the app's ConfidenceBucket.
    if ($Similarity -ge 0.75) { 'high' } elseif ($Similarity -ge 0.55) { 'medium' } else { 'low' }
}

function Get-OutcomeCounts($Records) {
    $counts = @{ accepted = 0; corrected = 0; not_sure = 0; late_correction = 0 }
    foreach ($r in $Records) { $counts[[string]$r.outcome]++ }
    $counts
}

# Accepted out of every first outcome; a late correction is a second record for the same Item.
function Get-AcceptedRate($Counts) {
    $first = $Counts.accepted + $Counts.corrected + $Counts.not_sure
    if ($first -eq 0) { 0.0 } else { [math]::Round($Counts.accepted / $first, 4) }
}

function Get-KeyCounts($Records, [string]$Property) {
    @($Records | Group-Object -Property $Property |
        Sort-Object @{ Expression = 'Count'; Descending = $true }, Name |
        ForEach-Object { [pscustomobject][ordered]@{ key = $_.Name; count = $_.Count } })
}

function Get-SharedNameRows($SharedNames) {
    # Ordinal: "Oat Milk" and "oat milk" are different words to fix.
    $groups = New-Object 'System.Collections.Generic.Dictionary[string,object]' ([System.StringComparer]::Ordinal)
    foreach ($n in $SharedNames) {
        $key = @($n.name, $n.outcome, $n.fromKey, $n.toKey) -join [string][char]1
        if (-not $groups.ContainsKey($key)) {
            $groups[$key] = @{ first = $n; records = 0; senders = (New-Object 'System.Collections.Generic.HashSet[string]') }
        }
        $groups[$key].records++
        [void]$groups[$key].senders.Add("$($n.senderHash) $($n.day)")
    }
    @($groups.Values | ForEach-Object {
            [pscustomobject][ordered]@{
                name       = [string]$_.first.name
                outcome    = $_.first.outcome
                fromKey    = $_.first.fromKey
                toKey      = $_.first.toKey
                records    = $_.records
                senderDays = $_.senders.Count
                seenWidely = $_.senders.Count -ge $SeenWidelyAt
            }
        } | Sort-Object @{ Expression = 'senderDays'; Descending = $true }, @{ Expression = 'records'; Descending = $true }, name, outcome)
}

function Get-CategorisationReport {
    param(
        [AllowEmptyCollection()][object[]]$Outcomes,
        [AllowEmptyCollection()][object[]]$SharedNames,
        [string]$Environment,
        [string]$From,
        [string]$To
    )
    $all = @($Outcomes | Where-Object { $_ })
    $totals = Get-OutcomeCounts $all

    $byConfidence = @(foreach ($bucket in 'low', 'medium', 'high') {
            $c = Get-OutcomeCounts @($all | Where-Object { (Get-ConfidenceBucket $_.similarity) -eq $bucket })
            [pscustomobject][ordered]@{ bucket = $bucket; accepted = $c.accepted; corrected = $c.corrected; notSure = $c.not_sure; lateCorrection = $c.late_correction }
        })

    # Filing a not-sure Item is not a wrong suggestion: it has its own section.
    $moves = @($all | Where-Object { $_.outcome -eq 'corrected' -or $_.outcome -eq 'late_correction' })
    $wrong = @($moves | Where-Object { $_.fromKey -ne 'uncategorised' })
    $filed = @($moves | Where-Object { $_.fromKey -eq 'uncategorised' })

    $wrongBySource = @(Get-KeyCounts $wrong 'source' | ForEach-Object {
            [pscustomobject][ordered]@{ source = $_.key; wrong = $_.count; share = [math]::Round($_.count / $wrong.Count, 4) }
        })

    $byVersion = @($all | Group-Object -Property modelSha, seedSha | Sort-Object Name | ForEach-Object {
            [pscustomobject][ordered]@{
                modelSha     = $_.Group[0].modelSha
                seedSha      = $_.Group[0].seedSha
                outcomes     = $_.Count
                acceptedRate = Get-AcceptedRate (Get-OutcomeCounts $_.Group)
            }
        })

    [pscustomobject][ordered]@{
        env               = $Environment
        from              = $From
        to                = $To
        totals            = [pscustomobject][ordered]@{
            outcomes = $all.Count; accepted = $totals.accepted; corrected = $totals.corrected
            notSure = $totals.not_sure; lateCorrection = $totals.late_correction; acceptedRate = Get-AcceptedRate $totals
        }
        byConfidence      = $byConfidence
        wrongBySource     = $wrongBySource
        correctedAwayFrom = @(Get-KeyCounts $wrong 'fromKey')
        correctedTo       = @(Get-KeyCounts $wrong 'toKey')
        notSureNearest    = @(Get-KeyCounts @($all | Where-Object { $_.outcome -eq 'not_sure' -and $_.nearestKey }) 'nearestKey')
        notSureFiledTo    = @(Get-KeyCounts $filed 'toKey')
        byVersion         = $byVersion
        sharedNames       = @(Get-SharedNameRows @($SharedNames | Where-Object { $_ }))
    }
}

# A name is text someone typed: never let a spreadsheet read it as a formula (FR-022).
function ConvertTo-SafeCsvField([string]$Value) {
    if ($Value -and "=+-@`t`r".IndexOf($Value[0]) -ge 0) { $Value = "'" + $Value }
    '"' + $Value.Replace('"', '""') + '"'
}

function Export-SharedNamesCsv {
    param([AllowEmptyCollection()][object[]]$Rows, [string]$Path)
    $columns = 'name', 'outcome', 'fromKey', 'toKey', 'records', 'senderDays', 'seenWidely'
    $lines = @(($columns | ForEach-Object { ConvertTo-SafeCsvField $_ }) -join ',')
    foreach ($row in $Rows) {
        $lines += ($columns | ForEach-Object { ConvertTo-SafeCsvField ([string]$row.$_) }) -join ','
    }
    Set-Content -Path $Path -Value $lines -Encoding UTF8
}

Export-ModuleMember -Function Get-CategorisationReport, ConvertTo-SafeCsvField, Export-SharedNamesCsv
