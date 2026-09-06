# Development environment. Apply with:
#   terraform init -reconfigure -backend-config=backend-dev.hcl
#   terraform apply -var-file=dev.tfvars
#
# No secrets here — see secrets.tf / infra/scripts/push-secrets.sh.

env         = "dev"
aws_region  = "eu-west-1"
alert_email = "humpop.gaming@gmail.com"
github_repo = "humpopGaming/food-manager"

# The separate "Food Manager (dev)" Alexa skill — created via `ask smapi
# create-skill-for-vendor`, kept in sync from src/FoodManager.Alexa/skill-package via
# deploy/alexa/deploy-skill.ps1 -Env dev.
alexa_skill_id = "amzn1.ask.skill.7e175e79-5801-4a98-8764-5b64cf4f6c95"

enable_pitr = false # trim cost in dev
