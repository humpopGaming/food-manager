# TODOS

Deferred work captured during reviews. Each item names the trigger for picking it back up.

## Real-time push for cross-device sync (AWS)
**What:** Build a real-time push transport for cross-device shopping-list sync — API
Gateway WebSockets + a connection-tracking DynamoDB table, or AppSync managed GraphQL
subscriptions — as a lower-latency alternative to the current poll-based sync
(`ShoppingListPage._syncWithServer`, `AppServices.syncListWithServer`: page open, a
30s timer, app resume, pull-to-refresh).
**Why:** The SignalR `Hubs/ShoppingHub.cs` this repo shipped for this earlier (spec
005/006) was removed 2026-09-30 — it could never actually connect against the AWS
Lambda + HTTP API Gateway backend (no WebSocket-capable API Gateway exists), so no
client ever received a push through it; an item added by Alexa or another device
simply never appeared. Polling now works and ships correctly in the meantime; a
real push transport is a latency improvement, not a correctness fix.
**Trigger:** Start this if poll latency (up to ~30s) becomes a real user complaint.
**Source:** docs/designs/2026-09-05-aws-architecture-redesign.md, architecture non-goals (§2).

## Delete orphaned FoodManager.Mobile.Tests project
**What:** Remove `tests/FoodManager.Mobile.Tests` — it tested the .NET MAUI client
removed in commit `45f78f5` and isn't referenced by any current build target.
**Why:** Dead weight in the solution; noticed during the AWS-migration test review but
unrelated to it.
**Trigger:** Any time — safe standalone deletion, keep out of the migration PR diff.

## Delete orphaned ICorrectionService/SqliteCorrectionService/CategoryCorrection
**What:** Remove `FoodManager.Shared`'s `ICorrectionService`, `SqliteCorrectionService`,
and the `CategoryCorrection` model — verified during the AWS migration's data-model
design that `FoodManager.Api` never registers or calls any of these (only a comment in
`SqliteHouseholdRepository.cs` cites it as a pattern precedent). Real corrections data
lives entirely in the Flutter client's own JSON store.
**Why:** Dead code on the server, parallel to `ConnectAttempt` — noticed while scoping
which entities actually need DynamoDB migration.
**Trigger:** Any time — safe standalone deletion, keep out of the migration PR diff.
**Source:** specs/013-aws-infra-migration/data-model.md.

## Re-evaluate Lambda provisioned concurrency
**What:** If the CloudWatch cold-start metric (added per architecture issue 1 of the
AWS redesign) shows the ASP.NET-Core-hosted Lambda's cold starts are actually causing
user-visible pain, add provisioned concurrency to that function.
**Why:** "Accept cold starts" was a measured bet, not a certainty — this is the named
follow-up if the bet is wrong.
**Trigger:** Real post-cutover Duration/Init-Duration metrics show a problem.
**Source:** docs/designs/2026-09-05-aws-architecture-redesign.md, architecture issue 1.
