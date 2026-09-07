<#
.SYNOPSIS
  Build, package and deploy the three Lambda functions to an environment using your LOCAL
  AWS credentials. For dev iteration and the first prod deploy; routine prod redeploys go
  through .github/workflows/deploy-aws.yml (OIDC, no local creds).

.PARAMETER Env
  dev | prod

.PARAMETER Canary
  Shift API traffic via CodeDeploy canary instead of moving the `live` alias immediately.
  prod only, once CodeDeploy is activated + `enable_canary_deploy` applied. Default: immediate.

.PARAMETER SkipTests
  Skip `dotnet test` (not recommended).

.EXAMPLE
  .\deploy\aws\deploy-code.ps1 -Env dev
#>
param(
  [Parameter(Mandatory)][ValidateSet('dev', 'prod')][string]$Env,
  [switch]$Canary,
  [switch]$SkipTests
)

# NOT 'Stop': dotnet / aws are native commands whose stderr would otherwise abort us.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$repo = (Resolve-Path "$PSScriptRoot/../..").Path
$region = 'eu-west-1'
Set-Location $repo
$env:PATH = "$HOME\.dotnet\tools;$HOME\bin;$env:PATH"   # dotnet global tools + terraform

# $CmdArgs is always ONE array - call as: Invoke-Native 'aws' @('s3','ls')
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

# -- artifacts bucket name (from terraform output) ------------------------------
Push-Location "$repo/infra"
$bucket = (Assert-Native 'terraform' @('output', '-raw', 'lambda_artifacts_bucket')).Trim()
Pop-Location
Write-Host "==> staging bucket: $bucket"

# -- tests ---------------------------------------------------------------------
if (-not $SkipTests) {
  Write-Host "==> dotnet test"
  Assert-Native 'dotnet' @('test', 'tests/FoodManager.Api.Tests', '-c', 'Release', '--nologo') | Out-Null
}

# -- package -------------------------------------------------------------------
New-Item -ItemType Directory -Path artifacts -Force | Out-Null
$zips = @{}
foreach ($p in @('FoodManager.Api', 'FoodManager.AlexaLambda', 'FoodManager.SmokeTest')) {
  $short = $p.ToLower().Replace('foodmanager.', '')
  $zip = "artifacts/$short.zip"
  Write-Host "==> package $p"
  Assert-Native 'dotnet' @('lambda', 'package', '--project-location', "src/$p", '--output-package', $zip) | Out-Null
  $zips[$short] = $zip
}

# -- deploy: upload to S3 (zips are >50MB), then update-function-code ------------
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
function Publish-Fn {
  param([string]$FnName, [string]$Zip)
  $key = "$Env/$stamp/" + [System.IO.Path]::GetFileName($Zip)
  Write-Host "==> upload $Zip -> s3://$bucket/$key"
  Assert-Native 'aws' @('s3', 'cp', $Zip, "s3://$bucket/$key", '--region', $region) | Out-Null
  Write-Host "==> update-function-code $FnName"
  $v = Assert-Native 'aws' @('lambda', 'update-function-code', '--function-name', $FnName,
    '--s3-bucket', $bucket, '--s3-key', $key, '--publish',
    '--query', 'Version', '--output', 'text', '--region', $region)
  Assert-Native 'aws' @('lambda', 'wait', 'function-updated', '--function-name', $FnName, '--region', $region) | Out-Null
  return $v.Trim()
}

Publish-Fn "lambda-foodmgr-alexa-$Env-euw1" $zips['alexalambda'] | Out-Null
Publish-Fn "lambda-foodmgr-smoke-$Env-euw1" $zips['smoketest']   | Out-Null

$apiFn = "lambda-foodmgr-api-$Env-euw1"
$newVersion = Publish-Fn $apiFn $zips['api']
Write-Host "==> $apiFn published version $newVersion"

if ($Canary) {
  $current = (Assert-Native 'aws' @('lambda', 'get-alias', '--function-name', $apiFn, '--name', 'live',
      '--query', 'FunctionVersion', '--output', 'text', '--region', $region)).Trim()
  $appspec = @{ version = 0.0; Resources = @(@{ myfn = @{ Type = 'AWS::Lambda::Function'
        Properties = @{ Name = $apiFn; Alias = 'live'; CurrentVersion = $current; TargetVersion = $newVersion }
      }
    })
  } | ConvertTo-Json -Depth 10 -Compress
  Write-Host "==> CodeDeploy canary $current -> $newVersion"
  Assert-Native 'aws' @('deploy', 'create-deployment', '--region', $region,
    '--application-name', "foodmgr-api-$Env", '--deployment-group-name', "foodmgr-api-$Env",
    '--revision', "revisionType=AppSpecContent,appSpecContent={content='$appspec'}")
}
else {
  Write-Host "==> move alias 'live' -> version $newVersion"
  Assert-Native 'aws' @('lambda', 'update-alias', '--function-name', $apiFn, '--name', 'live',
    '--function-version', $newVersion, '--region', $region) | Out-Null
}

# -- smoke check ---------------------------------------------------------------
Write-Host "==> smoke check (invoke lambda-foodmgr-smoke-$Env-euw1)"
Assert-Native 'aws' @('lambda', 'invoke', '--function-name', "lambda-foodmgr-smoke-$Env-euw1",
  '--region', $region, '--cli-binary-format', 'raw-in-base64-out', '--payload', '{}',
  'artifacts/smoke-out.json') | Out-Null
$smoke = Get-Content artifacts/smoke-out.json -Raw
Write-Host $smoke
if ($smoke -match '"errorType"') {
  Write-Warning "smoke lambda reported an error (may just be a missing SYNTHETIC_HOUSEHOLD_ID - check the message)"
}
Write-Host "==> done ($Env)"
