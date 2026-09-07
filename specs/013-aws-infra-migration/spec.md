# Feature Specification: AWS infrastructure migration

**Feature Branch**: `013-aws-infra-migration`

**Created**: 2026-09-05

**Status**: Draft

**Input**: User description: "Migrate FoodManager.Api's server-side infrastructure from Azure App Service to AWS (Lambda + API Gateway + DynamoDB), per the approved design doc at docs/designs/2026-09-05-aws-architecture-redesign.md. Full scope: Terraform infra for Lambda/API Gateway/DynamoDB/IAM/CloudWatch/SNS; DynamoDB-backed repository implementations for every existing repository interface ... using the key schema in the design doc's section 10, including atomic TransactWriteItems for invite-accept and matching the existing CategoryCorrection key-normalization behavior; interface-level contract tests run against both the existing Sqlite/JSON implementations and the new DynamoDB implementations (DynamoDB Local in CI via Docker); two Lambda hosting entrypoints ...; deletion of the dead ConnectAttempt/nonce-PKCE code path; an EventBridge-scheduled smoke-test Lambda plus ask-cli/SMAPI voice simulation and CloudWatch alarms to SNS, replacing the current zero post-deploy verification; a NAMING.md convention document; a one-shot production data migration script; and the cutover runbook. No functionality may regress."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Existing app and voice users notice nothing (Priority: P1)

A person who already uses the Food Manager Flutter app and/or the Alexa skill continues
to add, change, and remove shopping list items, sign in with Google, link their Alexa
skill, and share/join households — with identical behavior, before and after this
migration. The only difference they could plausibly notice is which cloud happens to
be running the server, which they can't see at all.

**Why this priority**: This is the project's own non-negotiable ("must not lose any
functionality") — everything else in this migration is worthless if this breaks.

**Independent Test**: Run the full existing `FoodManager.Api.Tests` suite plus the new
contract test suites (Story 3) against the migrated backend and confirm identical
pass results to the pre-migration baseline; manually exercise the Alexa voice flow
("add milk", "remove bread", "change X to Y") and the Flutter app's household-sharing
flow against the migrated backend.

**Acceptance Scenarios**:

1. **Given** a household with an existing shopping list, category set, and corrections
   history, **When** the backend is migrated, **Then** every item, category, and
   correction is present and unchanged afterward.
2. **Given** a user with an active Alexa account link, **When** the backend is
   migrated, **Then** their voice commands continue to work without re-linking.
3. **Given** an outstanding household invite code, **When** it's redeemed during or
   after the migration, **Then** it grants membership exactly once (no duplicate
   membership, no silently-lost invite).
4. **Given** a signed-in Flutter app session, **When** the backend is migrated,
   **Then** the app continues to authenticate without forcing a re-login.

---

### User Story 2 - The maintainer stops paying for idle capacity (Priority: P2)

The person who runs and pays for this app (Tony) sees the recurring server cost drop
substantially, because the backend only costs money when it's actually handling a
request, instead of paying for a server that's on 24/7 regardless of how many
household requests actually arrive.

**Why this priority**: One of the two concrete problems motivating this migration
(the other being the two-cloud footprint, folded into Story 1's "one platform"
framing implicitly and Story 4 explicitly).

**Independent Test**: Compare the AWS billing dashboard for a representative week of
real usage against the prior Azure bill for an equivalent week.

**Acceptance Scenarios**:

1. **Given** a week of typical household-app traffic (a handful of requests per
   session, no sustained load), **When** billed, **Then** the total infrastructure
   cost is a small fraction of the prior Azure App Service cost.
2. **Given** zero requests for an extended idle period, **When** billed, **Then**
   compute cost for that period is effectively zero.

---

### User Story 3 - A broken deploy is caught automatically, not by a user complaining (Priority: P1)

Today, nothing checks whether a deploy actually worked — a broken deploy is
discovered when someone notices the app or the Alexa skill has stopped responding.
After this migration, an automated check runs continuously after every deploy,
verifies the app and the voice flow are both actually working, and alerts the
maintainer the moment either stops responding correctly — without needing a person to
notice first.

