# All input variables for the stack, consolidated. Per-environment values live in
# dev.tfvars / prod.tfvars; secrets are NEVER passed here (see secrets.tf).

variable "aws_region" {
  description = "AWS region for all resources (design doc: eu-west-1, matching the existing Alexa proxy Lambda)."
  type        = string
  default     = "eu-west-1"
}

variable "env" {
  description = "Environment label, following NAMING.md (dev | prod)."
  type        = string

  validation {
    condition     = contains(["dev", "prod"], var.env)
    error_message = "env must be 'dev' or 'prod'."
  }
}

variable "alert_email" {
  description = "Email address for deploy-failure/error-rate alerts (SNS subscription)."
  type        = string
}

variable "github_repo" {
  description = "owner/name of the GitHub repo allowed to assume the deploy role via OIDC."
  type        = string
  default     = "humpopGaming/food-manager"
}

variable "alexa_skill_id" {
  description = "The Alexa skill id whose account this environment's Alexa Lambda serves. Public, not a secret."
  type        = string
}

variable "enable_pitr" {
  description = "DynamoDB point-in-time recovery. On in prod; off in dev to trim cost."
  type        = bool
  default     = false
}

variable "enable_canary_deploy" {
  description = <<-EOT
    Create the CodeDeploy app + deployment group + service role for canary/linear API
    traffic shifting with auto-rollback. prod only — dev deploys move the `live` alias
    directly. (CodeDeploy must also be activated on the AWS account.)
  EOT
  type        = bool
  default     = false
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention for the Lambda log groups (error reports live here, so keep enough history to investigate)."
  type        = number
  default     = 30
}

variable "synthetic_household_id" {
  description = "Id of a dedicated synthetic household the smoke test reads to exercise the full API -> DynamoDB path. Empty skips that check (health-only smoke test)."
  type        = string
  default     = ""
}
