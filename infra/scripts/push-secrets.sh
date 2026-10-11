#!/usr/bin/env bash
# Populate AWS Secrets Manager for one environment from the current Azure App Service config.
# The maintainer runs this — it moves real OAuth client secrets, which must not pass through
# Terraform state, CI, or an agent.
#
# Usage:  ./push-secrets.sh dev|prod            (Google + Alexa, from Azure)
#         ./push-secrets.sh dev|prod sign-in    (spec 030: Microsoft, Amazon, email-code key)
#
# `sign-in` reads MICROSOFT_CLIENT_ID/MICROSOFT_CLIENT_SECRET and AMAZON_LWA_CLIENT_ID/
# AMAZON_LWA_CLIENT_SECRET from your environment (set only the ones you have; a missing pair is
# skipped and that method stays unavailable) and generates the email-code HMAC key if it has none
# yet. Nothing is read from or written to Azure, Terraform state or CI.
#
# Requires:
#   - az   CLI, logged in, with read access to the Food Manager prod resource group
#   - aws  CLI, logged in, with secretsmanager:PutSecretValue on secret-foodmgr-*
#   - The Terraform stack for <env> already applied (the secret containers must exist).
set -euo pipefail

ENV="${1:?usage: push-secrets.sh dev|prod}"
case "$ENV" in dev|prod) ;; *) echo "env must be dev or prod"; exit 1;; esac

MODE="${2:-}"
REGION="eu-west-1"

# Secret values must never appear on a command line (any local user can read the process list):
# the JSON goes through a private temp file and aws-cli reads it with file://, and python gets the
# client id/secret from the environment, not argv. (The PowerShell version does the same.)
#
# The temp file is removed however the script ends: on normal exit, and on Ctrl-C / a killed aws
# process (INT/TERM), which would otherwise leave the secret JSON in the temp directory (under Git
# Bash on Windows umask 077 does not restrict the NTFS ACLs). `tmp` is deliberately not local so the
# traps can still see it after the function has returned.
tmp=""
cleanup_tmp() { if [ -n "$tmp" ]; then rm -f "$tmp"; fi; }
trap cleanup_tmp EXIT
trap 'cleanup_tmp; exit 130' INT
trap 'cleanup_tmp; exit 143' TERM

push_json() { # secret-id, json on stdin
  local rc=0
  tmp="$(umask 077 && mktemp)"
  cat > "$tmp"
  aws secretsmanager put-secret-value --region "$REGION" --secret-id "$1" --secret-string "file://$tmp" >/dev/null || rc=$?
  cleanup_tmp
  tmp=""
  return "$rc"
}

client_json() { # reads CLIENT_ID / CLIENT_SECRET from the environment
  python -c 'import json,os;print(json.dumps({"client_id":os.environ["CLIENT_ID"],"client_secret":os.environ["CLIENT_SECRET"]}))'
}

if [ "$MODE" = "sign-in" ]; then
  if [ -n "${MICROSOFT_CLIENT_ID:-}" ] && [ -n "${MICROSOFT_CLIENT_SECRET:-}" ]; then
    echo "==> Writing secret-foodmgr-microsoft-oauth-$ENV"
    CLIENT_ID="$MICROSOFT_CLIENT_ID" CLIENT_SECRET="$MICROSOFT_CLIENT_SECRET" client_json | push_json "secret-foodmgr-microsoft-oauth-$ENV"
  else
    echo "==> Skipping Microsoft (MICROSOFT_CLIENT_ID / MICROSOFT_CLIENT_SECRET not set)"
  fi
  if [ -n "${AMAZON_LWA_CLIENT_ID:-}" ] && [ -n "${AMAZON_LWA_CLIENT_SECRET:-}" ]; then
    echo "==> Writing secret-foodmgr-amazon-lwa-$ENV"
    CLIENT_ID="$AMAZON_LWA_CLIENT_ID" CLIENT_SECRET="$AMAZON_LWA_CLIENT_SECRET" client_json | push_json "secret-foodmgr-amazon-lwa-$ENV"
  else
    echo "==> Skipping Amazon (AMAZON_LWA_CLIENT_ID / AMAZON_LWA_CLIENT_SECRET not set)"
  fi
  if aws secretsmanager get-secret-value --region "$REGION" --secret-id "secret-foodmgr-email-code-hmac-$ENV" >/dev/null 2>&1; then
    echo "==> Email-code HMAC key already set; leaving it (rotating it invalidates codes in flight)"
  else
    echo "==> Generating and writing secret-foodmgr-email-code-hmac-$ENV"
    python -c 'import json,secrets;print(json.dumps({"hmac_key":secrets.token_hex(32)}))' | push_json "secret-foodmgr-email-code-hmac-$ENV"
  fi
  echo "==> Done (sign-in secrets for env=$ENV). The API reads them on its next cold start."
  exit 0
fi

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
