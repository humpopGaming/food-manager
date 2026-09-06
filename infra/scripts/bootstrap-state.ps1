<#
.SYNOPSIS
  One-time bootstrap of the Terraform remote-state backend + GitHub OIDC provider (spec 013).

.DESCRIPTION
  Chicken-and-egg: Terraform can't manage the S3 bucket + DynamoDB lock table it stores its
  own state in. Create them once here, then `terraform init -backend-config=backend-<env>.hcl`.
  Also registers the account-global GitHub Actions OIDC provider that both envs' deploy roles
  trust (infra/iam.tf reads it via a data source).

  ONE-OFF. Never runs in the deploy pipeline. Idempotent - safe to re-run; skips what exists.

  Requires: AWS CLI authenticated with permission to create S3 buckets, DynamoDB tables, and
  an IAM OIDC provider. Works on PowerShell 5.1 and 7.
#>
[CmdletBinding()]
param(
  [string]$Region = 'eu-west-1',
  [string]$Bucket = 's3-foodmgr-tfstate',
  [string]$LockTable = 'ddb-foodmgr-tflock'
)

# NOT 'Stop': native aws stderr on PowerShell 5.1 gets wrapped as a NativeCommandError and
# would abort the script even on the expected "not found" probes. We check $LASTEXITCODE by hand.
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

function Invoke-Aws {
  <# Runs `aws @AwsArgs`, swallowing stderr into the returned object. Never throws. #>
  param([Parameter(ValueFromRemainingArguments)][string[]]$AwsArgs)
  $out = & aws @AwsArgs 2>&1 | ForEach-Object { "$_" }
  return [pscustomobject]@{ Ok = ($LASTEXITCODE -eq 0); Code = $LASTEXITCODE; Output = ($out -join "`n") }
}

function Assert-Aws {
  <# Like Invoke-Aws but throws (with the AWS error text) if the call failed. #>
  param([Parameter(ValueFromRemainingArguments)][string[]]$AwsArgs)
  $r = Invoke-Aws @AwsArgs
  if (-not $r.Ok) { throw "aws $($AwsArgs -join ' ')`n$($r.Output)" }
  return $r.Output
}

Write-Host "==> Region: $Region"
$acct = (Assert-Aws sts get-caller-identity --query Account --output text).Trim()
Write-Host "==> AWS account: $acct"

# -- S3 state bucket -------------------------------------------------------------
if ((Invoke-Aws s3api head-bucket --bucket $Bucket).Ok) {
  Write-Host "==> S3 bucket $Bucket already exists - skipping"
}
else {
  Write-Host "==> Creating S3 bucket $Bucket"
  Assert-Aws s3api create-bucket --bucket $Bucket --region $Region `
    --create-bucket-configuration "LocationConstraint=$Region" | Out-Null
  Assert-Aws s3api put-bucket-versioning --bucket $Bucket `
    --versioning-configuration "Status=Enabled" | Out-Null
  Assert-Aws s3api put-bucket-encryption --bucket $Bucket `
    --server-side-encryption-configuration 'Rules=[{ApplyServerSideEncryptionByDefault={SSEAlgorithm=AES256}}]' | Out-Null
  Assert-Aws s3api put-public-access-block --bucket $Bucket `
    --public-access-block-configuration 'BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true' | Out-Null
  Write-Host "    versioning + AES256 encryption + public-access block enabled"
}

# -- DynamoDB lock table --------------------------------------------------------
if ((Invoke-Aws dynamodb describe-table --table-name $LockTable --region $Region).Ok) {
  Write-Host "==> DynamoDB lock table $LockTable already exists - skipping"
}
else {
  Write-Host "==> Creating DynamoDB lock table $LockTable"
  Assert-Aws dynamodb create-table --table-name $LockTable --region $Region `
    --attribute-definitions "AttributeName=LockID,AttributeType=S" `
    --key-schema "AttributeName=LockID,KeyType=HASH" `
    --billing-mode PAY_PER_REQUEST | Out-Null
  Assert-Aws dynamodb wait table-exists --table-name $LockTable --region $Region | Out-Null
}

# -- GitHub Actions OIDC provider (account-global singleton) ---------------------
$oidcArn = "arn:aws:iam::${acct}:oidc-provider/token.actions.githubusercontent.com"
if ((Invoke-Aws iam get-open-id-connect-provider --open-id-connect-provider-arn $oidcArn).Ok) {
  Write-Host "==> GitHub OIDC provider already exists - skipping"
}
else {
  Write-Host "==> Creating GitHub Actions OIDC provider"
  Assert-Aws iam create-open-id-connect-provider `
    --url "https://token.actions.githubusercontent.com" `
    --client-id-list "sts.amazonaws.com" `
    --thumbprint-list "6938fd4d98bab03faadb97b34396831e3780aea1" "1c58a3a8518e8759bf075b76b750d4f2df264fcd" | Out-Null
}

Write-Host ""
Write-Host "==> Done. Next: cd infra; terraform init -backend-config=backend-dev.hcl"
