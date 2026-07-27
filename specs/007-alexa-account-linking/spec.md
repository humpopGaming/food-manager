# Feature Specification: Alexa Account Linking

**Feature Branch**: `007-alexa-account-linking`

**Created**: 2026-07-23

**Status**: Draft

**Input**: User description: "Add Amazon's official account-linking (OAuth) so an Alexa user is tied to a specific Food Manager household. Voice-driven add/edit/delete operate against that linked household's shared list. Amazon Alexa only."

## Clarifications

### Session 2026-07-23

- Q: Food Manager has no username/password or email accounts today (households are joined via an anonymous 5-digit invite code). What should the user enter on Amazon's hosted linking/consent screen to prove which household to link to? → A (initial): a household-scoped email/password created from within the app, used only for Alexa linking.
- Q: A household can now own multiple shopping lists (multi-list feature). Which list should voice add/edit/delete operate against? → A: a member designates exactly one list as the "voice list"; changeable later without re-linking.
- **Correction, same session**: on review, two points above needed revisiting:
  - A shopping list does **not** need to be shared with another person for its owner to connect it to Alexa. "Shared with Amazon" (i.e., account-linked) is independent of "shared with another household member" (the existing 5-digit invite-code mechanism) — a purely local, single-owner list can still be voice-enabled.
  - Rather than a one-off household-scoped email/password, the app will gain a real signed-in user identity (Google Sign-In). Amazon's account-linking flow authenticates against that same sign-in. Sharing a list with another person remains available separately and unchanged; it is not required for, or replaced by, Alexa linking.
  - The "designate one list" answer still holds, but the list is chosen from any list the signed-in user owns — shared or not — not limited to already-shared lists.

- Q: If a device already belongs to a household (via the existing invite-code membership) and its user then signs in with Google, does the Google identity attach to that same household, or is it independent? → A: Attaches to the same household — Google Sign-In becomes an additional identity type on the household the device already belongs to, reusing the existing membership model rather than starting a separate identity-scoped list space.
- Q: Does the app store or display any personal profile data from Google (name, email, photo) anywhere, e.g. in a household members list, or is the Google identity used purely as an opaque login credential? → A: A Google-signed-in member's name and/or email is shown to other household members (e.g. in the existing owner-only members drawer from the multi-list feature), replacing the owner-assigned nickname used for anonymous device-based members.
- Q: What happens if a user opens the Alexa app and completes Google sign-in on Amazon's linking screen first, without ever having opened Food Manager or designated a voice list? → A: The Alexa account still links successfully to the new User Account; voice commands respond with a prompt to finish setup in the app (choose a list) until a list is designated, reusing the same "not ready yet" messaging pattern as an unlinked account rather than blocking Amazon's linking screen on an in-app step.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Sign in and choose a list to voice-enable (Priority: P1)

A user signs in to the Food Manager app with their Google account and picks one of their shopping lists — whether or not they've ever shared it with anyone else — to be the list Alexa will read from and write to.

**Why this priority**: Nothing else in this feature is possible without a real, persistent identity to authenticate Alexa's account-linking against and a specific list chosen as the voice target — this is the foundation every other story depends on.