**Why this priority**: This is an explicit, standing requirement ("I do not currently
allow for testing my work once the application has been deployed") — it's equal
priority to Story 1 because a migration that reintroduces silent breakage while
removing the ability to detect it is a net loss.

**Independent Test**: Deliberately break the deployed backend (e.g. deploy a version
that returns errors) and confirm an alert fires within the monitoring interval,
without any user or maintainer noticing first.

**Acceptance Scenarios**:

1. **Given** a healthy deploy, **When** the automated check runs, **Then** it
   confirms both the app-facing API and the voice flow respond correctly.
2. **Given** a broken deploy, **When** the automated check next runs, **Then** the
   maintainer is alerted before any real user is likely to have hit the problem.
3. **Given** a new deploy that fails its automated check during rollout, **Then** the
   system automatically reverts to the last known-good version without manual
   intervention.

---

### User Story 4 - One cloud platform, one place to look (Priority: P3)

The maintainer manages one cloud account, one credential set, one deploy pipeline,
and one naming convention for this project's infrastructure — instead of splitting
attention and tooling across two unrelated cloud providers for one small app.

**Why this priority**: Real value (this was one of the three problems that motivated
the whole redesign) but lowest priority because it's a maintainer-convenience/
consistency outcome rather than something that could silently break for a user.

**Independent Test**: Confirm no production resources for this app remain on the
prior cloud platform after cutover, and that a fresh project could reuse the same
documented naming convention without consulting this project's history.

**Acceptance Scenarios**:

1. **Given** the migration is complete, **When** the prior platform's resource group
   is checked, **Then** it no longer exists.
2. **Given** a new, unrelated project on either cloud platform, **When** naming a
   resource, **Then** the documented convention already covers that resource type
   (or extends predictably if it's a new type).

### Edge Cases

- What happens when two devices redeem the same household invite code at the same
  moment? Exactly one succeeds; the other gets a clear "already used" outcome, never
  a duplicate membership or a silently lost invite (see Story 1, Scenario 3).
- What happens when the automated post-deploy check itself can't reach the backend at
  all (total outage, not just a broken response)? Treated identically to a failed
  check — alert fires, and if mid-rollout, the deploy is reverted.
- What happens to a correction ("corrected 'mlik' to 'milk'") that used unusual
  capitalization or extra whitespace before the migration? It must still match the
  same way it did before — the migration must not silently stop matching existing
  corrections.
- What happens to data captured between the last backup/export and the moment the
  prior platform's resources are removed? Nothing — the migration step that moves
  data to the new platform must complete and be verified before the prior platform's
  resources are removed, not after.
- What happens if the automated voice-flow check itself starts failing due to an
  Alexa-side outage unrelated to this app? The alert still fires — a false positive
  here is far cheaper than a missed real outage, and this is explicitly the tradeoff
  already accepted in the design doc.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST preserve every current shopping-list, category,
  correction, household, membership, invite, account-linking, and session-token
  capability with no observable behavior change to end users.
- **FR-002**: The system MUST run its server-side compute and data storage on AWS
  rather than Azure, with no production resources remaining on Azure once migration
  is complete and verified.
- **FR-003**: The system MUST NOT lose or corrupt any existing production data
  (shopping lists, categories, corrections, households, memberships, invites, user
  accounts, Alexa OAuth tokens, session tokens) during the migration.
- **FR-004**: The system MUST perform household-invite redemption as a single atomic
  operation — an invite is never left consumed without a corresponding membership,
  and concurrent redemption of the same invite never creates more than one
  membership.
- **FR-005**: The system MUST automatically verify, after every deploy and on an
  ongoing schedule, that both the app-facing API and the voice-assistant flow are
  functioning correctly, and alert the maintainer when either is not — without
  requiring a human to notice first.
- **FR-006**: The system MUST automatically roll back a deploy that fails its
  post-deploy verification, without requiring manual intervention.
- **FR-007**: The system MUST reduce ongoing infrastructure cost relative to the
  prior architecture, scaling cost down toward zero during periods of no usage.
- **FR-008**: The system MUST remove the dead account-linking code path (the
  nonce/PKCE mechanism already documented as unused) rather than carrying it forward.
- **FR-009**: The system MUST document a resource-naming convention that covers both
  AWS and Azure resource types used by this project, in a form reusable by future
  projects without modification.
- **FR-010**: The system MUST NOT require a human to manually verify server-side
  functionality after a deploy — automated verification (FR-005) replaces that need.
- **FR-011**: The system MUST authenticate deploy automation to AWS without using
  long-lived, hand-managed credentials stored in CI configuration.
- **FR-012**: The system MUST grant deploy automation only the AWS permissions it
  actually needs, not full administrative access.

### Key Entities

- **Household**: A shared context containing a shopping list, categories, and
  membership; unchanged in meaning by this migration, only in where it's stored.
- **Membership**: Links a user account to a household; must be creatable only as
  part of one atomic invite-redemption operation (see FR-004).
- **Invite**: A single-use code granting membership in a household when redeemed.
- **Shopping Item / Category / Category Correction**: The core list data end users
  interact with; correction matching behavior (including text normalization) must be
  preserved exactly.
- **User Account / Alexa OAuth Token / Session Token**: Identity and linking state
  for Google sign-in and Alexa account linking; must survive the migration without
  forcing anyone to re-authenticate or re-link.
- **Deploy verification result**: A pass/fail outcome of the automated post-deploy
  check (FR-005), the trigger for both alerting and automatic rollback (FR-006).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: 100% of existing shopping-list, category, correction, household,
  sharing, and Alexa account-linking capability works identically after migration,
  verified by a full pass of the existing test suite plus new equivalence tests
  covering the storage-layer swap.
- **SC-002**: Zero production data loss — every household's data present before
  migration is verifiably present and correct after migration.
- **SC-003**: Monthly infrastructure cost drops to a small fraction (order of
  magnitude less) of the pre-migration cost under representative real usage.
- **SC-004**: A deliberately broken deploy is detected and alerted on automatically
  within one monitoring interval, with zero reliance on a user or maintainer noticing
  first — a capability that does not exist today.
- **SC-005**: A deploy that fails its automated verification during rollout is
  reverted automatically, with no manual intervention, before it reaches all traffic.
- **SC-006**: Zero production resources remain on the prior cloud platform once
  migration is verified complete.
- **SC-007**: Concurrent redemption of the same household invite code never produces
  more than one membership record.

## Assumptions

- The approved design doc (`docs/designs/2026-09-05-aws-architecture-redesign.md`)
  and its eng review are the settled architectural decisions for this feature; this
  spec describes WHAT must be true of the result, not a re-litigation of HOW
  (AWS Lambda/API Gateway/DynamoDB/Terraform were already decided there).
- "Existing production data" means whatever real household/user/Alexa-linking data
  exists in the current Azure-hosted SQLite/JSON stores at the time of migration.
- Cross-device real-time sync (SignalR `ShoppingHub`) is out of scope — it isn't in
  active use today and its AWS equivalent is a deferred decision (tracked in
  `TODOS.md`), not part of this feature.
- The Flutter client's UI and on-device categorisation behavior are unaffected;
  the only client-visible change is the API base URL it talks to, via a build-time
  configuration flag, requiring a new release build but no code changes.
- "The maintainer" (Tony) is both the sole operator and sole current user base of
  this app; success criteria are phrased in terms of his experience of cost and
  reliability, not a multi-tenant SLA.
- Real-money AWS/Azure resource creation, live production data migration, and the
  live Alexa skill's endpoint reconfiguration are steps within this feature that
  require explicit maintainer confirmation at execution time, not unattended
  automation — consistent with how the design doc's eng review already resolved
  the "immediate decommission" and rollback questions.
