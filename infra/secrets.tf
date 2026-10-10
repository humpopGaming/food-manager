# OAuth client secrets (design doc T12) — AWS Secrets Manager.
#
# Terraform creates only the secret *containers*, never their values: the values are
# real OAuth client secrets that must not pass through Terraform state, a CI variable, or
# this agent. They are populated out of band by infra/scripts/push-secrets.sh, which the
# maintainer runs — it reads them from the current Azure App Service config and writes
# them straight into Secrets Manager. `ignore_changes` on the (unmanaged) value keeps a
# later `terraform apply` from noticing or clobbering what the script wrote.
#
# The Lambda runtime role (infra/iam.tf lambda_runtime_permissions -> SecretsRead) grants
# read access scoped to `secret-foodmgr-*`.

resource "aws_secretsmanager_secret" "google_oauth" {
  name        = "secret-foodmgr-google-oauth-${var.env}"
  description = "Google OAuth client id/secret (JSON: {client_id, client_secret}). Populated by infra/scripts/push-secrets.sh."
}

resource "aws_secretsmanager_secret" "alexa_oauth" {
  name        = "secret-foodmgr-alexa-oauth-${var.env}"
  description = "Alexa account-linking OAuth client id/secret (JSON: {client_id, client_secret}). Populated by infra/scripts/push-secrets.sh."
}

# Spec 030 sign-in secrets. Also containers only; values are pushed by the maintainer with
# `infra/scripts/push-secrets.* <env> sign-in` after registering the Microsoft app and the Login
# with Amazon security profile. Until a value exists the API treats that method as unavailable
# (it never stops the API starting).
resource "aws_secretsmanager_secret" "microsoft_oauth" {
  name        = "secret-foodmgr-microsoft-oauth-${var.env}"
  description = "Microsoft (personal accounts) OAuth app client id/secret (JSON: {client_id, client_secret}). Populated by infra/scripts/push-secrets.* <env> sign-in."
}

resource "aws_secretsmanager_secret" "amazon_lwa" {
  name        = "secret-foodmgr-amazon-lwa-${var.env}"
  description = "Login with Amazon security profile client id/secret (JSON: {client_id, client_secret}). Populated by infra/scripts/push-secrets.* <env> sign-in."
}

resource "aws_secretsmanager_secret" "email_code_hmac" {
  name        = "secret-foodmgr-email-code-hmac-${var.env}"
  description = "Server key that keys the HMAC of email sign-in codes (JSON: {hmac_key}). Generated and populated by infra/scripts/push-secrets.* <env> sign-in."
}

output "microsoft_oauth_secret_arn" {
  value = aws_secretsmanager_secret.microsoft_oauth.arn
}

output "amazon_lwa_secret_arn" {
  value = aws_secretsmanager_secret.amazon_lwa.arn
}

output "email_code_hmac_secret_arn" {
  value = aws_secretsmanager_secret.email_code_hmac.arn
}

output "google_oauth_secret_arn" {
  value = aws_secretsmanager_secret.google_oauth.arn
}

output "alexa_oauth_secret_arn" {
  value = aws_secretsmanager_secret.alexa_oauth.arn
}
