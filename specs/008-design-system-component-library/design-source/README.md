# Local mirror of the Claude Design prototype project

This directory is a local, read-only mirror of the ground-truth Claude Design project
(`766524e8-d2c7-4bfd-afa8-538a20382724`, "Food manager") referenced throughout
`specs/008-design-system-component-library/spec.md`. It exists because the `DesignSync`
tool that can read that project live is only available in the orchestrating session, not
in spawned subagents — so every subagent must use these local files instead of trying to
call `DesignSync` itself (it will not be present and the call will fail).

**`Food Manager.dc.html`** is the single most important file here — it is the live
prototype's actual source (HTML/CSS/JS), mirrored in full (144KB, not truncated), pulled
2026-08-15. It is the highest-authority ground truth per spec.md's hierarchy: read it,
don't guess. Search it for the screen/component you're building (top nav, item rows,
sheets, toasts, etc.) — behavior lives in its inline `<script>`/event-handler logic, not
just the markup.

Also mirrored: `tokens/*.css` (colors/spacing/typography — already ported to
`src/FoodManager.Flutter/lib/design/tokens/*.dart`, prefer the Dart versions, these are
for cross-checking), `components/**/*.{jsx,prompt.md}` (static reference implementations
— anatomy only, not full behavior, see spec.md's ground-truth hierarchy), `readme.md`,
`styles.css`.

**Not mirrored**: `screenshots/*.png`, `uploads/*.png`, the five `*Spec.dc.html`
functional/visual spec printouts, `guidelines/*.card.html`. If you genuinely need one of
these (e.g. to visually verify a specific pixel value `Food Manager.dc.html`'s CSS leaves
ambiguous), say so explicitly in your final report rather than guessing — the
orchestrating session can fetch it via `DesignSync` on request. Don't block on it if the
`.dc.html` source already answers your question.

**Superseded, do not use**: nothing from the old `13df384c-a51e-4ef4-8455-c1cfe75883ea`
project (not mirrored here at all, on purpose).
