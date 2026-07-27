<#
.SYNOPSIS
  Builds and deploys FoodManager.Api to Azure App Service (Linux), wiring it into the
  existing appi-foodmanager-prod-uksouth Application Insights component.

.DESCRIPTION
  Idempotent: safe to re-run. Infrastructure (App Service Plan + Web App) is declared in
  deploy/main.bicep and applied via `az deployment group create`; this script then builds,
  publishes, zips, and deploys the app itself, and applies the OAuth client secrets as
  App Settings (read from environment variables if present, prompted for otherwise —
  never hardcoded here or in the Bicep template).

.PARAMETER ResourceGroupName
  Existing resource group this project's resources already live in.

.PARAMETER Location
  Azure region for the new App Service Plan/Web App. Defaults to West Europe — this
  subscription currently has no compute quota in UK South (where the existing App Insights
  component lives), only West Europe. Cross-region telemetry wiring works fine regardless;
  re-run with -Location once a UK South quota increase is granted, if you'd rather keep
  everything in one region.

.PARAMETER SkuName
  App Service Plan SKU. Defaults to F1 (Free) — proving this out at zero cost, accepting F1's
  known tradeoff (idles after ~20 min, cold-starts on the next request). Pass B1 for Always On
  once it's worth the ~£13/mo.

