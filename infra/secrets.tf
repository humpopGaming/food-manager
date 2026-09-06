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

output "google_oauth_secret_arn" {
  value = aws_secretsmanager_secret.google_oauth.arn
}

output "alexa_oauth_secret_arn" {
  value = aws_secretsmanager_secret.alexa_oauth.arn
}
