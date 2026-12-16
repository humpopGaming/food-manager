# Deployment status

_Regenerated on every run of [`deployment-status.yml`](../.github/workflows/deployment-status.yml) (daily + on demand); this file changes only when live state changes._

**pubspec version:** `0.1.052+9`  ·  **latest tag:** `v0.1.052+1601`

| Component | dev | prod | baseline | |
|---|---|---|---|---|
| API · Api | v73  ·  2026-12-15 | v15  ·  2026-12-15 | — | ⚠️ prod v15 vs dev v73 |
| API · AlexaLambda | 2026-12-15T21:53:41 | 2026-12-15T22:18:16 | — | ✅  |
| API · SmokeTest | 2026-12-15T21:53:49 | 2026-12-15T22:18:25 | — | ✅  |
| Alexa skill | SUCCEEDED | SUCCEEDED | — | ✅  |
| Android app | 0.1.052 (completed)  ·  internal | (no release)  ·  production | 0.1.052+9 | ✅  |

## Topology

```mermaid
flowchart LR
  subgraph AWS["AWS · eu-west-1"]
    APIGW["API Gateway"] --> APIL["lambda-foodmgr-api · live"]
    APIL --> DDB[("DynamoDB · ddb-foodmgr-core")]
    ALX["lambda-foodmgr-alexa"] --> DDB
    EVB["EventBridge"] --> SMK["lambda-foodmgr-smoke"]
  end
  ALEXA(["Alexa skill"]) --> ALX
  PLAY(["Play Store"]) --> APP["Android app"]
  APP --> APIGW
  classDef drift fill:#fff4cc,stroke:#b58105,stroke-width:2px;
  classDef fail fill:#fdd,stroke:#c00,stroke-width:2px;
  class APIL drift
```

<sub>Cells show what is live now. ⚠️ / amber marks drift (prod behind dev, an unpromoted build, a skill build still in progress) — expected until the next Promote to Prod. ❌ / red marks a failure (a failed skill build, or a query that could not run). This file is regenerated daily — do not edit by hand.</sub>

