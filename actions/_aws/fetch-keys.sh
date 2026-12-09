#!/bin/zsh
# Fetch short-lived AWS keys from IAM Identity Center (https://surveysparrow.awsapps.com/start)
# via the AWS CLI, and save them into a service's SVC_ENV_FILE (same file the paste flow writes).
#
#   fetch-keys.sh setup                 open Ghostty on `aws configure sso` (one time)
#   fetch-keys.sh fetch <service-dir>   sso login if needed (browser), export keys, save
#
# Profile: $AWS_KEYS_PROFILE (default "ss-dev"). Secrets never hit argv/env of other processes:
# they go CLI stdout → python → 0600 temp file → svc.sh set-env → 0600 env file.
set -uo pipefail

PROFILE="${AWS_KEYS_PROFILE:-ss-dev}"
START_URL="https://surveysparrow.awsapps.com/start"
SVC="${0:A:h}/../_tmux/svc.sh"

has_profile() { aws configure get sso_session --profile "$PROFILE" >/dev/null 2>&1 || aws configure get sso_start_url --profile "$PROFILE" >/dev/null 2>&1; }

cmd_setup() {
  local script; script=$(mktemp -t devdeck-aws-setup)
  cat > "$script" <<EOF
echo "One-time AWS SSO setup for DevDeck (profile: $PROFILE)"
echo "  SSO start URL:  $START_URL"
echo "  SSO region:     region of the Identity Center (often us-east-1)"
echo "  then pick the account + role you normally use in the portal; profile name: $PROFILE"
echo
aws configure sso --profile $PROFILE
echo; echo "Done. Close this window and press 'Fetch AWS keys' in DevDeck."
rm -f "$script"
exec zsh -i
EOF
  open -na Ghostty.app --args -e zsh -il "$script"
  echo "Opened Ghostty with: aws configure sso --profile $PROFILE (start URL $START_URL)"
}

cmd_fetch() {
  local service_dir=$1
  if ! has_profile; then
    echo "AWS profile '$PROFILE' isn't set up yet. Press 'AWS SSO setup' first (one time)." >&2
    exit 1
  fi
  if ! aws sts get-caller-identity --profile "$PROFILE" >/dev/null 2>&1; then
    echo "SSO session expired or missing: opening the browser for 'aws sso login'. Approve it there…"
    aws sso login --profile "$PROFILE" || { echo "aws sso login failed" >&2; exit 1; }
  fi
  TMP_KEYS=$(mktemp -t devdeck-aws); chmod 600 "$TMP_KEYS"
  trap 'rm -f "$TMP_KEYS"' EXIT
  local tmp=$TMP_KEYS
  aws configure export-credentials --profile "$PROFILE" --format process | python3 -c '
import json, sys
c = json.load(sys.stdin)
print("export AWS_ACCESS_KEY_ID=" + c["AccessKeyId"])
print("export AWS_SECRET_ACCESS_KEY=" + c["SecretAccessKey"])
if c.get("SessionToken"): print("export AWS_SESSION_TOKEN=" + c["SessionToken"])
if c.get("Expiration"): print("export AWS_CREDENTIAL_EXPIRATION=" + c["Expiration"])
' > "$tmp" || { echo "Could not export credentials for profile $PROFILE" >&2; exit 1; }
  local exp; exp=$(grep -o 'AWS_CREDENTIAL_EXPIRATION=.*' "$tmp" | cut -d= -f2)
  DEVDECK_INPUT_FILE="$tmp" "$SVC" set-env "$service_dir" || exit 1
  [[ -n "$exp" ]] && echo "Keys valid until $exp (UTC) = $(TZ=UTC date -j -f '%Y-%m-%dT%H:%M:%S' "${exp%%[Z+]*}" +%s 2>/dev/null | xargs -I{} date -r {} '+%a %H:%M local')"
}

case "${1:-}" in
  setup) cmd_setup ;;
  fetch) cmd_fetch "${2:?service dir}" ;;
  *) echo "usage: fetch-keys.sh setup | fetch <service-dir>" >&2; exit 64 ;;
esac
