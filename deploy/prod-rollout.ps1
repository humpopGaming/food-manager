<#
.SYNOPSIS
  Guided, one-step-at-a-time prod rollout. Run it yourself; every step that changes prod asks first.

.DESCRIPTION
  Steps (run them in order, one per call):
    1  Status       Show which build dev is running and whether it is ready to promote. Read only.
    2  Promote      Start the "Promote to Prod" workflow for that dev build (API to prod AWS, prod app to Play internal, GitHub Release).
    3  Probe        Check prod now has the sign-in endpoints (read only, sends no email).
    4  BackfillDry  Preview the sign-in-methods backfill against the prod table. Writes nothing.
    5  Backfill     Run the backfill for real. Re-runnable.
    6  Skill        Deploy the Alexa skill to prod (deploy/alexa/deploy-skill.ps1 -Env prod).
    7  EmailCode    Send one real sign-in code to an address you choose (proves SES production access).
    8  Release      Release the prod build (ends in 1) to open testing, or with -Target production to everyone.

  Needs: gh (logged in), aws CLI with your own credentials, dotnet. Prod AWS table: ddb-foodmgr-core-prod-euw1.

.EXAMPLE
  ./deploy/prod-rollout.ps1 -Step Status
  ./deploy/prod-rollout.ps1 -Step Promote -BuildNumber 1540
  ./deploy/prod-rollout.ps1 -Step Release -BuildNumber 1541
#>
param(
  [Parameter(Mandatory)][ValidateSet('Status', 'Promote', 'Probe', 'BackfillDry', 'Backfill', 'Skill', 'EmailCode', 'Release')][string]$Step,
  [string]$BuildNumber,
  [string]$Email,
  [ValidateSet('open-testing', 'production')][string]$Target = 'open-testing'
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path $PSScriptRoot -Parent
$api = 'https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com'
$table = 'ddb-foodmgr-core-prod-euw1'

function Confirm-Step([string]$what) {
  Write-Host "`nAbout to: $what" -ForegroundColor Yellow
  if ((Read-Host 'Type yes to continue') -ne 'yes') { Write-Host 'Stopped, nothing changed.'; exit 0 }
}

switch ($Step) {
  'Status' {
    Write-Host 'Latest Deploy to Dev runs on main:' -ForegroundColor Cyan
    Write-Host 'run id / build number / status / conclusion / commit / title'
    gh run list --workflow 'Deploy to Dev' --branch main --limit 3 --json databaseId,number,status,conclusion,displayTitle,headSha --jq '.[] | [.databaseId, ((.number + 100) * 10), .status, .conclusion, .headSha[0:7], .displayTitle] | @tsv'
    Write-Host "`nThe second column is the build number. Open Food Manager DEV on your phone: Settings shows 'Version ... (Build N)'." -ForegroundColor Cyan
    Write-Host 'Promote only a build that (1) the latest green Deploy to Dev produced and (2) you installed from Play and tried.'
  }
  'Promote' {
    if (-not $BuildNumber) { throw 'Pass -BuildNumber N (the build your phone shows).' }
    Write-Host 'This promotes the commit behind that build. It refuses if dev is running a different build.'
    Write-Host 'Ticking the emulator box says you ran integration_test/ on FoodManager_API35 for this build.'
    if ((Read-Host 'Did the emulator suites pass for this build? (yes/no)') -ne 'yes') { Write-Host 'Run them first (deploy/test-all.ps1 plus integration_test/README.md).'; exit 0 }
    Confirm-Step "deploy build $BuildNumber to PROD (API + Play internal track + GitHub Release)"
    gh workflow run promote-to-prod.yml --ref main -f build_number=$BuildNumber -f emulator_suites_passed=true
    Start-Sleep 5
    gh run watch (gh run list --workflow "Promote to Prod" --limit 1 --json databaseId --jq '.[0].databaseId') --exit-status
  }
  'Probe' {
    # A malformed address gets 400 from the new code and 404 from the old code. Nothing is sent.
    $code = curl.exe -s --ssl-no-revoke -o NUL -w '%{http_code}' -X POST "$api/auth/email/start" -H 'Content-Type: application/json' -d '{"email":"not-an-address","requestId":"probe-1"}'
    Write-Host "POST /auth/email/start with a bad address -> $code  (400 = new sign-in code is live, 404 = not deployed yet)"
    $h = curl.exe -s --ssl-no-revoke -o NUL -w '%{http_code}' "$api/health"
    Write-Host "GET /health -> $h"
  }
  'BackfillDry' {
    dotnet run --project (Join-Path $repoRoot 'tools/backfill-sign-in-methods') -- --backend dynamodb --table $table --dry-run
  }
  'Backfill' {
    Write-Host 'Run BackfillDry first and read the counts.'
    Confirm-Step "WRITE sign-in method rows to $table (safe to re-run; never moves or duplicates)"
    dotnet run --project (Join-Path $repoRoot 'tools/backfill-sign-in-methods') -- --backend dynamodb --table $table
  }
  'Skill' {
    Write-Host 'Run this only after Promote succeeded, so the prod API has the Alexa fixes.'
    Confirm-Step 'deploy the Alexa skill to PROD (this wipes the reviewer test account credentials in the Alexa console; re-enter them afterwards)'
    & (Join-Path $repoRoot 'deploy/alexa/deploy-skill.ps1') -Env prod
  }
  'Release' {
    if (-not $BuildNumber) { throw 'Pass -BuildNumber N: the prod build, ending in 1, from the GitHub release name.' }
    Confirm-Step "release prod build $BuildNumber to $Target on Google Play (goes to Google review, then real users)"
    gh workflow run release-to-play.yml --ref main -f build_number=$BuildNumber -f target=$Target
    Start-Sleep 5
    gh run watch (gh run list --workflow release-to-play.yml --limit 1 --json databaseId --jq '.[0].databaseId') --exit-status
  }
  'EmailCode' {
    if (-not $Email) { throw 'Pass -Email <an address that is not verified in SES>.' }
    Confirm-Step "send ONE real sign-in code from prod to $Email"
    $body = @{ email = $Email; requestId = [guid]::NewGuid().ToString() } | ConvertTo-Json -Compress
    $code = curl.exe -s --ssl-no-revoke -o NUL -w '%{http_code}' -X POST "$api/auth/email/start" -H 'Content-Type: application/json' -d $body
    Write-Host "HTTP $code  (202 = accepted). Check the inbox and the spam folder; the code is 6 digits, valid 10 minutes."
  }
}
