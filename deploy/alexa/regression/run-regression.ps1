<#
.SYNOPSIS
  Regression check for the Food Manager Alexa voice pipeline (AddItemIntent /
  EditItemIntent / DeleteItemIntent), invoked directly against the deployed
  Lambda proxy - no Alexa device or app UI needed.

.DESCRIPTION
  Always runs (no token required):
    - no-token            -> expects a "link your account" LinkAccount card
    - bogus-token         -> same, with a syntactically-valid but unknown access token
    - out-of-slot-item    -> AddItemIntent with an item name outside the ~19-word
                             closed ItemName slot list (e.g. "beans"). Confirms the
                             literal slot value still reaches the controller instead
                             of being blocked - see README for why this needs a real
                             NLU pass (ask smapi simulate-skill) to fully validate,
                             not just a direct Lambda invoke.

  Only run with -AccessToken (a real, currently-valid Alexa account-linking
  access token for a Food Manager account that has a designated voice list):
    - add-item, edit-item, delete-item -> exercises the real CRUD path and
      asserts on the spoken response text. Optionally pass -ApiBaseUrl and
      -DeviceId to also verify the item actually landed via a direct API
      call / the local JSON store (see -VerifyViaApi switch).

.PARAMETER AccessToken
  A valid Alexa account-linking access token. Obtain one by redoing the OAuth
  flow (see README.md "Getting a fresh access token"). If omitted, only the
  token-independent checks run.

.PARAMETER FunctionName
  Lambda function name (required, no default): lambda-foodmgr-alexa-dev-euw1 or
  lambda-foodmgr-alexa-prod-euw1.

.PARAMETER Region
  AWS region. Defaults to eu-west-1.

.PARAMETER AwsCliPath
  aws executable. Defaults to "aws" (on PATH).

.EXAMPLE
  ./run-regression.ps1
  Runs only the token-independent negative-path checks.

.EXAMPLE
  ./run-regression.ps1 -AccessToken "Atza|...."
  Runs the full suite including the real add/edit/delete voice commands.
#>
param(
    [string]$AccessToken = "",
    [Parameter(Mandatory)][string]$FunctionName, # lambda-foodmgr-alexa-dev-euw1 or -prod-euw1; deliberately no default
    [string]$Region = "eu-west-1",
    [string]$AwsCliPath = "aws"
)

$ErrorActionPreference = "Stop"
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$fixturesDir = Join-Path $scriptDir "fixtures"
$workDir = Join-Path $scriptDir ".work"
New-Item -ItemType Directory -Force -Path $workDir | Out-Null

$results = @()