**Independent Test**: Can be fully tested by signing in with Google, picking one existing list (local-only or shared, doesn't matter), and confirming the app records that list as the signed-in user's voice list — without needing an actual Alexa device.

**Acceptance Scenarios**:

1. **Given** a user with an existing shopping list that has never been shared with anyone, **When** they sign in with Google and designate that list as their voice list, **Then** the system accepts it without requiring the list to be shared with another person.
2. **Given** a device that already belongs to a household because its list is shared with another person via the existing invite-code mechanism, **When** the user on that device signs in with Google, **Then** the Google identity attaches to that same household and its already-shared list(s) become eligible for voice designation.
3. **Given** a signed-in user with more than one list, **When** they designate one of them as the voice list, **Then** the system records that single list as their voice target and none of their other lists are affected.
4. **Given** a user who has never signed in, **When** they attempt to designate a voice list, **Then** the system requires sign-in first.
5. **Given** a signed-in user with no lists at all, **When** they attempt to designate a voice list, **Then** the system explains a list must exist first and does not proceed.

---

### User Story 2 - Link an Alexa account using Google sign-in (Priority: P2)

A user opens the Alexa app, enables the Food Manager skill, and is taken to Amazon's official account-linking screen, where they sign in with the same Google account they use in the Food Manager app to connect their Alexa account to their own user identity.

**Why this priority**: This is the actual "account linking" the feature is named for — it depends on Story 1 having a signed-in identity and a designated list, and every voice interaction afterward depends on this link having been completed.

**Independent Test**: Can be fully tested by enabling the skill in the Alexa app, completing Google sign-in on Amazon's linking screen, and confirming the Alexa app reports a successful link, independent of whether any voice command has been spoken yet.

**Acceptance Scenarios**:

1. **Given** a user who has signed in to the app and designated a voice list, **When** they complete Google sign-in on Amazon's account-linking screen, **Then** Alexa confirms the account is linked and that user's designated voice list becomes reachable by voice.
2. **Given** a failed or cancelled Google sign-in attempt, **When** the user does not complete it, **Then** the linking screen reports failure and the Alexa account remains unlinked.
3. **Given** an Alexa account already linked to one user, **When** the same Alexa account links again by signing in as a different Google user, **Then** the account's link is replaced and it now reaches only the new user's voice list.
4. **Given** a user who has never opened the Food Manager app, **When** they complete Google sign-in directly from Amazon's account-linking screen, **Then** the Alexa account links successfully to a newly created User Account, even though no voice list has been designated yet.

---

### User Story 3 - Voice add/edit/delete operate on the linked user's list (Priority: P3)

A user with a linked Alexa account asks Alexa to add, change, or remove an item, and the change happens on their own designated voice list — and only that list, never someone else's.

**Why this priority**: This is the payoff of the whole feature; it depends on Stories 1 and 2 having established the identity and the link, but delivers the actual day-to-day value.

**Independent Test**: With two separate users each linked to their own Alexa account, add/edit/delete an item by voice on one and verify it appears only on that user's designated list, never on the other user's list.

**Acceptance Scenarios**:

1. **Given** a linked Alexa account, **When** the user asks Alexa to add an item, **Then** the item appears on that user's designated voice list, categorized the same way as items added from the app.
2. **Given** a linked Alexa account, **When** the user asks Alexa to change or remove an item that exists on the designated voice list, **Then** the change applies to that item on that list.
3. **Given** two different users each with their own linked Alexa account, **When** one user adds an item by voice, **Then** the other user's list is unaffected.
4. **Given** the designated voice list happens to be shared with another household member, **When** the user adds an item by voice, **Then** that other member sees the change on their device the same way they would see any other member's edit.
5. **Given** a user later renames their designated voice list from the app, **When** they next ask Alexa to add an item, **Then** it still lands on the same list (the designation follows the list, not its name).

---

### User Story 4 - Voice commands from an unlinked account are rejected clearly (Priority: P4)

Someone speaks a shopping-list command to the Food Manager skill without having completed account linking, and Alexa clearly tells them they need to link their account instead of silently failing or acting on the wrong data.

**Why this priority**: Necessary for a good experience and to prevent confusing failures, but only matters once the linked path (Stories 1-3) already exists to contrast against.

**Independent Test**: Invoke the skill's add/edit/delete intents from an Alexa account that has never completed linking and verify a clear spoken response directs the user to link their account, with no item changes made anywhere.

**Acceptance Scenarios**:

1. **Given** an Alexa account with no completed account link, **When** the user asks to add, change, or remove an item, **Then** Alexa responds that the account must be linked first and does not modify any list.
2. **Given** a user disconnects their Alexa link from the app after previously linking, **When** the previously-linked Alexa account next attempts a voice command, **Then** it is treated as unlinked and receives the same clear prompt.
3. **Given** a linked Alexa account whose User Account has no voice list designated yet (e.g., linking was completed directly from Amazon's screen before ever opening the app), **When** the user asks to add, change, or remove an item, **Then** Alexa responds with a distinct prompt directing them to choose a list in the app, rather than the "link your account" prompt used for a fully unlinked account.

---

### User Story 5 - Change the designated voice list (Priority: P5)

A signed-in user decides a different one of their lists should be the one Alexa controls, and updates the designation from within the app without needing to re-link the Alexa account.

**Why this priority**: A convenience refinement over Story 1 — useful once a user has multiple lists, but the feature is fully usable without it (a user can always keep their original designation).

**Independent Test**: For an already-linked user, change the designated voice list from the app, then verify a subsequent voice add/edit/delete applies to the newly designated list and no longer to the previous one, without repeating the Alexa-app linking step.

**Acceptance Scenarios**:

1. **Given** an already-linked user with two lists, **When** they change the voice-designated list to the second one, **Then** subsequent voice commands apply to the second list only.
2. **Given** a user changes their designated voice list, **When** their currently-linked Alexa account is used again, **Then** it remains linked (no re-authorization required) and simply targets the new list.

---

### Edge Cases

- What happens when a user's designated voice list is deleted from the app while still linked? Voice commands should respond that no voice list is currently available, without erroring, until the user designates a replacement.
- What happens when a user tries to designate a list they don't own (e.g., a shared list they joined but didn't create)? Out of scope for this session's clarification — treat as rejected for v1; only a list's owner can designate it as their voice list.
- What happens when a user disconnects Alexa from the app while an Alexa device is actively linked? The link stops working immediately and the device must go through account linking again.
- What happens if a user never signs in or links Alexa at all? Voice requests behave exactly as in User Story 4 (treated as unlinked) — no data exposure occurs for that user beyond rejecting the request.
- How does the system behave if Amazon's account-linking screen is reached but the Google sign-in fails or is cancelled partway? Linking should fail cleanly with no partial link created.
- What happens if the same Google account signs in on a second device that already has its own separate local-only list there? This cross-device reconciliation question is out of scope for this feature; it is inherited from having real accounts at all and is not specific to Alexa linking.
- What happens if a user completes Google sign-in directly from Amazon's account-linking screen, without ever having opened the app or designated a voice list? The link still succeeds; subsequent voice commands get a distinct "choose a list in the app" prompt (FR-015, FR-016) rather than the "link your account" prompt used for a fully unlinked Alexa account.
- This feature applies to the Amazon Alexa integration only; the existing Google Assistant integration and its behavior are unaffected and out of scope. (Using Google as the sign-in identity provider for Alexa's linking flow is unrelated to, and does not touch, the separate Google Assistant skill integration.)

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: System MUST allow a user to sign in to the app using Google Sign-In, establishing a persistent identity independent of any single device.
- **FR-002**: System MUST allow a signed-in user to designate exactly one of their own shopping lists — whether or not it is shared with another person — as their Alexa voice list.
- **FR-003**: Designating a list as a voice list MUST promote that list from local-only to server-authoritative if it is not already, the same way sharing a list with another person already does today; designating a voice list MUST NOT require also sharing the list with anyone else.
- **FR-004**: System MUST provide an Amazon-compliant OAuth 2.0 account-linking flow, hosted by the Food Manager server, that authenticates the linking user via the same Google Sign-In used in the app and, on success, links that Alexa account to the signed-in user's identity.
- **FR-005**: System MUST allow an Alexa account to re-link to a different user by signing in as that different user during account-linking, replacing any prior link for that Alexa account.
- **FR-006**: System MUST resolve every voice add/edit/delete request to the calling Alexa account's linked user identity and that user's designated voice list, never any other user's list.
- **FR-007**: System MUST reject add/edit/delete voice requests from an Alexa account with no valid linked user identity, and MUST respond with a clear instruction to link the account, without modifying any list.
- **FR-008**: System MUST allow a signed-in user to disconnect their Alexa link from the app, immediately invalidating that link.
- **FR-009**: System MUST allow a signed-in user to change which of their lists is the designated voice list, without requiring the Alexa account to re-link.
- **FR-010**: System MUST continue to apply the same on-device-equivalent categorization behavior to items added by voice as items added from the app (existing behavior, unchanged in scope by this feature).
- **FR-011**: System MUST ensure a linked Alexa account can only ever read/write the one list designated by the user it is linked to, never another user's list.
- **FR-012**: System MUST NOT change the existing Google Assistant integration; this feature covers Amazon Alexa only.
- **FR-013**: If a user's designated voice list is shared with other household members, voice-driven changes MUST reach those other members through the same sync behavior already used for any other member's changes, with no Alexa-specific exception.
- **FR-014**: When a household member's identity is a signed-in Google account, the household members drawer MUST display that member's Google name and/or email in place of the owner-assigned nickname used for anonymous, device-based members.
- **FR-015**: System MUST allow Google sign-in to complete successfully from Amazon's account-linking screen even when the signing-in user has never opened the Food Manager app or designated a voice list, creating the User Account and Alexa Account Link at that point.
- **FR-016**: System MUST distinguish, in its voice response, between an Alexa account with no linked User Account (respond: link your account) and a linked User Account with no designated voice list (respond: choose a list in the app), directing the user to the correct next step in each case.

### Key Entities

- **User Account**: A person's persistent signed-in identity in the app, established via Google Sign-In, carrying that person's Google name and/or email. New concept for the app — not tied to a single device, and independent of whether any of the user's lists are shared with anyone else. Visible to other household members via the existing members drawer, replacing the owner-assigned nickname used for anonymous device-based members.
- **Alexa Account Link**: The record produced when an Amazon Alexa account completes account-linking, associating it with one User Account. Replaced, not duplicated, if the same Alexa account later re-links as a different user.
- **Voice List Designation**: Identifies which one of a signed-in user's own lists (shared or not) voice commands read from and write to; changeable without breaking an existing Alexa Account Link.
- **Household** *(existing)*: The server-side entity a list belongs to once it becomes server-authoritative, whether that happened via sharing with another person or via being designated a voice list; unchanged by this feature except that a second path (voice-list designation) can now also create it. If the device signing in with Google already belongs to a household (via the existing invite-code membership), the Google identity attaches to that same household rather than starting a separate one.
- **Shopping List** *(existing)*: The list voice commands operate against once designated; ownership and sharing state work exactly as they do today.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A user can go from signing in and designating a voice list to a successfully linked Alexa account in under 3 minutes.
- **SC-002**: 100% of voice add/edit/delete requests from a linked Alexa account apply only to that user's designated list, verified across multiple simultaneously-linked users with zero cross-account leakage.
- **SC-003**: A user speaking a command to an unlinked Alexa account receives a clear instruction to link their account on the first attempt, 100% of the time, with no list modified.
- **SC-004**: After a user disconnects their Alexa link, that Alexa account is unable to perform any voice add/edit/delete within 1 minute.
- **SC-005**: A user can change their designated voice list and have voice commands reflect the change immediately, without repeating Amazon's account-linking step.
- **SC-006**: A user can link a list to Alexa that has never been shared with anyone else, with zero impact on any other person's data or experience.

## Assumptions

- Google Sign-In is the only identity provider needed for v1 (no email/password, Apple, Facebook, etc.).
- The existing anonymous device-and-invite-code household sharing mechanism remains unchanged and continues to work independently of accounts; Google Sign-In is an additional identity type layered on top of the existing household/membership model (which was already designed to support new identity types), not a replacement for it.
- A user's list becomes server-authoritative once designated as a voice list, exactly as already happens when a list is first shared with another person — consistent with the existing local-first/opt-in-sync principle, just triggered by a second kind of action.
- A user must already have at least one list, created through the app's normal list-creation flow, before they can designate a voice list; this feature does not add new list-creation flows.
- Only the owner of a list can designate it as a voice list; a member who merely joined someone else's shared list cannot designate it on the owner's behalf.
- Cross-device reconciliation when the same Google account is used on multiple devices with pre-existing separate local lists is a general consequence of introducing accounts, not something this feature needs to solve.
