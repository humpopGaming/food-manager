<#
.SYNOPSIS
  Build, package and deploy the three Lambda functions to an environment using your
  LOCAL AWS credentials. For dev iteration and the first prod deploy; routine prod
  redeploys should go through .github/workflows/deploy-aws.yml (OIDC, no local creds).

.PARAMETER Env
  dev | prod

.PARAMETER Canary
  Shift API traffic via CodeDeploy canary instead of moving the `live` alias immediately.
  Requires infra/ applied (CodeDeploy app + group). Default: immediate (fine for dev and
  the very first prod deploy off the placeholder).

.PARAMETER SkipTests
  Skip `dotnet test` (not recommended).
#>
param(
  [Parameter(Mandatory)][ValidateSet('dev', 'prod')][string]$Env,
  [switch]$Canary,
  [switch]$SkipTests
)
$ErrorActionPreference = 'Stop'
$repo = Resolve-Path "$PSScriptRoot/../.."
$region = 'eu-west-1'
Set-Location $repo

if (-not $SkipTests) {
  Write-Host "==> dotnet test"
  dotnet test tests/FoodManager.Api.Tests -c Release --nologo
  if ($LASTEXITCODE) { throw "tests failed" }
}

New-Item -ItemType Directory -Path artifacts -Force | Out-Null
foreach ($p in @('FoodManager.Api', 'FoodManager.AlexaLambda', 'FoodManager.SmokeTest')) {
  $zip = "artifacts/$($p.ToLower().Replace('foodmanager.','')).zip"
  Write-Host "==> package $p -> $zip"
  dotnet lambda package --project-location "src/$p" --output-package $zip
  if ($LASTEXITCODE) { throw "package $p failed" }
}

function Deploy-Fn($name, $zip, $publish) {
  $args = @('lambda', 'update-function-code', '--function-name', $name, '--zip-file', "fileb://$zip", '--region', $region)
  if ($publish) { $args += '--publish' }
  Write-Host "==> update-function-code $name"
  aws @args --query 'Version' --output text
}

Deploy-Fn "lambda-foodmgr-alexa-$Env-euw1" "artifacts/alexalambda.zip" $true | Out-Null
Deploy-Fn "lambda-foodmgr-smoke-$Env-euw1" "artifacts/smoketest.zip"  $true | Out-Null

$fn = "lambda-foodmgr-api-$Env-euw1"
$newVersion = (Deploy-Fn $fn "artifacts/api.zip" $true).Trim()
Write-Host "==> $fn published version $newVersion"

if ($Canary) {
  $current = (aws lambda get-alias --function-name $fn --name live --region $region --query FunctionVersion --output text).Trim()
  $appspec = (@{ version = 0.0; Resources = @(@{ myfn = @{ Type = 'AWS::Lambda::Function'; Properties = @{ Name = $fn; Alias = 'live'; CurrentVersion = $current; TargetVersion = $newVersion } } }) } | ConvertTo-Json -Depth 10 -Compress)
  Write-Host "==> CodeDeploy canary $current -> $newVersion"
  aws deploy create-deployment --region $region `
    --application-name "foodmgr-api-$Env" --deployment-group-name "foodmgr-api-$Env" `
    --revision "revisionType=AppSpecContent,appSpecContent={content='$appspec'}"
}
else {
  Write-Host "==> move alias live -> $newVersion"
  aws lambda update-alias --function-name $fn --name live --function-version $newVersion --region $region | Out-Null
}

Write-Host "==> smoke check"
aws lambda invoke --function-name "lambda-foodmgr-smoke-$Env-euw1" --region $region --payload '{}' artifacts/smoke-out.json | Out-Null
Get-Content artifacts/smoke-out.json
if ((Get-Content artifacts/smoke-out.json -Raw) -match '"errorType"') { throw "smoke test reported failure" }
Write-Host "==> done ($Env)"
