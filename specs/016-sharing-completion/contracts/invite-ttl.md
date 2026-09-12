# Contract: Invite TTL (internal, no HTTP surface change)

No API shape changes. This documents the DynamoDB item contract for `DynamoDbInviteRepository`.

## Item attributes (DynamoDB, `ddb-foodmgr-core-*` table)

| Attribute | Set at | Value |
|---|---|---|
| `PK` | create | `HOUSEHOLD#{householdId}` |
| `SK` | create | `INVITE#{code}` |
| `GSI2PK` | create | `INVITECODE#{code}` |
| `ExpiresAt` | create | ISO-8601 string, human-readable (unchanged, existing) |
| `ExpiresAtEpoch` | create (**new**) | `N`, `invite.ExpiresAt.ToUnixTimeSeconds()` |
| `ExpiresAtEpoch` | redeem (**new**, overwrite) | `N`, `(redeemedAt + 7 days).ToUnixTimeSeconds()` |
| `RedeemedAt`, `RedeemedByDeviceId` | redeem | unchanged |

`ExpiresAtEpoch` is the table's TTL attribute (`infra/dynamodb.tf`, pre-existing, shared
with `AuthorizationCode`) — DynamoDB deletes the item automatically once this value is in
the past. No application code ever reads this attribute back; it exists purely for the TTL
sweep.

## Contract test additions (`InviteRepositoryContractTests.cs`)

Both `SqliteInviteRepositoryContractTests` and `DynamoDbInviteRepositoryContractTests`
inherit these; the Sqlite subclass either overrides/no-ops the Dynamo-only assertions or
they're placed in a `DynamoDb`-only partial test class (`IMembershipRepository`'s pattern
has no equivalent attribute to assert on Sqlite, so precedent favors a Dynamo-only test
class here, e.g. `DynamoDbInviteTtlTests` in the same file, using `DynamoDbTestFixture`'s
raw client to `GetItem` and assert the `ExpiresAtEpoch.N` value):

1. `GenerateAsync_SetsExpiresAtEpoch_MatchingExpiresAt` — create an invite, read the raw
   item, assert `ExpiresAtEpoch == ExpiresAt.ToUnixTimeSeconds()`.
2. `RedeemAndCreateMembershipAsync_ExtendsExpiresAtEpoch_ToRedeemedPlusSevenDays` — redeem,
   read the raw item, assert `ExpiresAtEpoch == (redeemedAt + 7d).ToUnixTimeSeconds()`
   (within a small tolerance for clock skew between test assertion and the redeem call).

**Known limitation** (documented so it isn't mistaken for an oversight): DynamoDB Local
(used in CI) does not run the TTL background sweep, and even against real AWS the sweep can
take up to ~48 hours. These tests can only assert that the attribute is populated
correctly — actual deletion (spec's SC-004, "absent from DynamoDB") is verified manually
per `quickstart.md`, not by an automated contract test.
