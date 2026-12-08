# FoodManager.Alexa — source-controlled Alexa skill

The skill definition (manifest, interaction model, account-linking) lives here instead of
only in the Alexa developer console (spec 013). Deploy it with
`deploy/alexa/deploy-skill.ps1 -Env dev|prod`.

## Layout

- `skill-package/skill.json` — manifest. `${SKILL_ENDPOINT_URI}` / `${PRIVACY_POLICY_URL}`
  are rendered per environment by the deploy script. **No secrets:** `testingInstructions`
  is in git, but the reviewer's test username and password are entered in the developer console
  after the last deploy (each deploy wipes them).
- `skill-package/interactionModels/custom/en-GB.json` — utterances/slots. `invocationName`
  is overridden per env ("food manager" / "food manager dev").
- `skill-package/accountLinking.json` — OAuth config template. `${API_BASE_URL}` and the
  `${ALEXA_OAUTH_CLIENT_ID/SECRET}` placeholders are filled from AWS Secrets Manager
  (`secret-foodmgr-alexa-oauth-<env>`) at deploy time.
- `skill-package/assets/images/` — the published icons.

## Environments

| | Skill | Endpoint | Invocation |
|---|---|---|---|
| **prod** | `amzn1.ask.skill.e3aa7758-9e4f-45b9-ab73-c51fbfa882d4` ("Food manager") | `lambda-foodmgr-alexa-prod-euw1` | "food manager" |
| **dev** | *(not yet created — see below)* | `lambda-foodmgr-alexa-dev-euw1` | "food manager dev" |

## First-time dev skill creation

`create-skill-for-vendor` rejects the full publishing manifest (hosted-icon URIs,
example-phrase placeholders). Create the dev skill from a **minimal** manifest first
(`apis.custom` + `manifestVersion` + `publishingInformation.locales.en-GB.name` only),
capture the returned skill id into `infra/dev.tfvars` (`alexa_skill_id`), then run
`deploy/alexa/deploy-skill.ps1 -Env dev` to push the full manifest + model + linking.
