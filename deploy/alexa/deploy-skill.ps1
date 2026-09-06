<#
.SYNOPSIS
  Deploy the source-controlled Alexa skill package (src/FoodManager.Alexa/skill-package)
  to the dev or prod skill. Spec 013 — the skill config lives in git, not the console.

.DESCRIPTION
  Renders the ${...} placeholders in skill.json / accountLinking.json from environment-
  specific values + secrets, then pushes them via the ASK CLI (`ask smapi`). Idempotent.

  Secrets (ALEXA_OAUTH_CLIENT_ID / ALEXA_OAUTH_CLIENT_SECRET) are read from AWS Secrets
  Manager (secret-foodmgr-alexa-oauth-<env>) unless already set as environment variables —
  they are never stored in the repo.

.PARAMETER Env
  dev | prod

.PARAMETER SkillId
  Target skill id. Defaults: prod = the live skill; dev = value of $env:FOODMGR_DEV_SKILL_ID
  or infra/dev.tfvars' alexa_skill_id.

.PARAMETER ApiBaseUrl
  Base URL of the environment's API Gateway (e.g. https://abc123.execute-api.eu-west-1.amazonaws.com).
  Defaults to `terraform output -raw api_gateway_url` for the selected env.

.PARAMETER Create
  Create a new skill for the vendor instead of updating an existing one (first-time dev setup).
  Prints the new skill id — put it in infra/dev.tfvars.

.PARAMETER SkipAccountLinking
  Skip the account-linking update (useful before the API is deployed / secrets exist).
#>
param(
  [Parameter(Mandatory)][ValidateSet('dev', 'prod')][string]$Env,
  [string]$SkillId,
  [string]$ApiBaseUrl,
  [switch]$Create,
  [switch]$SkipAccountLinking
)

$ErrorActionPreference = 'Stop'
$repoRoot = Resolve-Path "$PSScriptRoot/../.."
$pkg = Join-Path $repoRoot 'src/FoodManager.Alexa/skill-package'
$region = 'eu-west-1'

$invocationName = if ($Env -eq 'prod') { 'food manager' } else { 'food manager dev' }
$privacyPolicyUrl = 'https://www.humpop.co.uk/food-manager/privacy-policy.html'  # TODO: confirm final hosted URL

$tf = if ($env:TERRAFORM_BIN) { $env:TERRAFORM_BIN } elseif (Get-Command terraform -ErrorAction SilentlyContinue) { 'terraform' } else { Join-Path $env:USERPROFILE 'bin/terraform.exe' }
if (-not $ApiBaseUrl -and -not $SkipAccountLinking) {
  Push-Location (Join-Path $repoRoot 'infra')
  try { $ApiBaseUrl = (& $tf output -raw api_gateway_url 2>$null); if ($ApiBaseUrl) { $ApiBaseUrl = $ApiBaseUrl.Trim() } }
  finally { Pop-Location }
  if (-not $ApiBaseUrl) { throw "ApiBaseUrl not provided and no terraform output available. Pass -ApiBaseUrl or -SkipAccountLinking." }
}

if (-not $SkillId -and -not $Create) {
  if ($Env -eq 'prod') {
    $SkillId = 'amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4'
  }
  else {
    $SkillId = $env:FOODMGR_DEV_SKILL_ID
    if (-not $SkillId) {
      $line = Select-String -Path (Join-Path $repoRoot 'infra/dev.tfvars') -Pattern 'alexa_skill_id\s*=\s*"([^"]+)"'
      if ($line) { $SkillId = $line.Matches[0].Groups[1].Value }
    }
    if (-not $SkillId -or $SkillId -like 'REPLACE*') { throw "No dev skill id. Run with -Create first, then put the id in infra/dev.tfvars." }
  }
}

