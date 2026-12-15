<#
.SYNOPSIS
  Deploy the source-controlled Alexa skill package (src/FoodManager.Alexa/skill-package)
  to the dev or prod skill. Spec 013 - the skill config lives in git, not the console.

.DESCRIPTION
  Renders the ${...} placeholders in skill.json / accountLinking.json from environment-
  specific values + secrets, then pushes them via the ASK CLI (ask smapi). Idempotent.

  Every ask smapi call below deliberately targets --stage development, for BOTH -Env
  values, including prod. This is intentional, not a bug (see specs/017-alexa-voice-path/
  diagnosis.md): the prod skill uses Amazon's Beta Test distribution mechanism, not full
  public certification, and Beta Test is built directly from the development stage - there
  is no separate "live" stage to push to. Running this script is therefore sufficient to
  get code/interaction-model changes into a beta build; it does not by itself refresh an
  in-progress beta invite link (start a new Beta Test from the console if testers need to
  see this build - see diagnosis.md "Remaining before Beta Test can start").

  IMPORTANT - update-skill-manifest REPLACES the whole manifest: any field set manually in
  the console but absent from skill.json is silently wiped on the next deploy (confirmed
  2026-09-14 - see diagnosis.md). isExportCompliant and a non-secret testingInstructions
  note are now tracked in skill.json for exactly this reason and survive redeploys. Two
  things still cannot be scripted and get wiped by every deploy, so must be re-entered
  manually in the console (Distribution -> Privacy & Compliance) afterward:
    - The account-linking test Username/Password fields - deliberately NOT put in
      skill.json/git, since that would commit real credentials to source control.
    - Skill icons (small/large) - ask smapi has no equivalent command for icon uploads;
      set once via Distribution -> Skill Preview and (per testing so far) NOT wiped by a
      manifest push, since icons are a separate asset store, not a manifest field.

  Secrets (ALEXA_OAUTH_CLIENT_ID / ALEXA_OAUTH_CLIENT_SECRET) are read from AWS Secrets
  Manager (secret-foodmgr-alexa-oauth-<env>) unless already set as environment variables -
  they are never stored in the repo.

.PARAMETER Env
  dev | prod

.PARAMETER SkillId
  Target skill id. Defaults: prod = the live skill; dev = infra/dev.tfvars' alexa_skill_id.

.PARAMETER ApiBaseUrl
  Base URL of the environment's API Gateway. Defaults to `terraform output -raw api_gateway_url`.

.PARAMETER SkipAccountLinking
  Skip the account-linking update (before the API is deployed / secrets exist).
#>
param(
  [Parameter(Mandatory)][ValidateSet('dev', 'prod')][string]$Env,
  [string]$SkillId,
  [string]$ApiBaseUrl,
  [switch]$Create,
  [switch]$SkipAccountLinking
)

# NOT 'Stop': ask / aws / terraform are native commands whose stderr would abort us.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$repoRoot = (Resolve-Path "$PSScriptRoot/../..").Path
$pkg = Join-Path $repoRoot 'src/FoodManager.Alexa/skill-package'
$region = 'eu-west-1'
$env:PATH = "$HOME\bin;$env:PATH"