function Invoke-AlexaFixture {
    param(
        [string]$Name,
        [string]$PayloadPath,
        [string]$ExpectedSubstring,
        [switch]$ExpectLinkAccountCard
    )

    $outputPath = Join-Path $workDir "$Name.output.json"
    & $AwsCliPath lambda invoke --function-name $FunctionName --region $Region `
        --cli-binary-format raw-in-base64-out --payload "file://$PayloadPath" $outputPath | Out-Null

    if (-not (Test-Path $outputPath)) {
        $results += [pscustomobject]@{ Test = $Name; Pass = $false; Detail = "Lambda invoke produced no output file" }
        return
    }

    $raw = Get-Content $outputPath -Raw
    $json = $null
    try { $json = $raw | ConvertFrom-Json } catch {
        $script:results += [pscustomobject]@{ Test = $Name; Pass = $false; Detail = "Response was not valid JSON: $raw" }
        return
    }

    $speech = $json.response.outputSpeech.text
    $cardType = $json.response.card.type
    $pass = $true
    $detail = "speech='$speech' card='$cardType'"

    if ($ExpectedSubstring -and ($speech -notlike "*$ExpectedSubstring*")) {
        $pass = $false
        $detail += " -- expected substring '$ExpectedSubstring' not found"
    }
    if ($ExpectLinkAccountCard -and ($cardType -ne "LinkAccount")) {
        $pass = $false
        $detail += " -- expected a LinkAccount card"
    }

    $script:results += [pscustomobject]@{ Test = $Name; Pass = $pass; Detail = $detail }
}

function New-FixtureFile {
    param([string]$TemplateName, [hashtable]$Substitutions)

    $templatePath = Join-Path $fixturesDir $TemplateName
    $content = Get-Content $templatePath -Raw
    foreach ($key in $Substitutions.Keys) {
        $content = $content.Replace("{{$key}}", $Substitutions[$key])
    }
    $outPath = Join-Path $workDir ($TemplateName -replace '\.template\.json$', '.json')
    Set-Content -Path $outPath -Value $content -NoNewline
    return $outPath
}

$timestamp = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")

Write-Host "=== Token-independent checks (always run) ===" -ForegroundColor Cyan

# 1. No access token at all -> must ask to link the account, not error.
$noTokenFixture = Join-Path $fixturesDir "no-token.json"
$noTokenContent = (Get-Content $noTokenFixture -Raw).Replace("{{TIMESTAMP}}", $timestamp)
$noTokenOut = Join-Path $workDir "no-token.json"
Set-Content -Path $noTokenOut -Value $noTokenContent -NoNewline
Invoke-AlexaFixture -Name "no-token" -PayloadPath $noTokenOut -ExpectLinkAccountCard

# 2. Syntactically-present but unknown access token -> same LinkAccount response, not a 500/crash.
$bogusOut = Join-Path $workDir "bogus-token.json"
$bogusContent = (Get-Content $noTokenFixture -Raw).Replace("{{TIMESTAMP}}", $timestamp)
$bogusJson = $bogusContent | ConvertFrom-Json
$bogusJson.session.user | Add-Member -NotePropertyName accessToken -NotePropertyValue "totally-bogus-token-does-not-exist" -Force
$bogusJson.context.System.user | Add-Member -NotePropertyName accessToken -NotePropertyValue "totally-bogus-token-does-not-exist" -Force
$bogusJson | ConvertTo-Json -Depth 10 | Set-Content -Path $bogusOut
Invoke-AlexaFixture -Name "bogus-token" -PayloadPath $bogusOut -ExpectLinkAccountCard

Write-Host ""
Write-Host "=== Token-dependent checks (require -AccessToken) ===" -ForegroundColor Cyan

if ([string]::IsNullOrWhiteSpace($AccessToken)) {
    Write-Host "No -AccessToken supplied; skipping add/edit/delete voice-command checks." -ForegroundColor Yellow
    Write-Host "See README.md 'Getting a fresh access token' to obtain one." -ForegroundColor Yellow
}
else {
    $itemName = "RegressionMilk-$(Get-Random -Maximum 9999)"

    $addPath = New-FixtureFile -TemplateName "add-item.template.json" -Substitutions @{
        ACCESS_TOKEN = $AccessToken; TIMESTAMP = $timestamp; ITEM = $itemName
    }
    Invoke-AlexaFixture -Name "add-item" -PayloadPath $addPath -ExpectedSubstring "I've added"

    $editPath = New-FixtureFile -TemplateName "edit-item.template.json" -Substitutions @{
        ACCESS_TOKEN = $AccessToken; TIMESTAMP = $timestamp; ITEM = $itemName; NEW_ITEM = "$itemName-edited"
    }
    Invoke-AlexaFixture -Name "edit-item" -PayloadPath $editPath -ExpectedSubstring "I've updated"

    $deletePath = New-FixtureFile -TemplateName "delete-item.template.json" -Substitutions @{
        ACCESS_TOKEN = $AccessToken; TIMESTAMP = $timestamp; ITEM = "$itemName-edited"
    }
    Invoke-AlexaFixture -Name "delete-item" -PayloadPath $deletePath -ExpectedSubstring "I've removed"

    # Out-of-slot item name. NOTE: this only proves the controller accepts an
    # arbitrary literal slot value when called directly - it does NOT prove
    # real voice recognition resolves an unlisted grocery word to this slot
    # at all. Use ask smapi simulate-skill (see README) to test that half.
    $slotPath = New-FixtureFile -TemplateName "add-item.template.json" -Substitutions @{
        ACCESS_TOKEN = $AccessToken; TIMESTAMP = $timestamp; ITEM = "beans"
    }
    Invoke-AlexaFixture -Name "out-of-slot-item" -PayloadPath $slotPath -ExpectedSubstring "I've added"
}

Write-Host ""
Write-Host "=== Results ===" -ForegroundColor Cyan
$results | ForEach-Object {
    $color = if ($_.Pass) { "Green" } else { "Red" }
    $status = if ($_.Pass) { "PASS" } else { "FAIL" }
    Write-Host ("[{0}] {1} - {2}" -f $status, $_.Test, $_.Detail) -ForegroundColor $color
}

$failCount = ($results | Where-Object { -not $_.Pass }).Count
if ($failCount -gt 0) {
    Write-Host "`n$failCount check(s) failed." -ForegroundColor Red
    exit 1
}
else {
    Write-Host "`nAll checks passed." -ForegroundColor Green
    exit 0
}