.PARAMETER SkipAppSettings
  Skip the secret-app-settings step entirely (useful for a quick code-only redeploy once
  they're already configured).

.EXAMPLE
  ./deploy-api.ps1
  Deploys with all defaults, prompting for any OAuth secrets not already set as env vars
  or already configured on the Web App from a previous run.

.EXAMPLE
  $env:GOOGLE_CLIENT_ID = "..."; $env:GOOGLE_CLIENT_SECRET = "..."
  $env:ALEXA_OAUTH_CLIENT_ID = "..."; $env:ALEXA_OAUTH_CLIENT_SECRET = "..."; $env:ALEXA_SKILL_ID = "..."
  ./deploy-api.ps1
  Deploys non-interactively (e.g. from CI) using secrets from environment variables.
#>

[CmdletBinding()]
param(
    [string]$ResourceGroupName = "rg-foodmanager-prod-uksouth",
    [string]$Location = "westeurope",
    [string]$SkuName = "F1",
    [switch]$SkipAppSettings
)

$ErrorActionPreference = "Stop"

function Read-SecretValue {
    param(
        [Parameter(Mandatory)][string]$EnvVarName,
        [Parameter(Mandatory)][string]$PromptLabel,
        [switch]$AsPlainText
    )
    $existing = [System.Environment]::GetEnvironmentVariable($EnvVarName)
    if (![string]::IsNullOrWhiteSpace($existing)) {
        return $existing
    }
    if ($AsPlainText) {
        return Read-Host -Prompt $PromptLabel
    }
    $secure = Read-Host -Prompt $PromptLabel -AsSecureString
    return [System.Net.NetworkCredential]::new('', $secure).Password
}

# ── Preflight ─────────────────────────────────────────────────────────────────

Write-Host "Checking Azure CLI login..." -ForegroundColor Cyan
try {
    $account = az account show 2>$null | ConvertFrom-Json
} catch {
    $account = $null
}
if (-not $account) {
    Write-Host "Not logged in — launching az login..." -ForegroundColor Yellow
    az login | Out-Null
    $account = az account show | ConvertFrom-Json
}
Write-Host "Using subscription: $($account.name) ($($account.id))" -ForegroundColor Green

Write-Host "Ensuring resource group '$ResourceGroupName' exists in $Location..." -ForegroundColor Cyan
az group create --name $ResourceGroupName --location $Location --output none

# ── Infrastructure (Bicep) ────────────────────────────────────────────────────

Write-Host "Validating Bicep template..." -ForegroundColor Cyan
az deployment group validate `
    --resource-group $ResourceGroupName `
    --template-file "deploy/main.bicep" `
    --parameters location=$Location skuName=$SkuName `
    --output none
if ($LASTEXITCODE -ne 0) { Write-Error "Bicep validation failed."; exit 1 }

Write-Host "Deploying infrastructure (App Service Plan + Web App)..." -ForegroundColor Cyan
$deployment = az deployment group create `
    --resource-group $ResourceGroupName `
    --template-file "deploy/main.bicep" `
    --parameters location=$Location skuName=$SkuName `
    --query "properties.outputs" `
    --output json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { Write-Error "Infrastructure deployment failed."; exit 1 }

$webAppName = $deployment.webAppName.value
$defaultHostName = $deployment.defaultHostName.value
Write-Host "Web App: $webAppName (https://$defaultHostName)" -ForegroundColor Green

# ── OAuth secrets (App Settings — never written to the Bicep template) ───────

if (-not $SkipAppSettings) {
    Write-Host "Configuring OAuth app settings..." -ForegroundColor Cyan

    $existingSettings = az webapp config appsettings list `
        --resource-group $ResourceGroupName --name $webAppName `
        --query "[].name" --output tsv

    $secretSettings = @{
        "GoogleSignIn__ClientId"      = @{ Env = "GOOGLE_CLIENT_ID";      Prompt = "Google OAuth Web client ID";      PlainText = $true }
        "GoogleSignIn__ClientSecret"  = @{ Env = "GOOGLE_CLIENT_SECRET";  Prompt = "Google OAuth Web client secret";  PlainText = $false }
        "Alexa__OAuthClientId"        = @{ Env = "ALEXA_OAUTH_CLIENT_ID";     Prompt = "Alexa account-linking client ID";     PlainText = $true }
        "Alexa__OAuthClientSecret"    = @{ Env = "ALEXA_OAUTH_CLIENT_SECRET"; Prompt = "Alexa account-linking client secret"; PlainText = $false }
        "Alexa__SkillId"              = @{ Env = "ALEXA_SKILL_ID";        Prompt = "Alexa Skill ID (amzn1.ask.skill....)"; PlainText = $true }
    }

    $toApply = @()
    foreach ($key in $secretSettings.Keys) {
        if ($existingSettings -contains $key) {
            Write-Host "  $key already configured — leaving as-is (delete it in the portal first to force a re-prompt)." -ForegroundColor DarkGray
            continue
        }
        $cfg = $secretSettings[$key]
        $value = Read-SecretValue -EnvVarName $cfg.Env -PromptLabel $cfg.Prompt -AsPlainText:$cfg.PlainText
        if ([string]::IsNullOrWhiteSpace($value)) {
            Write-Host "  Skipping $key (no value provided) — set it manually later via 'az webapp config appsettings set'." -ForegroundColor Yellow
            continue
        }
        $toApply += "$key=$value"
    }

    if ($toApply.Count -gt 0) {
        az webapp config appsettings set `
            --resource-group $ResourceGroupName --name $webAppName `
            --settings $toApply --output none
        Write-Host "Applied $($toApply.Count) new app setting(s)." -ForegroundColor Green
    }
}

# ── Build & publish ───────────────────────────────────────────────────────────

$publishDir = Join-Path $PSScriptRoot "publish/api"
$zipPath = Join-Path $PSScriptRoot "publish/api.zip"

if (Test-Path $publishDir) { Remove-Item $publishDir -Recurse -Force }
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

Write-Host "Publishing FoodManager.Api (Release)..." -ForegroundColor Cyan
dotnet publish "src/FoodManager.Api/FoodManager.Api.csproj" -c Release -o $publishDir --self-contained false
if ($LASTEXITCODE -ne 0) { Write-Error "dotnet publish failed."; exit 1 }

Write-Host "Zipping publish output..." -ForegroundColor Cyan
Compress-Archive -Path "$publishDir/*" -DestinationPath $zipPath -Force

# ── Deploy code ────────────────────────────────────────────────────────────────

Write-Host "Deploying to $webAppName..." -ForegroundColor Cyan
az webapp deploy `
    --resource-group $ResourceGroupName --name $webAppName `
    --src-path $zipPath --type zip `
    --output none
if ($LASTEXITCODE -ne 0) { Write-Error "Deployment failed."; exit 1 }

Remove-Item $publishDir -Recurse -Force
Remove-Item $zipPath -Force

# ── Done ───────────────────────────────────────────────────────────────────────

Write-Host ""
Write-Host "Deployed: https://$defaultHostName" -ForegroundColor Green
Write-Host ""
Write-Host "Next steps:" -ForegroundColor Yellow
Write-Host "  - Point your Google Cloud OAuth Web client's authorized redirect URI at:"
Write-Host "      https://$defaultHostName/oauth/google-callback"
Write-Host "  - Point your Alexa skill's Account Linking URIs at:"
Write-Host "      Authorization URI: https://$defaultHostName/oauth/authorize"
Write-Host "      Access Token URI:  https://$defaultHostName/oauth/token"
Write-Host "  - If any app settings were skipped above, set them with:"
Write-Host "      az webapp config appsettings set --resource-group $ResourceGroupName --name $webAppName --settings KEY=VALUE"
