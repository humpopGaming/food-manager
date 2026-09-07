# Phase 0 Research: AWS infrastructure migration

No `NEEDS CLARIFICATION` markers exist in plan.md's Technical Context — every
technical unknown was already resolved during `/plan-eng-review` against
`docs/designs/2026-09-05-aws-architecture-redesign.md` (architecture review issues
1-3, code quality issues 1-3, test issues 1-2, performance issue 1, plus the
outside-voice cross-model findings). This file restates those decisions in
Decision/Rationale/Alternatives form for spec-kit's Phase 0, and adds two items that
needed direct verification rather than restating a prior decision.

## Decision: DynamoDB single-table design over per-entity tables or RDS/Aurora
**Rationale**: True scale-to-zero billing for household-app traffic volume; the full
PK/SK/GSI schema (10 entities, 4 GSIs) is already enumerated in the design doc §10 and
restated in `data-model.md`.
**Alternatives considered**: Per-entity tables (rejected — throws away single-table
design's benefit for related-entity reads, marginal cost difference at this scale);
Aurora Serverless v2 (rejected — non-zero minimum ACU floor costs more than the
entire current Azure bill); RDS (rejected — no scale-to-zero).

## Decision: Two Lambda functions (ASP.NET-Core-hosted + thin direct Alexa) instead of one
**Rationale**: Protects Alexa's hard 8-second response timeout from the heavier
ASP.NET Core host's cold-start profile — the one path with a hard deadline gets the
fast-cold-start handler. Resolved as architecture issue 1 / decision 7 in the design
doc, including the user's own account of why Azure's free tier previously failed here
(App Service F1 cold starts, not a fundamental serverless limitation).
**Alternatives considered**: Single Lambda for both (rejected — couples the fast
path's latency budget to the slow path's dependencies); provisioned concurrency on a
single function (rejected up front as premature spend — tracked in TODOS.md as a
contingent follow-up if real metrics show it's needed).

## Decision: Terraform over AWS CDK/SAM/Bicep-continued
**Rationale**: Mature `azurerm` + `aws` providers in one tool; explicit maintainer
decision to standardize IaC across current and future multi-cloud projects (design
doc decision 4).
**Alternatives considered**: AWS CDK (more idiomatic AWS-only C#/TypeScript, rejected
because it doesn't serve the stated cross-project naming/tooling goal); continuing
Bicep for Azure (moot — Azure is being decommissioned, nothing left to unify with).

## Decision: DynamoDB Local (Docker) as the CI backend for contract tests, not mocks
**Rationale**: Contract tests exist specifically to prove "no functionality lost"
(spec FR-001) — testing against a mock of the DynamoDB SDK would only prove the mock
behaves as coded, not that the real service's semantics (conditional writes,
transactions, GSI eventual consistency) are handled correctly. Resolved as test issue
2 in the design doc; Docker is already confirmed installed and running in the dev
environment.
**Alternatives considered**: In-memory fake (rejected per above); live AWS DynamoDB in
CI (rejected — costs money and credentials in CI for what a local container gives for
free).

## Decision: EventBridge-scheduled Lambda for post-deploy monitoring, not CloudWatch Synthetics
**Rationale**: Near-$0 vs. ~$10/month at a useful cadence for a health-check that
doesn't need Synthetics' managed UI/screenshot features. Resolved as performance
issue 1 in the design doc.
**Alternatives considered**: CloudWatch Synthetics (rejected on cost grounds for this
specific use case — more turnkey but conflicts with the redesign's central cost goal).

## Decision: `ask-cli`/SMAPI `simulate-skill` for automated voice-flow verification
**Rationale**: The only way to exercise the real Alexa NLU → intent → Lambda pipeline
end-to-end without a physical device or a human — directly closes the standing
Definition-of-Done gap in CLAUDE.md for the server-side half of the Alexa flow.
Confirmed live in this environment: `ask-cli` is installed and already authenticated
(vendor `MNEW6CLB0BRSA`), and `ask smapi get-skill-manifest` was used to directly
verify the current skill's endpoint configuration during the eng review.
**Alternatives considered**: Physical-device testing only (rejected — that's the
status quo gap this feature exists to close); a custom NLU stub (rejected — wouldn't
prove the real Alexa-side intent resolution still works).

## Decision: GitHub Actions OIDC federation to AWS, least-privilege deploy role
**Rationale**: Spec FR-011/FR-012 — no long-lived credentials in CI, least-privilege
over `AdministratorAccess`. Directly motivated by a real finding during the eng
review: the current `food-manager-deploy` IAM user has `AdministratorAccess`
attached, which is the opposite of what this feature requires going forward.
**Alternatives considered**: Continuing long-lived access-key secrets in GitHub
Actions (rejected — the current pattern, and exactly what FR-011 exists to fix).

## Verified directly (not carried over from a prior decision)

### API Gateway HTTP API payload and timeout limits vs. "controllers unchanged" claim
**Finding**: AWS Lambda's synchronous invocation payload limit is 6 MB for both
request and response, regardless of front door; API Gateway HTTP API's integration
timeout is a fixed 30 seconds (not configurable upward). Every existing
`FoodManager.Api` controller action operates on small JSON payloads (shopping items,
categories, household/membership records) — none currently approach 6 MB — and no
current operation does long-running work anywhere close to 30 seconds. **Conclusion**:
the "controllers unchanged" claim in the design doc holds for current usage; this is
recorded as a constraint to watch (e.g. if bulk import/export of a very large shopping
list is ever added) rather than a blocker today. Re-verify against the actual AWS
documentation at implementation time, since these are platform limits that could
change.

### Local dev/test tooling availability
**Finding**: Directly confirmed in this environment (not assumed): `docker` (daemon
running — needed for DynamoDB Local), `dotnet-lambda` (Amazon.Lambda.Tools 7.0.0,
installed this session), `terraform` (installed this session), `aws`/`az`/`ask-cli`
(pre-existing, authenticated), Android SDK + `FoodManager_API35` AVD (pre-existing,
initially misreported as absent due to an unset `ANDROID_HOME` in one shell session —
corrected). AWS SAM CLI installation was started but not yet confirmed complete as of
this writing — verify before relying on `sam local invoke` in quickstart.md.
