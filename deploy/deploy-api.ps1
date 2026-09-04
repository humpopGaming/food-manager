<#
.SYNOPSIS
  Builds and deploys FoodManager.Api to Azure App Service (Linux), wiring it into the
  existing appi-foodmanager-prod-uksouth Application Insights component.

.DESCRIPTION
  Idempotent: safe to re-run. Infrastructure (App Service Plan + Web App) is declared in
  deploy/main.bicep and applied via `az deployment group create`; this script then builds,
  publishes, zips, and deploys the app itself. OAuth client secrets are resolved (env var >
  already-deployed value > interactive prompt) and passed to the Bicep deployment as secure
  parameters — never hardcoded in this script or the template — so a redeploy without new
  values just re-applies whatever was already configured, rather than requiring them every time.

.PARAMETER ResourceGroupName
  Existing resource group this project's resources already live in.

.PARAMETER Location
  Azure region for the new App Service Plan/Web App. Defaults to West Europe — this
  subscription currently has no compute quota in UK South (where the existing App Insights
  component lives), only West Europe. Cross-region telemetry wiring works fine regardless;
  re-run with -Location once a UK South quota increase is granted, if you'd rather keep
  everything in one region.

.PARAMETER SkuName
  App Service Plan SKU. Defaults to B1 (Basic, ~£13/mo) — the live production tier, chosen for
  Always On (no cold starts). Pass F1 to go back to the free tier and accept its tradeoff (idles
  after ~20 min, cold-starts on the next request) — note that shrinking a live B1 plan to F1
  requires first disabling Always On on the site (`az webapp config set --always-on false`);
  ARM rejects the plan downgrade otherwise.

.PARAMETER SkipAppSettings
  Don't interactively prompt for any OAuth secret that isn't resolvable from an env var or
  the already-deployed value — leave it as an empty string instead. Useful for a quick
  code-only redeploy when secrets are already configured on the Web App.

.EXAMPLE
  ./deploy/deploy-api.ps1
  Deploys with all defaults, prompting for any OAuth secrets not already set as env vars
  or already configured on the Web App from a previous run.

.EXAMPLE
  $env:GOOGLE_CLIENT_ID = "..."; $env:GOOGLE_CLIENT_SECRET = "..."
  $env:ALEXA_OAUTH_CLIENT_ID = "..."; $env:ALEXA_OAUTH_CLIENT_SECRET = "..."; $env:ALEXA_SKILL_ID = "..."
  ./deploy/deploy-api.ps1
  Deploys non-interactively (e.g. from CI) using secrets from environment variables.
#>

[CmdletBinding()]
param(
    [string]$ResourceGroupName = "rg-foodmanager-prod-uksouth",
    [string]$Location = "westeurope",
    [string]$SkuName = "B1",
    [switch]$SkipAppSettings
)

$repoRoot = Split-Path $PSScriptRoot -Parent

# Not "Stop": Windows PowerShell 5.1 treats any stderr line from a native command (even a
# harmless az CLI notice like "a new Bicep release is available") as a terminating error when
# ErrorActionPreference is Stop, aborting before the script's own $LASTEXITCODE checks below
# ever run. Real failures are still caught explicitly via those checks after each az/dotnet call.
$ErrorActionPreference = "Continue"

