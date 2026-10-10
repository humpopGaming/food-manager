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
alexa_skill_id = "amzn1.ask.skill.b15064ad-3808-4646-bff1-c3d6f31d74a6"

enable_pitr = false # trim cost in dev

# Spec 030 email sign-in. Maintainer: set this to an address you can verify in SES (dev can send
# only to verified addresses while SES is in sandbox). Empty = email sign-in disabled in dev.
# Microsoft and Amazon (Login with Amazon) need no variable: register the apps, then run
# infra/scripts/push-secrets.* dev sign-in.
email_from_address = ""
