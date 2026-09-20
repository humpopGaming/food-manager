# Deployment status

_Regenerated on every run of [`deployment-status.yml`](../.github/workflows/deployment-status.yml) (daily + on demand); this file changes only when live state changes._

**pubspec version:** `0.1.012+7`  ·  **latest tag:** `v0.1.012+7`

| Component | dev | prod | baseline | |
|---|---|---|---|---|
| API · Api | v7  ·  2026-09-20 | v3  ·  2026-09-08 | — | ⚠️ prod v3 vs dev v7 |
| API · AlexaLambda | 2026-09-20T08:14:33 | 2026-09-08T21:26:22 | — | ✅  |
| API · SmokeTest | 2026-09-20T08:14:48 | 2026-09-08T21:26:24 | — | ✅  |
| Alexa skill | SUCCEEDED | SUCCEEDED | — | ✅  |
| Android app | 0.1.012 (completed)  ·  internal | (no release)  ·  production | 0.1.012+7 | ✅  |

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

