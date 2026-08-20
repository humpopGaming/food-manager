# Component Library Review

Owner review of the spec 008 component library, post build-out. Component names below are the exact names shown in the Widgetbook catalog tree (the `name:` on each `WidgetbookComponent`), grouped by the folder they appear under in the viewer.

**How to view**: `deploy/run-widgetbook.ps1` (boots the emulator if needed, then installs/launches the catalog). Use the theme addon in the toolbar to flip dark/light.

## Review table

| Folder | Component name (as shown in library) | Comments |
|---|---|---|
| core | FmChip | these chips must only be big enough to accomodate the text they contain along with the required padding/spacing. They must also allow for the chips to be just clickable when the consumer does not need to have a selectedable option|
| feedback | FmToast | text on these items needs to be more generic |
| list | FmItemRow | unchecked looks good, checked strike through colour is wrong, stuck colour is wrong, density is good, drag to reorder is very wrong! the main apps way of dragging to reorder was working perfectly |
| lists | FmAddCategoryBar | this is very wrong and does not meet the spec, use FmAddItemBar as an example|
| lists | FmAddItemBar | Placeholder text is is clipped at the bottom |
| lists | FmAddListBar | Placeholder text is is clipped at the bottom |
| lists | FmAllDoneNotice | good |
|user stopped| I have stopped reviewing the items as most of them are not even close to meeting the spec ||
| lists | FmCategoryRow | |
| lists | FmCheckedSectionHeader | |
| lists | FmCollaboratorsSheet | |
| lists | FmEditCategorySheet | |
| lists | FmEditItemSheet | |
| lists | FmJoinSharedListSheet | |
| lists | FmListActionsSheet | |
| lists | FmListRow | |
| lists | FmListsHomeEmptyState | |
| lists | FmShareListSheet | |
| lists | FmShoppingEmptyState | |
| lists | FmShoppingProgressBar | |
| nav | FmTopNavBar | |
| overlays | FmBottomSheet | |
| overlays | FmConfirmDialog | |
| settings | FmSettingsGroup | |
| settings | FmSettingsOptionPickerSheet | |
| settings | FmSettingsRow | |
| settings | FmVoiceAssistanceSheet | |
| settings | FmVoiceAssistantDetail | |

## Additional notes from owner

*(space for anything not tied to a specific row above — cross-cutting issues, things missed entirely, overall direction, etc.)*

- all components in this library must be generic components that can be leveraged in any app, allowing any consumer to define the specifics and act as a library in the same way that https://m3.material.io/components does (for example)
- any generic infomration about these components must be documented for all agents to understand how to work with them
- all text needs to be obviously generics unless its communicating what the items does
- I want you to compare what you ahve created with the approved design found here: https://claude.ai/design/p/766524e8-d2c7-4bfd-afa8-538a20382724?file=Food+Manager.dc.html and I have created a spec here: C:\repos\food-manager\specs\008-design-system-component-library\ComponentLibrarySpec.html. ComponentLibrarySpec.html has been converted from a html design to into a design that can be consumed implemented into an android design. Use ComponentLibrarySpec.html  as the source of truth. You need to understand that the approved design that I pointed you to is a web application built to look like an android app but the spec has been converted to be suitable as instructions for the android design
- 

---

## Handover notes for the next agent

**Status as of this handover**: the owner has reviewed the running app/catalog on-device and judged the result a bad job overall. The specifics are not yet captured — they'll land as comments in the table above and/or the "Additional notes" section. **Treat every prior "critic verdict: ours wins" claim in the extraction specs and this session's chat history as unverified marketing until the owner's actual comments say otherwise.** The builder/critic loop this was built with ran entirely through subagents comparing static analysis, computed contrast ratios, and non-rendering widget-test screenshots (real fonts don't load in `flutter test`) against the prototype's *source code* — none of it was a human looking at the running app. That gap is almost certainly why the owner's on-device impression diverges from the recorded verdicts. Don't trust the extraction specs' "PASS" framing at face value; re-derive judgment from what's actually on screen.

