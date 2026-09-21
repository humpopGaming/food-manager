# infra/ — Terraform for the AWS migration (spec 013)

## What this is

Terraform definitions for every AWS resource in `docs/designs/2026-09-05-aws-architecture-redesign.md`
§4: the DynamoDB table, both Lambda functions (+ the smoke-test Lambda), API Gateway,
IAM roles, CloudWatch alarms, EventBridge schedule, SNS alerts, CodeDeploy canary
config, and Secrets Manager. Naming follows `NAMING.md`.

## What this is NOT

Terraform owns each Lambda function's **existence and configuration**, not its **code**.
`filename`/`source_code_hash` point at a placeholder zip and are explicitly excluded
from `lifecycle.ignore_changes` tracking — real code deploys go through
`dotnet lambda package` + `aws lambda update-function-code` (quickstart.md), never
`terraform apply`. This is deliberate: it means `terraform apply` can safely run
repeatedly (idempotent, safe to re-run) without ever clobbering a
real deployment's code with an empty stub.

## Before running `terraform init`/`plan`/`apply`

1. **Bootstrap the remote state backend once, out of band** — the S3 bucket
   (`s3-foodmgr-tfstate-prod`) and DynamoDB lock table (`ddb-foodmgr-tflock-prod`)
   referenced in `providers.tf`'s `backend "s3"` block must exist before Terraform can
   store state in them (chicken-and-egg: Terraform can't manage the store it reads its
   own state from on the very first run). Create both via `aws s3 mb` /
   `aws dynamodb create-table` first, or a tiny separate bootstrap Terraform config with
   local state.
2. **Create `placeholder.zip`** — any non-empty zip (e.g. `echo x > x.txt && zip placeholder.zip x.txt`)
   satisfies the `filename`/`source_code_hash` arguments on first apply; the deploy
   pipeline overwrites the real code immediately after.
3. **Replace `<github-org>`** in `iam.tf`'s OIDC trust policy and `<alexa-skill-id>` in
   `lambda.tf`/`monitoring.tf` with real values before applying.
4. **Supply the `*_oauth_client_id`/`*_oauth_client_secret` and `alert_email`
   variables** — via `terraform.tfvars` (gitignored) or `-var` flags, never committed.

## Log groups (import once per environment)

`monitoring.tf` manages the three Lambda log groups (retention + the error metric filters). If a
group already exists in the account, import it before the first `apply` or the apply fails with
`ResourceAlreadyExistsException`:

```
terraform import aws_cloudwatch_log_group.api   /aws/lambda/lambda-foodmgr-api-<env>-euw1
terraform import aws_cloudwatch_log_group.alexa /aws/lambda/lambda-foodmgr-alexa-<env>-euw1
terraform import aws_cloudwatch_log_group.smoke /aws/lambda/lambda-foodmgr-smoke-<env>-euw1
```

## Running it

```powershell
cd infra
terraform init
terraform plan -out=tfplan     # review every resource before creating anything real —
                                # this creates real, billable AWS resources
terraform apply tfplan          # requires explicit confirmation before running for real
```

**`terraform apply` is a real-money, real-infrastructure action** — per this project's
risk posture, get an explicit go-ahead before running it against the real AWS account,
same as the production data migration step in tasks.md.
