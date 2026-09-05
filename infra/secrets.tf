# OAuth client secrets (design doc T12) — AWS Secrets Manager, referenced by the Lambdas'
# IAM role (infra/iam.tf's lambda_runtime_permissions), never in plaintext env vars or
# Terraform state as a resource value beyond the initial write (Terraform state itself
# should be treated as sensitive regardless — the S3 backend bucket must have encryption +
# restricted access, matching the `encrypt = true` already set in providers.tf).

resource "aws_secretsmanager_secret" "google_oauth" {
  name = "secret-foodmgr-google-oauth-${var.env}"
}

resource "aws_secretsmanager_secret_version" "google_oauth" {
  secret_id = aws_secretsmanager_secret.google_oauth.id
  secret_string = jsonencode({
    client_id     = var.google_oauth_client_id
    client_secret = var.google_oauth_client_secret
  })
}

resource "aws_secretsmanager_secret" "alexa_oauth" {
  name = "secret-foodmgr-alexa-oauth-${var.env}"
}

resource "aws_secretsmanager_secret_version" "alexa_oauth" {
  secret_id = aws_secretsmanager_secret.alexa_oauth.id
  secret_string = jsonencode({
    client_id     = var.alexa_oauth_client_id
    client_secret = var.alexa_oauth_client_secret
  })
}

variable "google_oauth_client_id" {
  type      = string
  sensitive = true
}

variable "google_oauth_client_secret" {
  type      = string
  sensitive = true
}

variable "alexa_oauth_client_id" {
  type      = string
  sensitive = true
}

variable "alexa_oauth_client_secret" {
  type      = string
  sensitive = true
}
