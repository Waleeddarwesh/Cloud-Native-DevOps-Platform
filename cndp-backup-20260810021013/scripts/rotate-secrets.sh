#!/usr/bin/env bash
###############################################################################
# rotate-secrets.sh — rotate a platform credential end to end.
#
#   ./scripts/rotate-secrets.sh prod ci/github
#
# Rotation only counts when every consumer picks up the new value. This updates
# Secrets Manager and then forces the consumers to re-read it, rather than
# leaving a stale credential cached in a running process.
###############################################################################
set -euo pipefail

ENVIRONMENT="${1:?usage: rotate-secrets.sh <environment> <secret-path>}"
SECRET_PATH="${2:?usage: rotate-secrets.sh <environment> <secret-path>}"
SECRET_ID="ivolve-${ENVIRONMENT}/${SECRET_PATH}"

command -v aws >/dev/null || { echo "aws cli required" >&2; exit 1; }

aws secretsmanager describe-secret --secret-id "$SECRET_ID" >/dev/null \
    || { echo "no such secret: $SECRET_ID" >&2; exit 1; }

echo "Rotating $SECRET_ID"

# Read without echoing, so the value never reaches shell history or scrollback.
read -rsp "New value: " NEW_VALUE
echo

[[ -n "$NEW_VALUE" ]] || { echo "empty value refused" >&2; exit 1; }

# put-secret-value creates a new version and labels the old one AWSPREVIOUS,
# so a bad rotation is recoverable rather than terminal.
aws secretsmanager put-secret-value \
    --secret-id "$SECRET_ID" \
    --secret-string "$NEW_VALUE" >/dev/null

unset NEW_VALUE
echo "Secrets Manager updated."

# External Secrets refreshes on its own hourly interval; the annotation forces
# an immediate reconcile so the rotation takes effect now, not eventually.
if kubectl get externalsecret -A -o name 2>/dev/null | grep -q .; then
    echo "Forcing an External Secrets refresh"
    kubectl annotate externalsecret --all --all-namespaces \
        "force-sync=$(date +%s)" --overwrite >/dev/null
fi

# Jenkins reads CI credentials from environment variables set at service start,
# so a rotation is not live until the controller restarts.
if [[ "$SECRET_PATH" == ci/* ]]; then
    cat <<'NOTE'

  This is a CI credential. Jenkins loads it at service start, so the controller
  is still using the old value. Re-render the systemd override and restart it:

    cd infrastructure/ansible
    ansible-playbook playbooks/30-cicd-stack.yml --tags jenkins

NOTE
fi

echo "Rotation complete. The previous version is retained as AWSPREVIOUS."
