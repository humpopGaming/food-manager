# Production environment. Apply with:
#   terraform init -reconfigure -backend-config=backend-prod.hcl
#   terraform apply -var-file=prod.tfvars
#
# No secrets here — see secrets.tf / infra/scripts/push-secrets.sh.

env         = "prod"
aws_region  = "eu-west-1"
alert_email = "humpop.gaming@gmail.com"
github_repo = "humpopGaming/food-manager"

# The live skill "Food manager" (amzn1.ask.skill.e3aa7758-...), confirmed via
# `ask smapi list-skills-for-vendor`.
alexa_skill_id = "amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4"

create_github_oidc_provider = true # prod owns the account-global GitHub Actions OIDC provider
enable_pitr                 = true
