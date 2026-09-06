<#
.SYNOPSIS
  Populate AWS Secrets Manager for one environment from the current Azure App Service config.

.DESCRIPTION
  Moves the real OAuth client secrets (Google + Alexa account-linking) from the live Azure
  app into Secrets Manager. Run by the maintainer — these values must not pass through
  Terraform state, CI, or an agent.

  The Terraform stack for <Env> must already be applied (the secret containers must exist).

.PARAMETER Env
  dev | prod. dev can reuse prod's OAuth clients (same Google/Alexa app) — that's fine for
  testing; swap in dev-specific values later if you ever register separate clients.

.EXAMPLE
  .\infra\scripts\push-secrets.ps1 -Env dev
#>
param(
  [Parameter(Mandatory)][ValidateSet('dev', 'prod')][string]$Env
)

# NOT 'Stop': az and aws are native commands whose stderr (warnings) would otherwise abort us.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$AzResourceGroup = 'rg-foodmanager-prod-uksouth'
$AzApp = 'app-foodmanager-prod-42pt3vaj7pm3u'
$Region = 'eu-west-1'

function Invoke-Native {
  # Keeps stdout clean (JSON etc.) — stderr goes to a temp file, surfaced only on failure.
  param([string]$Exe, [string[]]$Args)
  $errFile = New-TemporaryFile
  try {
    $out = (& $Exe @Args 2>$errFile.FullName) -join "`n"
    $code = $LASTEXITCODE
    $err = Get-Content $errFile.FullName -Raw
  }
  finally { Remove-Item $errFile.FullName -Force -ErrorAction SilentlyContinue }
  return [pscustomobject]@{ Ok = ($code -eq 0); Output = $out; Err = $err }
}

Write-Host "==> Reading OAuth config from Azure App Service $AzApp"
$r = Invoke-Native az @('webapp', 'config', 'appsettings', 'list', '-g', $AzResourceGroup, '-n', $AzApp, '-o', 'json')
if (-not $r.Ok) { throw "az webapp config appsettings list failed:`n$($r.Err)`n$($r.Output)" }

$settings = @{}
($r.Output | ConvertFrom-Json) | ForEach-Object { $settings[$_.name] = $_.value }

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
