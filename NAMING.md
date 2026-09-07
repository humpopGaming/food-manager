# Cloud resource naming convention

A single naming convention for AWS and Azure resources, applicable to this project and
reusable as a starting template for future ones (design doc §5, `docs/designs/2026-09-05-aws-architecture-redesign.md`).

## Pattern

```
{type}-{project}-{purpose?}-{env}-{region}
```

- **`type`** — a fixed resource-type abbreviation (table below).
- **`project`** — canonical short slug, defined once per project. This project's slug is
  `foodmgr` (not `foodmanager` — keeps compound AWS/Azure names under length limits for
  constrained resource types, e.g. Azure storage accounts' 24-char cap).
- **`purpose`** — optional free segment when a project has more than one resource of the
  same type (`alexa`, `core`, `alerts`).
- **`env`** — `prod` | `stage` | `dev`.
- **`region`** — short code (`euw1`, `use1`, `uks1`), included only when the resource
  isn't already implicitly region-scoped (e.g. an Azure resource group already is).

## Resource type table

The AWS side extends the same style Azure CAF already uses in this repo's Bicep
(`rg-`, `asp-`, `app-`, `appi-`) — one convention, not two. Deliberately covers types
this app doesn't use yet, so the next project can reuse the table rather than re-deriving it.

| Resource type | AWS prefix | Azure prefix (CAF) |
|---|---|---|
| Compute (App Service / Lambda) | `lambda-` | `app-` |
| Compute plan/tier | — | `asp-` |
| Resource group | — | `rg-` |
| API gateway | `apigw-` | `apim-` |
| Database (table/DB) | `ddb-` (DynamoDB) / `rds-` | `sql-` / `cosmos-` |
| Object storage | `s3-` | `st` (storage accounts: no hyphens, ≤24 chars) |
| Telemetry/monitoring | `cw-` (CloudWatch: `cw-alarm-`, `cw-canary-`) | `appi-` (App Insights) |
| Pub/sub | `sns-` / `sqs-` | `evgt-` (Event Grid) |
| IAM identity | `role-` | `mi-` (managed identity) |
| Secrets | `secret-` (Secrets Manager) | `kv-` (Key Vault) |
| Scheduled trigger | `evb-` (EventBridge rule) | `logic-` (Logic App) |

## Globally-unique resources

Anything with a public DNS name (S3 buckets, App Service web apps) needs a
collision-proof suffix. This repo's own `main.bicep` already does this for the Azure
Web App (`uniqueString(resourceGroup().id)` appended); the AWS side follows the same
principle — append a short account-id-derived hash rather than inventing a new scheme.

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
| `rg-foodmanager-prod-uksouth` | Azure resource group (decommissioned post-cutover) |

## Open question (not this project's call to close)

Where this file's canonical copy lives for reuse across future projects (a plain copy
committed per-repo, vs. a shared standards repo) was resolved for this project during
`/plan-eng-review`: copy this file into new repos as a starting template. Revisit only
if a future project's needs genuinely argue for centralizing it.
