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

enable_pitr = true

# Spec 030 email sign-in. The same single address as dev until there are customers; SES
# production access must be requested before release. Empty = email sign-in disabled in prod.
email_from_address = "humpop.gaming@gmail.com"
# Immediate alias deploys (like dev) until CodeDeploy is activated on the account — the
# smoke Lambda + CloudWatch alarms still catch a bad deploy within ~15 min. Flip to true
# (and activate CodeDeploy) to get canary traffic-shifting + auto-rollback.
enable_canary_deploy = false
