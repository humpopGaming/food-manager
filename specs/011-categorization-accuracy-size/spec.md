# Feature Specification: Categorization Accuracy & Model Size

**Feature Branch**: `worktree-categorization-accuracy-and-size`

**Created**: 2026-08-21

**Status**: Draft

**Input**: User description: "Replace the current single-category-name-embedding comparison in AiCategorizationService with a weighted k-NN match (k=5, similarity-weighted vote) over a unified pool of: (1) real user corrections from corrections.json — now storing each item's embedding alongside the correction record at write time, weight x1.0; (2) a new curated seed dictionary of ~300-500 common grocery items mapped to ~15-20 generic labels, with embeddings precomputed offline and shipped as a data asset, weight x0.7, associated to whichever user category is closest to that generic label (resolved once, cached); (3) the bare category-name embedding as a permanent fallback baseline, weight x0.5. Matching, weighting, and scoping stay global/per-device — no household/list scoping added. Separately, convert assets/model/model.onnx to fp16 via a small checked-in Python script (86MB to ~45MB, no quality loss), verified against a handful of test strings. Accuracy is validated via a new hand-labeled test fixture (~40-60 item to expected-category pairs) asserting an overall accuracy threshold rather than per-item exactness. Trimming libonnxruntime.so to a minimal build is explicitly deferred to a follow-up feature."

## Clarifications

### Session 2026-08-21

- Q: SC-004 says suggestions must appear with "no user-perceptible added delay" — what concrete latency target should this be tested against? → A: Suggestion completes within ~300ms of item entry.
- Q: FR-005 says a category gets a seed-data boost only if it's "reasonably close" to a built-in generic label — what threshold? → A: Reuse the app's existing 0.35 confidence threshold, consistent with current categorization behavior.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Adding an item picks a sensibly correct category more often (Priority: P1)

A user adds a new item to their shopping list (e.g. "cheddar", "spinach", "paper towels"). The app suggests a category for it. Today this suggestion is frequently wrong because it only compares the item's meaning against the bare name of each category. After this feature, the suggestion draws on a much richer signal — common grocery knowledge plus (if any exist) the user's own past corrections — so items the user has never manually corrected before are still categorized sensibly on first try.

**Why this priority**: This is the core accuracy problem driving the feature — it's the everyday moment where the current behavior visibly disappoints the user.

**Independent Test**: Can be fully tested by adding a representative set of common grocery items to a fresh list (no prior corrections) and confirming a materially higher fraction land in the category a person would expect, compared to the current bare-category-name matching.

**Acceptance Scenarios**:

1. **Given** a user has default or newly created categories and no correction history, **When** they add a common grocery item (e.g. "cheddar"), **Then** the app suggests the category a reasonable person would pick for it (e.g. a dairy-labeled category), not "Uncategorized" or an unrelated category.
2. **Given** a user has categories with unconventional names that don't closely match any common grocery grouping (e.g. "Party Supplies"), **When** they add an item that doesn't fit any built-in grocery knowledge, **Then** the app falls back to its existing category-name-similarity behavior rather than forcing a bad match.

---

### User Story 2 - The app learns from a user's own corrections over time (Priority: P2)

When a user drags an item into a different category than the one the app suggested, that correction is remembered. The next time the user (or the app) encounters that same or a similar item, the app favors the category the user actually chose, not just its generic first guess.

**Why this priority**: This closes a gap where the app already collects this signal (recorded corrections) but currently never uses it, so users experience the same mistake repeating indefinitely today. Fixing this compounds in value the longer someone uses the app.

**Independent Test**: Can be fully tested by correcting an item's category once, then adding the same item name again later, and confirming the app now suggests the corrected category.

**Acceptance Scenarios**:

1. **Given** a user has previously corrected "oat milk" from "Uncategorized" to a category named "Fridge", **When** they later add "oat milk" again, **Then** the app suggests "Fridge".
2. **Given** a user has corrected several different items into the same category, **When** they add a new, related item they've never entered before, **Then** the app is at least as likely to suggest that category as it would be from generic grocery knowledge alone, reflecting the user's own pattern.

---

### User Story 3 - The app stays small to install and fast to respond (Priority: P3)

A user installing the app from the Play Store sees a substantially smaller download/install size than before, and category suggestions still appear without any noticeable delay when adding an item.

**Why this priority**: Addresses the app's oversized install footprint (largely attributable to the bundled on-device model) without regressing the responsiveness the categorization feature depends on. Lower priority than the accuracy stories because it's a size/perception improvement rather than a correctness fix, but it's a concrete, user-visible outcome in its own right.

**Independent Test**: Can be fully tested by comparing installed app size before and after the change, and by timing category-suggestion response after adding an item, both on a representative device.

**Acceptance Scenarios**:

1. **Given** the app is built for release, **When** its installed size is measured, **Then** it is meaningfully smaller than before this feature, driven by a smaller bundled on-device model.
2. **Given** a user adds an item to their list, **When** the app computes a category suggestion (against corrections, seed data, and category names combined), **Then** the suggestion appears with no perceptible added delay compared to today's single-comparison approach.

---

### Edge Cases