### Where things are
- Design system: `src/FoodManager.Flutter/lib/design/` (barrel: `design.dart`).
- Widgetbook catalog entrypoint: `src/FoodManager.Flutter/lib/widgetbook_main.dart`; run via `deploy/run-widgetbook.ps1`.
- Real app entrypoint: `src/FoodManager.Flutter/lib/main.dart`; run via `deploy/run.ps1`.
- Spec/process docs: `specs/008-design-system-component-library/spec.md` (the constitution for this feature — design-first, test-first, ground-truth hierarchy).
- Per-component extraction specs (anatomy/behavior/gaps, one per piece): `specs/008-design-system-component-library/extractions/*.md`.
- Local mirror of the Claude Design prototype source (`Food Manager.dc.html`, tokens, component references) so agents don't need live `DesignSync` access: `specs/008-design-system-component-library/design-source/`. **This mirror was pulled 2026-08-15 — if the prototype has changed since, re-pull before trusting it as ground truth.**
- Progress log from the build session (historical, not a live source of truth going forward): the Artifact published during that session, not in-repo.

### What's done
All 14 inventory pieces are built, exported from `design.dart`, cataloged in Widgetbook, and wired into the real app pages — see the table above for the full component list, and the git history / extraction specs for which `lib/pages/*.dart` file each one replaced ad hoc UI in. One exception: **`FmCollaboratorsSheet` is built and cataloged but deliberately not wired into a real trigger** — no member-email data exists anywhere in the client/server stack yet (traced end to end), so the real "view collaborators" entry point is still a stub. Don't wire it in without a real API behind it.

`preview_main.dart` is retired; its old on-device demo (categorized drag-to-reorder) now lives as a Widgetbook use-case at `lib/design/list/item_row.widgetbook.dart`.

Light mode has **no prototype source anywhere** — the Claude Design prototype (`766524e8-d2c7-4bfd-afa8-538a20382724`) is dark-only. Every light-mode value in `lib/design/tokens/colors.dart` (`FmColorScheme.light()`) is derived, not traced. If the owner's complaints are about light mode specifically, that's expected to need real design iteration, not a bug fix — there's no ground truth to port from.

### Known, already-fixed issue class (don't reintroduce it)
A text/icon contrast bug recurred three times during the build: a fixed color (`colors.checkGlyph`) that's correctly tuned for icon-scale content (WCAG 3:1) was reused for small running text sitting on a `colors.green`/`colors.yellow` fill, which needs the stricter 4.5:1 bar and failed it in light theme. Fixed by adding `FmColorScheme.textOnAccent` (pure black, same value both themes, verified >4.5:1 against both accent colors in both themes — see its doc comment in `colors.dart`). **When adding any new component with text/icons on a green or yellow fill, use `textOnAccent`, not `checkGlyph`, for the text.**

### Verification commands
```powershell
cd src/FoodManager.Flutter
flutter analyze
flutter test          # 393 tests as of this handover; cold compile can take 10+ min
flutter build apk --debug -t lib/widgetbook_main.dart   # catalog
flutter build apk --debug                                # real app
```

### Process notes if resuming with subagents
- Subagents do **not** have access to the `DesignSync` tool (only the orchestrating session does) — point them at the local mirror in `design-source/` instead, or fetch what they need yourself and hand it to them.
- Subagents cannot usefully wait on their own background/monitored processes — this caused repeated stalls this session. Instruct them to run everything as foreground commands with generous timeouts.
- This session hit the account's usage limit multiple times mid-task; resuming a stalled agent via a follow-up message (rather than restarting fresh) preserved context and worked fine.
- Given the owner's assessment, **the next iteration should include actual human/on-device review as part of each component's definition of done, not just automated critic passes** — a subagent screenshotting a widget test with no real fonts loaded is not a substitute for looking at the emulator.
