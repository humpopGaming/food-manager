# Development environment. Apply with:
#   terraform init -reconfigure -backend-config=backend-dev.hcl
#   terraform apply -var-file=dev.tfvars
#
# No secrets here — see secrets.tf / infra/scripts/push-secrets.sh.

env         = "dev"
aws_region  = "eu-west-1"
alert_email = "humpop.gaming@gmail.com"
github_repo = "humpopGaming/food-manager"

# The separate "Food Manager (dev)" Alexa skill (created + kept in sync from
# src/FoodManager.Alexa/skill-package via deploy/alexa/deploy-skill.ps1 -Env dev).
# Filled in once that skill exists — see specs/013-aws-infra-migration/AUTONOMY-REQUIREMENTS.md.
alexa_skill_id = "REPLACE_WITH_DEV_SKILL_ID"

enable_pitr = false # trim cost in dev
