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

variable "create_github_oidc_provider" {
  description = <<-EOT
    Whether this environment creates the account-global GitHub Actions OIDC provider.
    It is a singleton per AWS account — exactly one environment (prod) must own it;
    the other (dev) looks it up via a data source. Set true only in prod.tfvars.
  EOT
  type        = bool
  default     = false
}

variable "enable_pitr" {
  description = "DynamoDB point-in-time recovery. On in prod; off in dev to trim cost."
  type        = bool
  default     = false
}
