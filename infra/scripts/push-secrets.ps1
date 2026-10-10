<#
.SYNOPSIS
  Populate AWS Secrets Manager for one environment from the current Azure App Service config.

.DESCRIPTION
  Moves the real OAuth client secrets (Google + Alexa account-linking) from the live Azure
  app into Secrets Manager. Run by the maintainer - these values must not pass through
  Terraform state, CI, or an agent.

  The Terraform stack for <Env> must already be applied (the secret containers must exist).

.PARAMETER SignIn
  Push only the spec 030 sign-in secrets instead: Microsoft and Amazon (Login with Amazon) from
  the environment variables MICROSOFT_CLIENT_ID / MICROSOFT_CLIENT_SECRET and AMAZON_LWA_CLIENT_ID /
  AMAZON_LWA_CLIENT_SECRET (a missing pair is skipped, leaving that method unavailable), and the
  email-code HMAC key (generated if there is none yet). Nothing is read from Azure.

.PARAMETER Env
  dev | prod. dev can reuse prod's OAuth clients (same Google/Alexa app) - that's fine for
  testing; swap in dev-specific values later if you ever register separate clients.

.EXAMPLE
  .\infra\scripts\push-secrets.ps1 -Env dev
#>
param(
  [Parameter(Mandatory)][ValidateSet('dev', 'prod')][string]$Env,
  [switch]$SignIn
)

# NOT 'Stop': az and aws are native commands whose stderr (warnings) would otherwise abort us.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$AzResourceGroup = 'rg-foodmanager-prod-uksouth'
$AzApp = 'app-foodmanager-prod-42pt3vaj7pm3u'
$Region = 'eu-west-1'

