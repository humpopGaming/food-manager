# Lambda deployment-package staging bucket. The self-contained .NET 10 zips are ~53 MB —
# over Lambda's 50 MB direct-upload limit — so `update-function-code` must reference them
# in S3 rather than inline. Packages are transient: a 7-day lifecycle expiry keeps this
# from accumulating.

resource "aws_s3_bucket" "lambda_artifacts" {
  bucket = "s3-foodmgr-artifacts-${var.env}-${local.region_label}"
}

resource "aws_s3_bucket_public_access_block" "lambda_artifacts" {
  bucket                  = aws_s3_bucket.lambda_artifacts.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "lambda_artifacts" {
  bucket = aws_s3_bucket.lambda_artifacts.id
  rule {
    id     = "expire-old-packages"
    status = "Enabled"
    filter {}
    expiration { days = 7 }
    noncurrent_version_expiration { noncurrent_days = 3 }
  }
}

# The deploy role (GitHub OIDC) and your local creds both need to put objects here.
data "aws_iam_policy_document" "artifacts_put" {
  statement {
    sid       = "StageLambdaPackages"
    effect    = "Allow"
    actions   = ["s3:PutObject", "s3:GetObject"]
    resources = ["${aws_s3_bucket.lambda_artifacts.arn}/*"]
  }
}

resource "aws_iam_role_policy" "deploy_artifacts" {
  name   = "artifacts-staging"
  role   = aws_iam_role.deploy.id
  policy = data.aws_iam_policy_document.artifacts_put.json
}

output "lambda_artifacts_bucket" {
  value = aws_s3_bucket.lambda_artifacts.bucket
}