function Resolve-SecretValue {
    param(
        [Parameter(Mandatory)][string]$EnvVarName,
        [Parameter(Mandatory)][string]$PromptLabel,
        [string]$ExistingValue,
        [switch]$AsPlainText,
        [switch]$SkipPrompt
    )
    $envValue = [System.Environment]::GetEnvironmentVariable($EnvVarName)
    if (![string]::IsNullOrWhiteSpace($envValue)) {
        return $envValue
    }
    if (![string]::IsNullOrWhiteSpace($ExistingValue)) {
        return $ExistingValue
    }
    if ($SkipPrompt) {
        return ""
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

Write-Host "Ensuring resource group '$ResourceGroupName' exists..." -ForegroundColor Cyan
$rgExists = az group exists --name $ResourceGroupName
if ($rgExists -eq "false") {
    az group create --name $ResourceGroupName --location $Location --output none
} else {
    # Resource group already exists — its own location is fixed at creation time and
    # can't be changed via `az group create` (Azure rejects a location mismatch outright).
    # The child resources (App Service Plan/Web App) still deploy to $Location via the
    # Bicep template's own `location` param below, regardless of the resource group's.
    Write-Host "  Resource group already exists — skipping creation (location is immutable once set)." -ForegroundColor DarkGray
}

# ── OAuth secrets (resolved BEFORE the Bicep deploy, passed as parameters) ────
#
# These are declared as secure parameters in main.bicep itself, not applied via a
# separate `az webapp config appsettings set` step afterward — nested resource
# properties like siteConfig.appSettings are replaced wholesale on every
# `az deployment group create`, so anything set out-of-band and left undeclared in
# the template gets silently wiped on the next redeploy. Resolving in this order
# (env var > already-deployed value > interactive prompt) means a redeploy with no
# new values just re-applies whatever was already there, matching the old
# "leave existing settings as-is" behavior but in a way that survives redeploys.

Write-Host "Resolving OAuth secrets..." -ForegroundColor Cyan
$existingWebAppName = az webapp list --resource-group $ResourceGroupName --query "[0].name" --output tsv
$existingAppSettings = @{}
if (![string]::IsNullOrWhiteSpace($existingWebAppName)) {
    $settingsJson = az webapp config appsettings list `
        --resource-group $ResourceGroupName --name $existingWebAppName --output json | ConvertFrom-Json
    foreach ($setting in $settingsJson) {
        $existingAppSettings[$setting.name] = $setting.value
    }
}

$googleClientId = Resolve-SecretValue -EnvVarName "GOOGLE_CLIENT_ID" -PromptLabel "Google OAuth Web client ID" `
    -ExistingValue $existingAppSettings["GoogleSignIn__ClientId"] -AsPlainText -SkipPrompt:$SkipAppSettings
$googleClientSecret = Resolve-SecretValue -EnvVarName "GOOGLE_CLIENT_SECRET" -PromptLabel "Google OAuth Web client secret" `
    -ExistingValue $existingAppSettings["GoogleSignIn__ClientSecret"] -SkipPrompt:$SkipAppSettings
$alexaOAuthClientId = Resolve-SecretValue -EnvVarName "ALEXA_OAUTH_CLIENT_ID" -PromptLabel "Alexa account-linking client ID" `
    -ExistingValue $existingAppSettings["Alexa__OAuthClientId"] -AsPlainText -SkipPrompt:$SkipAppSettings
$alexaOAuthClientSecret = Resolve-SecretValue -EnvVarName "ALEXA_OAUTH_CLIENT_SECRET" -PromptLabel "Alexa account-linking client secret" `
    -ExistingValue $existingAppSettings["Alexa__OAuthClientSecret"] -SkipPrompt:$SkipAppSettings
$alexaSkillId = Resolve-SecretValue -EnvVarName "ALEXA_SKILL_ID" -PromptLabel "Alexa Skill ID (amzn1.ask.skill....)" `
    -ExistingValue $existingAppSettings["Alexa__SkillId"] -AsPlainText -SkipPrompt:$SkipAppSettings

$bicepParams = @(
    "location=$Location", "skuName=$SkuName",
    "googleClientId=$googleClientId", "googleClientSecret=$googleClientSecret",
    "alexaOAuthClientId=$alexaOAuthClientId", "alexaOAuthClientSecret=$alexaOAuthClientSecret",
    "alexaSkillId=$alexaSkillId"
)

# ── Infrastructure (Bicep) ────────────────────────────────────────────────────

Write-Host "Validating Bicep template..." -ForegroundColor Cyan
az deployment group validate `
    --resource-group $ResourceGroupName `
    --template-file (Join-Path $PSScriptRoot "main.bicep") `
    --parameters $bicepParams `
    --output none
if ($LASTEXITCODE -ne 0) { Write-Error "Bicep validation failed."; exit 1 }

Write-Host "Deploying infrastructure (App Service Plan + Web App)..." -ForegroundColor Cyan
$deployment = az deployment group create `
    --resource-group $ResourceGroupName `
    --template-file (Join-Path $PSScriptRoot "main.bicep") `
    --parameters $bicepParams `
    --query "properties.outputs" `
    --output json | ConvertFrom-Json
if ($LASTEXITCODE -ne 0) { Write-Error "Infrastructure deployment failed."; exit 1 }

$webAppName = $deployment.webAppName.value
$defaultHostName = $deployment.defaultHostName.value
Write-Host "Web App: $webAppName (https://$defaultHostName)" -ForegroundColor Green

# ── Build & publish ───────────────────────────────────────────────────────────

$publishDir = Join-Path $repoRoot "publish/api"
$zipPath = Join-Path $repoRoot "publish/api.zip"

if (Test-Path $publishDir) { Remove-Item $publishDir -Recurse -Force }
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }

Write-Host "Publishing FoodManager.Api (Release)..." -ForegroundColor Cyan
dotnet publish (Join-Path $repoRoot "src/FoodManager.Api/FoodManager.Api.csproj") -c Release -o $publishDir --self-contained false
if ($LASTEXITCODE -ne 0) { Write-Error "dotnet publish failed."; exit 1 }

Write-Host "Zipping publish output..." -ForegroundColor Cyan
# Not Compress-Archive: both it and .NET Framework's ZipFile.CreateFromDirectory (which Windows
# PowerShell 5.1 uses under the hood) bake in backslashes as literal characters in zip entry names
# on Windows, instead of normalizing to forward slashes. Linux doesn't treat backslash as a path
# separator, so nested entries like runtimes\linux-x64\native\libe_sqlite3.so extract as a single
# oddly-named file rather than the nested directory structure the app actually needs — this is
# exactly what broke SQLite on first deploy (DllNotFoundException: e_sqlite3, "No such file or
# directory" despite the file genuinely being in the zip). Build entries manually instead, with
# forward slashes explicit.
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$resolvedPublishDir = (Resolve-Path $publishDir).Path
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    Get-ChildItem -Path $resolvedPublishDir -Recurse -File | ForEach-Object {
        $relativePath = $_.FullName.Substring($resolvedPublishDir.Length + 1).Replace([System.IO.Path]::DirectorySeparatorChar, '/')
        [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $relativePath, [System.IO.Compression.CompressionLevel]::Optimal) | Out-Null
    }
} finally {
    $zip.Dispose()
}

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
Write-Host "  - If any OAuth secret was left empty above (-SkipAppSettings with no env var set),"
Write-Host "    set the matching env var (GOOGLE_CLIENT_ID/SECRET, ALEXA_OAUTH_CLIENT_ID/SECRET, ALEXA_SKILL_ID)"
Write-Host "    and re-run ./deploy/deploy-api.ps1 — setting it directly via 'az webapp config appsettings set'"
Write-Host "    would just get wiped again by the next Bicep redeploy."