function Invoke-Native {
  # PS 5.1: native stdout comes through as strings, stderr as ErrorRecords. Split by type
  # so JSON on stdout is never polluted by az/aws warnings on stderr.
  param([string]$Exe, [string[]]$CmdArgs)
  $raw = & $Exe @CmdArgs 2>&1
  $code = $LASTEXITCODE
  $out = ($raw | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n"
  $err = ($raw | Where-Object { $_ -is [System.Management.Automation.ErrorRecord] } | ForEach-Object { "$_" }) -join "`n"
  return [pscustomobject]@{ Ok = ($code -eq 0); Output = $out; Err = $err }
}

function Set-SecretValue([string]$secretId, [hashtable]$payload) {
  $tmp = New-TemporaryFile
  try {
    [System.IO.File]::WriteAllText($tmp.FullName, ($payload | ConvertTo-Json -Compress),
      (New-Object System.Text.UTF8Encoding($false)))
    $fileUri = 'file://' + ($tmp.FullName -replace '\\', '/')
    Write-Host "==> Writing $secretId"
    $res = Invoke-Native aws @('secretsmanager', 'put-secret-value', '--region', $Region,
      '--secret-id', $secretId, '--secret-string', $fileUri)
    if (-not $res.Ok) { throw "put-secret-value failed for ${secretId}:`n$($res.Err)`n$($res.Output)" }
  }
  finally { Remove-Item $tmp.FullName -Force -ErrorAction SilentlyContinue }
}

if ($SignIn) {
  if ($env:MICROSOFT_CLIENT_ID -and $env:MICROSOFT_CLIENT_SECRET) {
    Set-SecretValue "secret-foodmgr-microsoft-oauth-$Env" @{ client_id = $env:MICROSOFT_CLIENT_ID; client_secret = $env:MICROSOFT_CLIENT_SECRET }
  } else { Write-Host '==> Skipping Microsoft (MICROSOFT_CLIENT_ID / MICROSOFT_CLIENT_SECRET not set)' }
  if ($env:AMAZON_LWA_CLIENT_ID -and $env:AMAZON_LWA_CLIENT_SECRET) {
    Set-SecretValue "secret-foodmgr-amazon-lwa-$Env" @{ client_id = $env:AMAZON_LWA_CLIENT_ID; client_secret = $env:AMAZON_LWA_CLIENT_SECRET }
  } else { Write-Host '==> Skipping Amazon (AMAZON_LWA_CLIENT_ID / AMAZON_LWA_CLIENT_SECRET not set)' }
  $existing = Invoke-Native aws @('secretsmanager', 'get-secret-value', '--region', $Region, '--secret-id', "secret-foodmgr-email-code-hmac-$Env")
  if ($existing.Ok) {
    Write-Host '==> Email-code HMAC key already set; leaving it (rotating it invalidates codes in flight)'
  } else {
    $bytes = New-Object byte[] 32
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    Set-SecretValue "secret-foodmgr-email-code-hmac-$Env" @{ hmac_key = ([System.BitConverter]::ToString($bytes) -replace '-', '').ToLower() }
  }
  Write-Host "==> Done (sign-in secrets for env=$Env). The API reads them on its next cold start."
  return
}

Write-Host "==> Reading OAuth config from Azure App Service $AzApp"
$r = Invoke-Native az @('webapp', 'config', 'appsettings', 'list', '-g', $AzResourceGroup, '-n', $AzApp, '-o', 'json', '--only-show-errors')
if (-not $r.Ok) { throw "az webapp config appsettings list failed:`n$($r.Err)`n$($r.Output)" }

# az can prepend a first-run "Welcome to the cool new Azure CLI!" banner to stdout. The
# `-o json` array output begins with a line that is exactly "[" - parse from there.
$lines = $r.Output -split "`r?`n"
$start = 0
for ($i = 0; $i -lt $lines.Count; $i++) {
  if ($lines[$i].Trim() -in @('[', '{')) { $start = $i; break }
}
$jsonText = ($lines[$start..($lines.Count - 1)] -join "`n")
try { $parsed = $jsonText | ConvertFrom-Json }
catch { throw "Could not parse az output as JSON. Raw output:`n$($r.Output)" }

$settings = @{}
$parsed | ForEach-Object { $settings[$_.name] = $_.value }

function Get-Setting([string]$name) {
  $v = $settings[$name]
  if ([string]::IsNullOrWhiteSpace($v)) { throw "Azure setting '$name' is missing or empty." }
  return $v
}

$googleId = Get-Setting 'GoogleSignIn__ClientId'
$googleSecret = Get-Setting 'GoogleSignIn__ClientSecret'
$alexaId = Get-Setting 'Alexa__OAuthClientId'
$alexaSecret = Get-Setting 'Alexa__OAuthClientSecret'

function Set-Secret([string]$secretId, [hashtable]$payload) {
  $tmp = New-TemporaryFile
  try {
    # UTF-8 no BOM; aws-cli reads it via file:// (forward slashes so Windows paths parse).
    [System.IO.File]::WriteAllText($tmp.FullName, ($payload | ConvertTo-Json -Compress),
      (New-Object System.Text.UTF8Encoding($false)))
    $fileUri = 'file://' + ($tmp.FullName -replace '\\', '/')
    Write-Host "==> Writing $secretId"
    $res = Invoke-Native aws @('secretsmanager', 'put-secret-value', '--region', $Region,
      '--secret-id', $secretId, '--secret-string', $fileUri)
    if (-not $res.Ok) { throw "put-secret-value failed for ${secretId}:`n$($res.Err)`n$($res.Output)" }
  }
  finally { Remove-Item $tmp.FullName -Force -ErrorAction SilentlyContinue }
}

Set-Secret "secret-foodmgr-google-oauth-$Env" @{ client_id = $googleId; client_secret = $googleSecret }
Set-Secret "secret-foodmgr-alexa-oauth-$Env"  @{ client_id = $alexaId;  client_secret = $alexaSecret }

Write-Host ""
Write-Host "==> Done. Both secrets populated for env=$Env."
