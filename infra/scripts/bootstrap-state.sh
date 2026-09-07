#!/usr/bin/env bash
# One-time bootstrap of the Terraform remote-state backend (spec 013).
#
# Chicken-and-egg: Terraform can't manage the S3 bucket + DynamoDB lock table it stores
# its own state in. Create them once here, then `terraform init -backend-config=backend-<env>.hcl`.
# Idempotent — safe to re-run; skips anything that already exists.
#
# Requires: aws CLI authenticated with permission to create S3 buckets + DynamoDB tables.
set -euo pipefail

REGION="eu-west-1"
BUCKET="s3-foodmgr-tfstate"
LOCK_TABLE="ddb-foodmgr-tflock"

echo "==> Region: $REGION"

if aws s3api head-bucket --bucket "$BUCKET" 2>/dev/null; then
  echo "==> S3 bucket $BUCKET already exists — skipping"
else
  echo "==> Creating S3 bucket $BUCKET"
  aws s3api create-bucket --bucket "$BUCKET" --region "$REGION" \
    --create-bucket-configuration LocationConstraint="$REGION"
  aws s3api put-bucket-versioning --bucket "$BUCKET" \
    --versioning-configuration Status=Enabled
  aws s3api put-bucket-encryption --bucket "$BUCKET" \
    --server-side-encryption-configuration '{"Rules":[{"ApplyServerSideEncryptionByDefault":{"SSEAlgorithm":"AES256"}}]}'
  aws s3api put-public-access-block --bucket "$BUCKET" \
    --public-access-block-configuration BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
fi

if aws dynamodb describe-table --table-name "$LOCK_TABLE" --region "$REGION" >/dev/null 2>&1; then
  echo "==> DynamoDB lock table $LOCK_TABLE already exists — skipping"
else
  echo "==> Creating DynamoDB lock table $LOCK_TABLE"
  aws dynamodb create-table --table-name "$LOCK_TABLE" --region "$REGION" \
    --attribute-definitions AttributeName=LockID,AttributeType=S \
    --key-schema AttributeName=LockID,KeyType=HASH \
    --billing-mode PAY_PER_REQUEST
  aws dynamodb wait table-exists --table-name "$LOCK_TABLE" --region "$REGION"
fi

# GitHub Actions OIDC provider — account-global singleton shared by every environment's
# deploy role (infra/iam.tf reads it via a data source). Created here rather than in either
# env's Terraform state so neither env owns it.
OIDC_URL="token.actions.githubusercontent.com"
OIDC_ARN="arn:aws:iam::$(aws sts get-caller-identity --query Account --output text):oidc-provider/${OIDC_URL}"
if aws iam get-open-id-connect-provider --open-id-connect-provider-arn "$OIDC_ARN" >/dev/null 2>&1; then
  echo "==> GitHub OIDC provider already exists — skipping"
else
  echo "==> Creating GitHub Actions OIDC provider"
  aws iam create-open-id-connect-provider \
    --url "https://${OIDC_URL}" \
    --client-id-list "sts.amazonaws.com" \
    --thumbprint-list "6938fd4d98bab03faadb97b34396831e3780aea1" "1c58a3a8518e8759bf075b76b750d4f2df264fcd"
fi

echo "==> Done. Next: cd infra && terraform init -backend-config=backend-dev.hcl"