function Invoke-Native {
  param([string]$Exe, [string[]]$CmdArgs)
  $raw = & $Exe @CmdArgs 2>&1
  $code = $LASTEXITCODE
  $out = ($raw | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n"
  $err = ($raw | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n"
  [pscustomobject]@{ Ok = ($code -eq 0); Output = $out; Err = $err }
}
function Assert-Native {
  param([string]$Exe, [string[]]$CmdArgs)
  $r = Invoke-Native $Exe $CmdArgs
  if (-not $r.Ok) { throw "$Exe $($CmdArgs -join ' ')`n$($r.Err)`n$($r.Output)" }
  $r.Output
}
function Write-JsonNoBom {
  param([string]$Path, $Object)
  [System.IO.File]::WriteAllText($Path, ($Object | ConvertTo-Json -Depth 40 -Compress),
    (New-Object System.Text.UTF8Encoding($false)))
}
# ask-cli on Windows mangles file:// URIs; `file:` + a plain path works.
function AskFileArg { param([string]$Path) "file:$Path" }

# ---- resolve inputs ----------------------------------------------------------
if (-not $SkillId -and -not $Create) {
  if ($Env -eq 'prod') {
    $SkillId = 'amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4'
  }
  else {
    $m = Select-String -Path (Join-Path $repoRoot 'infra/dev.tfvars') -Pattern 'alexa_skill_id\s*=\s*"([^"]+)"'
    if ($m) { $SkillId = $m.Matches[0].Groups[1].Value }
    if (-not $SkillId -or $SkillId -like 'REPLACE*') { throw "No dev skill id in infra/dev.tfvars. Run with -Create." }
  }
}
if (-not $ApiBaseUrl -and -not $SkipAccountLinking) {
  Push-Location (Join-Path $repoRoot 'infra')
  $ApiBaseUrl = (Invoke-Native terraform @('output', '-raw', 'api_gateway_url')).Output.Trim()
  Pop-Location
  if (-not $ApiBaseUrl) { throw "No api_gateway_url output. Pass -ApiBaseUrl or -SkipAccountLinking." }
}

# "food list" was tried (2026-12-14) and dropped: Alexa's built-in lists take any phrase with
# "list" in it, so the skill was rarely reached. Shorter phrases came instead (2026-12-15).
$invocationName = if ($Env -eq 'prod') { 'food manager' } else { 'food manager dev' }
$displayName = if ($Env -eq 'prod') { 'Food manager' } else { 'Food Manager (dev)' }
$endpointUri = "arn:aws:lambda:eu-west-1:328996809020:function:lambda-foodmgr-alexa-$Env-euw1"
# Privacy policy is served by the API itself (src/FoodManager.Api/wwwroot/privacy-policy.html),
# so the URL is stable.
$privacyPolicyBase = if ($ApiBaseUrl) { $ApiBaseUrl.TrimEnd('/') } elseif ($Env -eq 'prod') { 'https://imdefmjo6a.execute-api.eu-west-1.amazonaws.com' } else { throw "No API base URL for the dev privacy-policy link (would otherwise point at prod). Pass -ApiBaseUrl." }
$privacyPolicyUrl = "$privacyPolicyBase/privacy-policy.html"

Write-Host "==> skill $SkillId ($Env), endpoint $endpointUri"
$work = Join-Path ([System.IO.Path]::GetTempPath()) "fm-skill-$Env-$(Get-Random)"
New-Item -ItemType Directory -Path (Join-Path $work 'interactionModels/custom') -Force | Out-Null
try {
  # ---- manifest ------------------------------------------------------------
  $skill = (Get-Content (Join-Path $pkg 'skill.json') -Raw).
    Replace('${SKILL_ENDPOINT_URI}', $endpointUri).
    Replace('${PRIVACY_POLICY_URL}', $privacyPolicyUrl) | ConvertFrom-Json
  $loc = $skill.manifest.publishingInformation.locales.'en-GB'
  $loc.name = $displayName
  # Icons are uploaded once via the console (Distribution -> Skill Preview), not tracked in
  # skill.json (only a local file:// ref, which update-skill-manifest can't resolve). A naive
  # `update-skill-manifest` with no icon fields at all WIPES whatever was uploaded (confirmed
  # 2026-09-14 - see specs/017-alexa-voice-path/diagnosis.md), because the call replaces the
  # whole manifest rather than patching it. Preserve them by fetching the currently-live
  # hosted icon URIs first and carrying them through, instead of blindly dropping the field.
  if (-not $Create) {
    $current = (Invoke-Native ask @('smapi', 'get-skill-manifest', '--skill-id', $SkillId, '--stage', 'development')).Output
    if ($current) {
      $currentLoc = ($current | ConvertFrom-Json).manifest.publishingInformation.locales.'en-GB'
      foreach ($k in 'smallIconUri', 'largeIconUri') {
        if ($currentLoc -and $currentLoc.PSObject.Properties[$k] -and $currentLoc.$k) {
          $loc | Add-Member -NotePropertyName $k -NotePropertyValue $currentLoc.$k -Force
        }
        elseif ($loc.PSObject.Properties[$k]) {
          $loc.PSObject.Properties.Remove($k)
        }
      }
    }
  }
  else {
    # First-ever create-skill-for-vendor call: nothing hosted yet to preserve.
    foreach ($k in 'smallIconUri', 'largeIconUri') {
      if ($loc.PSObject.Properties[$k]) { $loc.PSObject.Properties.Remove($k) }
    }
  }
  # Drop empty example phrases (the export padded the array with "").
  if ($loc.PSObject.Properties['examplePhrases']) {
    $loc.examplePhrases = @($loc.examplePhrases | Where-Object { $_ -and $_.Trim() })
    # The console rejects a phrase that doesn't end in this skill's own invocation name, so the
    # dev skill ("food manager dev") can't reuse skill.json's prod phrase verbatim.
    $loc.examplePhrases = @($loc.examplePhrases | ForEach-Object { $_ -replace '\bfood manager\b', $invocationName })
  }
  $manifestPath = Join-Path $work 'skill.json'
  Write-JsonNoBom $manifestPath $skill

  if ($Create) {
    Write-Host "==> create-skill-for-vendor"
    $created = (Assert-Native ask @('smapi', 'create-skill-for-vendor', '--manifest', (AskFileArg $manifestPath))) | ConvertFrom-Json
    $SkillId = $created.skillId
    Write-Host ""
    Write-Host "    NEW $Env SKILL ID: $SkillId"
    Write-Host "    -> put this in infra/dev.tfvars (alexa_skill_id)"
    Write-Host ""
  }
  else {
    Write-Host "==> update-skill-manifest"
    Assert-Native ask @('smapi', 'update-skill-manifest', '--skill-id', $SkillId, '--stage', 'development',
      '--manifest', (AskFileArg $manifestPath)) | Out-Null
  }

  # manifest build is async - wait for it before touching the interaction model
  Write-Host "==> waiting for manifest build..."
  for ($i = 0; $i -lt 30; $i++) {
    Start-Sleep 4
    $st = (Invoke-Native ask @('smapi', 'get-skill-status', '--skill-id', $SkillId)).Output | ConvertFrom-Json
    $s = $st.manifest.lastUpdateRequest.status
    if ($s -eq 'SUCCEEDED') { break }
    if ($s -eq 'FAILED') { throw "manifest build FAILED: $($st.manifest.lastUpdateRequest.errors | ConvertTo-Json -Depth 8)" }
  }
  Write-Host "    manifest: $s"

  # ---- interaction model ------------------------------------------------------
  $model = Get-Content (Join-Path $pkg 'interactionModels/custom/en-GB.json') -Raw | ConvertFrom-Json
  $model.interactionModel.languageModel.invocationName = $invocationName
  $modelPath = Join-Path $work 'interactionModels/custom/en-GB.json'
  Write-JsonNoBom $modelPath $model

  Write-Host "==> set-interaction-model (en-GB)"
  Assert-Native ask @('smapi', 'set-interaction-model', '--skill-id', $SkillId, '--stage', 'development',
    '--locale', 'en-GB', '--interaction-model', (AskFileArg $modelPath)) | Out-Null

  # ---- account linking ------------------------------------------------------
  if (-not $SkipAccountLinking) {
    $clientId = $env:ALEXA_OAUTH_CLIENT_ID
    $clientSecret = $env:ALEXA_OAUTH_CLIENT_SECRET
    if (-not $clientId -or -not $clientSecret) {
      Write-Host "==> reading Alexa OAuth client from Secrets Manager (secret-foodmgr-alexa-oauth-$Env)"
      $sec = (Assert-Native aws @('secretsmanager', 'get-secret-value', '--region', $region,
          '--secret-id', "secret-foodmgr-alexa-oauth-$Env", '--query', 'SecretString', '--output', 'text')) | ConvertFrom-Json
      $clientId = $sec.client_id; $clientSecret = $sec.client_secret
    }
    $al = (Get-Content (Join-Path $pkg 'accountLinking.json') -Raw).
      Replace('${API_BASE_URL}', $ApiBaseUrl.TrimEnd('/')).
      Replace('${ALEXA_OAUTH_CLIENT_ID}', $clientId).
      Replace('${ALEXA_OAUTH_CLIENT_SECRET}', $clientSecret) | ConvertFrom-Json
    $alPath = Join-Path $work 'accountLinking.json'
    Write-JsonNoBom $alPath $al
    Write-Host "==> update-account-linking-info -> $ApiBaseUrl"
    Assert-Native ask @('smapi', 'update-account-linking-info', '--skill-id', $SkillId, '--stage', 'development',
      '--account-linking-request', (AskFileArg $alPath)) | Out-Null
  }

  Write-Host "==> Done ($Env skill $SkillId)."
}
finally {
  Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
