# Deployment status

_Generated 2026-09-08 20:07 UTC by [`deployment-status.yml`](../.github/workflows/deployment-status.yml)_ 

**Git baseline:** `070f699` — fix(ci): deployment-status — prime ASK config, fetch tags, stage new report file  
**pubspec version:** `0.1.010+5`  ·  **latest tag:** `v0.1.010+5`

| Component | dev | prod | baseline | |
|---|---|---|---|---|
| API · Api | v3  ·  2026-09-06 | v2  ·  2026-09-06 | — | ⚠️ prod v2 vs dev v3 |
| API · AlexaLambda | 2026-09-06T21:37:43 | 2026-09-06T22:12:50 | — | ✅  |
| API · SmokeTest | 2026-09-08T19:12:15 | 2026-09-06T22:13:05 | — | ✅  |
| Alexa skill | SUCCEEDED | SUCCEEDED | — | ✅  |
| Android app | 0.1.010 (draft)  ·  internal | (no release)  ·  production | 0.1.010+5 | ✅  |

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

