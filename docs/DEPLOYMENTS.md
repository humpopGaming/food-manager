# Deployment status

_Regenerated on every run of [`deployment-status.yml`](../.github/workflows/deployment-status.yml) (daily + on demand); this file changes only when live state changes._

**pubspec version:** `0.1.014+9`  ·  **latest tag:** `v0.1.014+9`

| Component | dev | prod | baseline | |
|---|---|---|---|---|
| API · Api | v18  ·  2026-10-04 | v7  ·  2026-09-30 | — | ⚠️ prod v7 vs dev v18 |
| API · AlexaLambda | 2026-10-04T11:16:00 | 2026-09-30T19:37:55 | — | ✅  |
| API · SmokeTest | 2026-10-04T11:16:08 | 2026-09-30T19:37:57 | — | ✅  |
| Alexa skill | SUCCEEDED | SUCCEEDED | — | ✅  |
| Android app | 0.1.014 (completed)  ·  internal | (no release)  ·  production | 0.1.014+9 | ✅  |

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
  classDef drift fill:#fdd,stroke:#c00,stroke-width:2px;
  class APIL drift
```

<sub>Cells show what is live now. ⚠️ marks drift (prod behind dev, an unpromoted build, a failed skill build, or a query that could not run). This file is regenerated daily — do not edit by hand.</sub>