# ── Render skill.json ────────────────────────────────────────────────────────────
$work = Join-Path ([System.IO.Path]::GetTempPath()) "fm-skill-$Env-$(Get-Random)"
New-Item -ItemType Directory -Path $work -Force | Out-Null
try {
  $skill = Get-Content (Join-Path $pkg 'skill.json') -Raw
  $endpointUri = if ($Env -eq 'prod') {
    'arn:aws:lambda:eu-west-1:328996809020:function:lambda-foodmgr-alexa-prod-euw1'
  }
  else {
    'arn:aws:lambda:eu-west-1:328996809020:function:lambda-foodmgr-alexa-dev-euw1'
  }
  $skill = $skill.Replace('${SKILL_ENDPOINT_URI}', $endpointUri).Replace('${PRIVACY_POLICY_URL}', $privacyPolicyUrl)
  $skillObj = $skill | ConvertFrom-Json
  $skillObj.manifest.publishingInformation.locales.'en-GB'.name = if ($Env -eq 'prod') { 'Food manager' } else { 'Food Manager (dev)' }
  ($skillObj | ConvertTo-Json -Depth 40) | Set-Content (Join-Path $work 'skill.json') -Encoding utf8

  $model = Get-Content (Join-Path $pkg 'interactionModels/custom/en-GB.json') -Raw | ConvertFrom-Json
  $model.interactionModel.languageModel.invocationName = $invocationName
  New-Item -ItemType Directory -Path (Join-Path $work 'interactionModels/custom') -Force | Out-Null
  ($model | ConvertTo-Json -Depth 40) | Set-Content (Join-Path $work 'interactionModels/custom/en-GB.json') -Encoding utf8

  if ($Create) {
    Write-Host "==> Creating new $Env skill for vendor"
    $out = ask smapi create-skill-for-vendor --manifest "file://$(Join-Path $work 'skill.json')" | ConvertFrom-Json
    $SkillId = $out.skillId
    Write-Host "==> New skill id: $SkillId"
    Write-Host "    Put this in infra/dev.tfvars (alexa_skill_id) and re-run without -Create."
    ask smapi get-skill-status --skill-id $SkillId | Out-Null
  }
  else {
    Write-Host "==> Updating manifest for $SkillId ($Env)"
    ask smapi update-skill-manifest --skill-id $SkillId --stage development --manifest "file://$(Join-Path $work 'skill.json')"
  }

  Write-Host "==> Updating interaction model (en-GB)"
  ask smapi set-interaction-model --skill-id $SkillId --stage development --locale en-GB `
    --interaction-model "file://$(Join-Path $work 'interactionModels/custom/en-GB.json')"

  if (-not $SkipAccountLinking) {
    $clientId = $env:ALEXA_OAUTH_CLIENT_ID
    $clientSecret = $env:ALEXA_OAUTH_CLIENT_SECRET
    if (-not $clientId -or -not $clientSecret) {
      Write-Host "==> Reading Alexa OAuth client from Secrets Manager (secret-foodmgr-alexa-oauth-$Env)"
      $sec = (aws secretsmanager get-secret-value --region $region --secret-id "secret-foodmgr-alexa-oauth-$Env" --query SecretString --output text) | ConvertFrom-Json
      $clientId = $sec.client_id; $clientSecret = $sec.client_secret
    }
    $al = Get-Content (Join-Path $pkg 'accountLinking.json') -Raw
    $al = $al.Replace('${API_BASE_URL}', $ApiBaseUrl.TrimEnd('/')).Replace('${ALEXA_OAUTH_CLIENT_ID}', $clientId).Replace('${ALEXA_OAUTH_CLIENT_SECRET}', $clientSecret)
    Set-Content (Join-Path $work 'accountLinking.json') $al -Encoding utf8
    Write-Host "==> Updating account linking -> $ApiBaseUrl"
    ask smapi update-account-linking-info --skill-id $SkillId --stage development `
      --account-linking-request "file://$(Join-Path $work 'accountLinking.json')"
  }

  Write-Host "==> Done ($Env skill $SkillId)."
}
finally {
  Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
