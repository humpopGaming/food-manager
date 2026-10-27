# UI Contract: Alexa help page

No API contract changes. The page uses the existing by-account link check (`POST /link-status/poll`, bearer session token).

## Cards (headline and steps are the contract; final wording re-verified on device)

| Reason | Headline | Steps | Primary | Secondary |
|---|---|---|---|---|
| `notLinked` | Alexa isn't linked yet | 1. Open the Alexa app and find the Food Manager skill (More > Skills & Games > Your Skills). 2. Tap Enable to Use. 3. Sign in with {methods}, the same method you use here. 4. Come back here. | Check again | Signed in to Alexa another way? Add that sign-in method |
| `relinkInAlexa` | Alexa still thinks it's connected | 1. Open the Alexa app > More > Skills & Games > Your Skills > Food Manager. 2. Tap Disable Skill, then Enable to Use. 3. Sign in with {methods}. 4. Come back here. | Check again | none |
| `signInFailed` | We couldn't confirm your sign-in | 1. Check again. 2. If it keeps happening, sign out and back in from Settings. | Check again | none |
| `network` | No connection right now | none (we retry by ourselves when you're back online) | Check again | none |
| `server` | A problem on our side, not yours | none | Check again | none |
| none (from Settings) | How connecting works | 1. Enable the Food Manager skill in the Alexa app. 2. Sign in with the same method as here. 3. Come back and check. | none | none |

## Behaviour
- Exactly one card above "Still stuck?". Offline replaces any failed-check card with `network`.
- "Still stuck?" is collapsed by default; holds the previous tips and "Copy code" (shows "Code copied"; on clipboard failure shows the code text selectable with "Couldn't copy").
- Auto-detect runs only on a page opened after a failed check. On success: announce "Connected", pop to the Connected screen.
- Automatic checks never show a spinner, message or dialog; the "Check again" button shows its normal busy state only for a user tap.
- All actions at least 48 dp; cards use `FmColorScheme`/`FmRadius` tokens per DESIGN.md; card change and Connected are live-region announced.

## Diagnostics code
`FM-{NL|RL|SI|NW|SV|GN}-{version}-{build}-{yyMMddHHmm UTC}`, e.g. `FM-RL-0.1.023-9-2610191530`.
