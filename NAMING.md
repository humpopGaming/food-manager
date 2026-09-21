# Cloud resource naming convention

A single naming convention for AWS resources, applicable to this project and reusable as a
starting template for future ones.

## Pattern

```
{type}-{project}-{purpose?}-{env}-{region}
```

- **`type`** — a fixed resource-type abbreviation (table below).
- **`project`** — canonical short slug, defined once per project. This project's slug is
  `foodmgr` (not `foodmanager` — keeps compound names under length limits for constrained
  resource types).
- **`purpose`** — optional free segment when a project has more than one resource of the
  same type (`alexa`, `core`, `alerts`).
- **`env`** — `prod` | `stage` | `dev`.
- **`region`** — short code (`euw1`, `use1`), included only when the resource isn't already
  implicitly region-scoped.

## Resource type table

Deliberately covers types this app doesn't use yet, so the next project can reuse the table
rather than re-deriving it.

| Resource type | Prefix |
|---|---|
| Compute (Lambda) | `lambda-` |
| API gateway | `apigw-` |
| Database (table/DB) | `ddb-` (DynamoDB) / `rds-` |
| Object storage | `s3-` |
| Telemetry/monitoring | `cw-` (CloudWatch: `cw-alarm-`, `cw-canary-`) |
| Pub/sub | `sns-` / `sqs-` |
| IAM identity | `role-` |
| Secrets | `secret-` (Secrets Manager) |
| Scheduled trigger | `evb-` (EventBridge rule) |

## Globally-unique resources

Anything with a public DNS name (e.g. S3 buckets) needs a collision-proof suffix — append a
short account-id-derived hash rather than inventing a new scheme.

## Applied examples (this project)

| Name | Type |
|---|---|
| `lambda-foodmgr-api-prod-euw1` | Web/OAuth Lambda (ASP.NET Core hosted) |
| `lambda-foodmgr-alexa-prod-euw1` | Alexa direct-Lambda-ARN endpoint |
| `lambda-foodmgr-smoke-prod-euw1` | Post-deploy smoke-test Lambda |
| `apigw-foodmgr-prod-euw1` | HTTP API fronting the web Lambda |
| `ddb-foodmgr-core-prod-euw1` | Single-table DynamoDB store |
| `sns-foodmgr-alerts-prod` | Alarm notification topic |
| `role-foodmgr-lambda-exec-prod` | Least-privilege Lambda execution role |
