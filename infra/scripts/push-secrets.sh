#!/usr/bin/env bash
# Populate AWS Secrets Manager for one environment from the current Azure App Service config.
# The maintainer runs this — it moves real OAuth client secrets, which must not pass through
# Terraform state, CI, or an agent.
#
# Usage:  ./push-secrets.sh dev|prod
#
# Requires:
#   - az   CLI, logged in, with read access to the Food Manager prod resource group
#   - aws  CLI, logged in, with secretsmanager:PutSecretValue on secret-foodmgr-*
#   - The Terraform stack for <env> already applied (the secret containers must exist).
set -euo pipefail

ENV="${1:?usage: push-secrets.sh dev|prod}"
case "$ENV" in dev|prod) ;; *) echo "env must be dev or prod"; exit 1;; esac

AZ_RG="rg-foodmanager-prod-uksouth"
AZ_APP="app-foodmanager-prod-42pt3vaj7pm3u"
REGION="eu-west-1"

echo "==> Reading OAuth config from Azure App Service $AZ_APP"
SETTINGS_JSON="$(az webapp config appsettings list -g "$AZ_RG" -n "$AZ_APP" -o json)"

get() { echo "$SETTINGS_JSON" | python -c "import sys,json;print(next((s['value'] for s in json.load(sys.stdin) if s['name']==sys.argv[1]),''))" "$1"; }

GOOGLE_ID="$(get GoogleSignIn__ClientId)"
GOOGLE_SECRET="$(get GoogleSignIn__ClientSecret)"
ALEXA_ID="$(get Alexa__OAuthClientId)"
ALEXA_SECRET="$(get Alexa__OAuthClientSecret)"

for v in GOOGLE_ID GOOGLE_SECRET ALEXA_ID ALEXA_SECRET; do
  [ -n "${!v}" ] || { echo "ERROR: $v came back empty from Azure config"; exit 1; }
done

echo "==> Writing secret-foodmgr-google-oauth-$ENV"
aws secretsmanager put-secret-value --region "$REGION" \
  --secret-id "secret-foodmgr-google-oauth-$ENV" \
  --secret-string "$(python -c 'import json,sys;print(json.dumps({"client_id":sys.argv[1],"client_secret":sys.argv[2]}))' "$GOOGLE_ID" "$GOOGLE_SECRET")" >/dev/null

echo "==> Writing secret-foodmgr-alexa-oauth-$ENV"
aws secretsmanager put-secret-value --region "$REGION" \
  --secret-id "secret-foodmgr-alexa-oauth-$ENV" \
  --secret-string "$(python -c 'import json,sys;print(json.dumps({"client_id":sys.argv[1],"client_secret":sys.argv[2]}))' "$ALEXA_ID" "$ALEXA_SECRET")" >/dev/null

echo "==> Done. Both secrets populated for env=$ENV."
echo "    (dev can reuse the same OAuth clients as prod, or you can swap in dev-specific"
echo "     values afterwards with: aws secretsmanager put-secret-value --secret-id ...)"
