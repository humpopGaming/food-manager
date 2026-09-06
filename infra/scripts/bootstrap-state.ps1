<#
.SYNOPSIS
  One-time bootstrap of the Terraform remote-state backend + GitHub OIDC provider (spec 013).

.DESCRIPTION
  Chicken-and-egg: Terraform can't manage the S3 bucket + DynamoDB lock table it stores its
  own state in. Create them once here, then `terraform init -backend-config=backend-<env>.hcl`.
  Also registers the account-global GitHub Actions OIDC provider that both envs' deploy roles
  trust (infra/iam.tf reads it via a data source).

  Idempotent — safe to re-run; skips anything that already exists.

  Requires: AWS CLI authenticated with permission to create S3 buckets, DynamoDB tables, and
  an IAM OIDC provider. (PowerShell 5.1 or 7.)
#>
[CmdletBinding()]
param(
  [string]$Region = 'eu-west-1',
  [string]$Bucket = 's3-foodmgr-tfstate',
  [string]$LockTable = 'ddb-foodmgr-tflock'
)

$ErrorActionPreference = 'Stop'
Write-Host "==> Region: $Region"

# Native AWS CLI calls: check exit code, keep stderr out of the PowerShell error stream.
function Test-AwsSuccess { param([scriptblock]$Cmd) & $Cmd 2>$null | Out-Null; return ($LASTEXITCODE -eq 0) }

# ── S3 state bucket ─────────────────────────────────────────────────────────────
if (Test-AwsSuccess { aws s3api head-bucket --bucket $Bucket }) {
  Write-Host "==> S3 bucket $Bucket already exists - skipping"
}
else {
  Write-Host "==> Creating S3 bucket $Bucket"
  aws s3api create-bucket --bucket $Bucket --region $Region `
    --create-bucket-configuration "LocationConstraint=$Region" | Out-Null

  aws s3api put-bucket-versioning --bucket $Bucket `
    --versioning-configuration "Status=Enabled" | Out-Null

  aws s3api put-bucket-encryption --bucket $Bucket `
    --server-side-encryption-configuration 'Rules=[{ApplyServerSideEncryptionByDefault={SSEAlgorithm=AES256}}]' | Out-Null

  aws s3api put-public-access-block --bucket $Bucket `
    --public-access-block-configuration 'BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true' | Out-Null
}

# ── DynamoDB lock table ────────────────────────────────────────────────────────
if (Test-AwsSuccess { aws dynamodb describe-table --table-name $LockTable --region $Region }) {
  Write-Host "==> DynamoDB lock table $LockTable already exists - skipping"
}
else {
  Write-Host "==> Creating DynamoDB lock table $LockTable"
  aws dynamodb create-table --table-name $LockTable --region $Region `
    --attribute-definitions "AttributeName=LockID,AttributeType=S" `
    --key-schema "AttributeName=LockID,KeyType=HASH" `
    --billing-mode PAY_PER_REQUEST | Out-Null
  aws dynamodb wait table-exists --table-name $LockTable --region $Region
}

# ── GitHub Actions OIDC provider (account-global singleton) ─────────────────────
$acct = (aws sts get-caller-identity --query Account --output text).Trim()
$oidcArn = "arn:aws:iam::${acct}:oidc-provider/token.actions.githubusercontent.com"
if (Test-AwsSuccess { aws iam get-open-id-connect-provider --open-id-connect-provider-arn $oidcArn }) {
  Write-Host "==> GitHub OIDC provider already exists - skipping"
}
else {
  Write-Host "==> Creating GitHub Actions OIDC provider"
  aws iam create-open-id-connect-provider `
    --url "https://token.actions.githubusercontent.com" `
    --client-id-list "sts.amazonaws.com" `
    --thumbprint-list "6938fd4d98bab03faadb97b34396831e3780aea1" "1c58a3a8518e8759bf075b76b750d4f2df264fcd" | Out-Null
}

Write-Host ""
Write-Host "==> Done. Next: cd infra; terraform init -backend-config=backend-dev.hcl"
