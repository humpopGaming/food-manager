param(
    [string]$Region = "eu-west-1",
    [string]$FunctionName = "food-manager-alexa-proxy",
    [string]$SkillId = "amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4",
    [string]$ApiBaseUrl = "https://app-foodmanager-prod-42pt3vaj7pm3u.azurewebsites.net"
)

$ErrorActionPreference = "Continue"
$aws = "C:\Program Files\Amazon\AWSCLIV2\aws.exe"
if (-not (Test-Path $aws)) { $aws = "aws" }

$repoRoot = Split-Path $PSScriptRoot -Parent
$lambdaDir = Join-Path $PSScriptRoot "alexa-lambda"
$zipPath = Join-Path $PSScriptRoot "alexa-lambda.zip"
$roleName = "food-manager-alexa-lambda-role"

Write-Host "Checking AWS CLI login..." -ForegroundColor Cyan
$identity = & $aws sts get-caller-identity 2>$null | ConvertFrom-Json
if (-not $identity) {
    Write-Error "Not logged in to AWS CLI. Run 'aws configure' first (needs an IAM user's Access Key ID/Secret with permissions to manage Lambda and IAM roles), then re-run this script."
    exit 1
}
Write-Host "Using AWS account: $($identity.Account)" -ForegroundColor Green

# -- IAM execution role (create if it doesn't exist) --
Write-Host "Ensuring IAM execution role '$roleName' exists..." -ForegroundColor Cyan
$roleArn = try { & $aws iam get-role --role-name $roleName --query "Role.Arn" --output text 2>$null } catch { $null }
if (-not $roleArn -or $roleArn -eq "None") {
    $trustPolicy = @'
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Principal": { "Service": "lambda.amazonaws.com" },
    "Action": "sts:AssumeRole"
  }]
}
'@
    $trustPolicyPath = Join-Path $PSScriptRoot "alexa-lambda-trust-policy.json"
    Set-Content -Path $trustPolicyPath -Value $trustPolicy -Encoding ascii

    $roleArn = & $aws iam create-role --role-name $roleName `
        --assume-role-policy-document "file://$trustPolicyPath" `
        --query "Role.Arn" --output text
    & $aws iam attach-role-policy --role-name $roleName `
        --policy-arn "arn:aws:iam::aws:policy/service-role/AWSLambdaBasicExecutionRole" | Out-Null
    Remove-Item $trustPolicyPath -Force

    Write-Host "Created role $roleArn - waiting 10s for IAM propagation..." -ForegroundColor Yellow
    Start-Sleep -Seconds 10
} else {
    Write-Host "Role already exists: $roleArn" -ForegroundColor Green
}

# -- Package the function --
Write-Host "Zipping function code..." -ForegroundColor Cyan
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Join-Path $lambdaDir "index.mjs"), "index.mjs") | Out-Null
} finally {
    $zip.Dispose()
}

# -- Create or update the function --
$existing = & $aws lambda get-function --function-name $FunctionName --region $Region 2>$null
if ($existing) {
    Write-Host "Updating existing function code..." -ForegroundColor Cyan
    & $aws lambda update-function-code --function-name $FunctionName --region $Region `
        --zip-file "fileb://$zipPath" --output json | Out-Null
    Start-Sleep -Seconds 3
    & $aws lambda update-function-configuration --function-name $FunctionName --region $Region `
        --timeout 7 --memory-size 128 `
        --environment "Variables={API_BASE_URL=$ApiBaseUrl}" --output json | Out-Null
} else {
    Write-Host "Creating new function..." -ForegroundColor Cyan
    & $aws lambda create-function --function-name $FunctionName --region $Region `
        --runtime nodejs20.x --handler index.handler --role $roleArn `
        --zip-file "fileb://$zipPath" --timeout 7 --memory-size 128 `
        --environment "Variables={API_BASE_URL=$ApiBaseUrl}" --output json | Out-Null
}

# -- Grant the Alexa Skills Kit permission to invoke it, scoped to this skill only --
Write-Host "Granting Alexa Skills Kit invoke permission..." -ForegroundColor Cyan
& $aws lambda remove-permission --function-name $FunctionName --region $Region `
    --statement-id alexa-skill-trigger 2>$null | Out-Null
& $aws lambda add-permission --function-name $FunctionName --region $Region `
    --statement-id alexa-skill-trigger --action lambda:InvokeFunction `
    --principal alexa-appkit.amazon.com --event-source-token $SkillId --output json | Out-Null

$functionArn = & $aws lambda get-function --function-name $FunctionName --region $Region --query "Configuration.FunctionArn" --output text

Remove-Item $zipPath -Force

Write-Host ""
Write-Host "Deployed Lambda ARN:" -ForegroundColor Green
Write-Host "  $functionArn" -ForegroundColor Green
Write-Host ""
Write-Host "Next step: paste this ARN into the Alexa Developer Console -> Endpoint page," -ForegroundColor Yellow
Write-Host "select 'AWS Lambda ARN', paste it into the Default Region field, Save Endpoints." -ForegroundColor Yellow