- What happens when a user has zero categories other than "Uncategorized"? The app falls back to "Uncategorized" as it does today — there is nothing to suggest.
- What happens when a user has zero correction history (fresh install)? Suggestions rely on seed data and category-name matching only; this must already be an improvement over today's category-name-only baseline (User Story 1).
- What happens when an item's name is nonsense, empty, or purely numeric? The app returns "Uncategorized", matching current behavior for empty input.
- What happens when a user's category name doesn't resemble any of the built-in seed labels closely enough (e.g. a highly idiosyncratic category)? That category receives no seed-data boost and is scored on corrections and its own name only, same as today's behavior for that category.
- What happens when a user corrects an item to a category, then later deletes that category? The stored correction becomes orphaned (points at a category ID that no longer exists) and is simply excluded from matching going forward, since there is no category left for it to boost.
- What happens on very first use, before the on-device model has finished loading? Matches current behavior — categorization is unavailable until the model is ready, with "Uncategorized" or a wait as the existing fallback.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: The system MUST suggest a category for a newly entered item by combining evidence from the user's own past corrections, a built-in set of common grocery-item knowledge, and each category's own name — rather than the category name alone.
- **FR-002**: When a user manually recategorizes an item, the system MUST retain enough information about that correction (including the item's meaning, not just its literal text) that future, similarly-worded items can benefit from it.
- **FR-003**: The system MUST weight a user's own past corrections more heavily than built-in grocery knowledge, and built-in grocery knowledge more heavily than a category's bare name, when these signals disagree.
- **FR-004**: The system MUST ship with a built-in reference set of common grocery items and their typical groupings, usable even for a household with no correction history yet.
- **FR-005**: The system MUST determine, per user category, which parts of the built-in reference set (if any) are relevant to it, based on how closely that category's name matches the built-in groupings, using the same minimum-confidence threshold (0.35) already used elsewhere in categorization — categories with no match at or above that threshold receive no boost from the built-in data.
- **FR-006**: The system MUST continue to fall back to "Uncategorized" when no category — via correction history, built-in knowledge, or category name — reaches a minimum confidence.
- **FR-007**: The system MUST reduce the size of the bundled on-device categorization model without changing its categorization behavior (i.e., the smaller model must produce suggestions equivalent to the current model for the same input).
- **FR-008**: The system MUST keep all categorization processing on-device, with no new network dependency introduced.
- **FR-009**: The system MUST keep correction history and built-in grocery knowledge global to the device (not scoped per shopping list or household), consistent with how categories are scoped today.
- **FR-010**: The system MUST have an automated way to measure categorization accuracy against a representative, known-correct set of items, so future changes can be checked against a baseline.

### Key Entities

- **Category Correction**: A record of a user manually moving an item to a different category than what was suggested. Represents the item's name, the category it was originally suggested into, the category the user chose instead, when it happened, and now also a representation of the item's meaning so it can be compared against future items.
- **Seed Grocery Reference**: Built-in, shipped-with-the-app knowledge mapping common grocery item names to a small set of generic groupings (e.g. dairy, produce, bakery). Not tied to any specific user's categories directly — it's matched against each user's actual categories at runtime.
- **Category**: Existing entity, unchanged in shape — a user-defined grouping that items can be suggested into or manually assigned to.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: On a representative, hand-verified set of common grocery items with no prior correction history, at least 80% receive the category a person would expect.
- **SC-002**: After a user corrects an item's category once, adding that same item again suggests the corrected category, 100% of the time (deterministic, not probabilistic).
- **SC-003**: The app's installed size, as reported by the Play Store, decreases by at least 35 MB from its current ~96.9 MB.
- **SC-004**: Category suggestions complete within ~300ms of item entry, matching the responsiveness users experience today.
- **SC-005**: The categorization behavior change introduces no new crashes or failures to categorize (falling back to "Uncategorized") beyond the current baseline rate.

## Assumptions

- The existing bundled model (`all-MiniLM-L6-v2`, ~86 MB fp32 ONNX) is the one being resized; no different model architecture is being adopted in this feature.
- "No quality loss" from the model size reduction means the smaller model's output is numerically close enough to the original that it does not change which category would be suggested for the same item, verified via a small set of comparison strings rather than the full accuracy fixture.
- The built-in grocery reference set is authored/curated as part of this feature (approximately 300-500 items across roughly 15-20 generic groupings) rather than sourced from an existing licensed dataset.
- Corrections and the built-in reference set remain unscoped (global per device), matching the current unscoped category model — this does not anticipate future per-household or per-list scoping.
- No backward-compatibility handling is required for existing correction records without a stored meaning-representation, since this app has not yet been released to users.
- Reducing the bundled native inference library size (separate from the model file itself) is out of scope for this feature and is intentionally deferred to a follow-up feature. **Follow-up scope, for whichever agent/session picks it up next**: trim `libonnxruntime.so` (vendored under `src/FoodManager.Flutter/third_party/onnxruntime/android/src/main/jniLibs/`) from the full ONNX Runtime build to a minimal/mobile build selecting only the ops `model.onnx` actually uses. Current per-ABI sizes: `arm64-v8a` 13.5MB, `armeabi-v7a` 9.8MB, `x86` 16.8MB, `x86_64` 16.5MB — target roughly 3-5MB per ABI. Requires rebuilding ONNX Runtime from source with a minimal build config, for all four ABIs, and carries real risk of breaking inference if an op is stripped incorrectly — validate against this feature's accuracy fixture (`integration_test/categorization_accuracy_test.dart`) and parity fixture (`integration_test/embedder_parity_test.dart`) before considering it done. Orthogonal to accuracy; start this only once this feature has shipped and been tested.
