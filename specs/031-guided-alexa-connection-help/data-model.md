# Data Model: Guided Alexa Connection Help

Nothing is persisted. All types are in-memory Dart values.

## AlexaDiagnosis (immutable)
| Field | Meaning |
|---|---|
| `kind` | `howItWorks` (no failure), `notLinked`, `relinkInAlexa`, `signInFailed`, `network`, `server` |
| `headline` | Plain-language one-line statement of the problem |
| `steps` | 0–4 numbered steps; empty for `network`/`server` |
| `note` | One sentence shown instead of steps on `network`/`server` |
| `primaryAction` | `checkAgain` for all failure kinds (none for `howItWorks` outside a failed check) |
| `secondaryAction` | `addSignInMethod` on `notLinked` only, when an auth service is available |
| `codeLetter` | `NL`, `RL`, `SI`, `NW`, `SV`, `GN` for the diagnostics code |

**Selection** `forReason(reason, methodNames, isOffline)`:
- `isOffline` true and a failed check present: `network`.
- else by `reason`; `null` reason: `howItWorks`.
- `methodNames` fills the sign-in step ("Amazon or Google"); empty gives "the method you use in Food Manager".

## DiagnosticsCode
`FM-{codeLetter}-{version}-{build}-{yyMMddHHmm UTC}`; built from `PackageInfo` and a clock. Contains no identifiers, tokens, names, lists or items.

## LinkRecheckSession states
`idle -> running (checks 1..24 at 5 s) -> exhausted` ; `resume()` from `running`/`exhausted` returns to `running` with the count reset; `stop()` or a successful check ends it (`idle`). No ticks while offline. At most one check in flight.

## Existing types touched
- `ConnectFlowStatus` / `ConnectFlowState`: unchanged. `recheckQuietly()` only writes `succeeded` (via the shared success path).
- `ConnectFailureReason`: unchanged.
