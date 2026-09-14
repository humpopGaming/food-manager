# Redesign component library stays in-repo, not extracted to a separate package

Context: planning a full app redesign (Stitch-derived design, `specs/0NN-app-redesign/`) that rebuilds `src/FoodManager.Flutter/lib/design/` from scratch. The existing library was already intended to be reusable but "never did what I wanted" (user), so a prior attempt at this kind of extraction didn't pay off.

Decision: the new component library stays inside `lib/design/` in this repo. It is not split into a separate Dart/Flutter package, even though the long-term goal is still a library usable across projects. Each new component is built inline in the page that needs it first, approved against the Stitch design, and only then promoted into `lib/design/` — proving the component in-app before ever considering extraction again.

Why: extracting to a standalone package now would repeat the same premature-abstraction mistake that made the previous attempt fail — a component boundary decided before real usage proved it out. Keeping everything in-repo but disciplined (composable where it earns its keep, duplicated where that's simpler, named/located so overlaps are visible) leaves a real extraction path open later without paying its cost today.

Consequences: during the page-by-page rebuild, old `lib/design/` components with zero remaining callers are deleted immediately; ones still used by not-yet-redesigned pages are marked `@Deprecated` (noting the replacement) until their last caller converts, then deleted in a final cleanup pass. The app must never be left non-buildable mid-transition.
