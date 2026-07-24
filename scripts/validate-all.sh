#!/usr/bin/env bash
###############################################################################
# validate-all.sh — everything CI checks, runnable locally before pushing.
#
# Catching a formatting error here costs seconds. Catching it in the pipeline
# costs a round trip and a red build in front of the team.
###############################################################################
set -uo pipefail

readonly ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

readonly GREEN=$'\033[0;32m' RED=$'\033[0;31m' YELLOW=$'\033[0;33m' RESET=$'\033[0m'
FAILED=0

run() {
    local name="$1"; shift
    printf '\n\033[1m▸ %s\033[0m\n' "$name"

    if ! command -v "$1" >/dev/null 2>&1; then
        printf '%s  skipped — %s not installed%s\n' "$YELLOW" "$1" "$RESET"
        return
    fi

    if "$@"; then
        printf '%s  ✓ %s%s\n' "$GREEN" "$name" "$RESET"
    else
        printf '%s  ✗ %s%s\n' "$RED" "$name" "$RESET"
        FAILED=1
    fi
}

# ------------------------------------------------------------- terraform
run "terraform fmt" terraform fmt -check -recursive infrastructure/terraform

if command -v terraform >/dev/null 2>&1; then
    for env in dev staging prod; do
        printf '\n\033[1m▸ terraform validate (%s)\033[0m\n' "$env"
        # -backend=false so validation needs no AWS credentials.
        ( cd "infrastructure/terraform/environments/$env" \
            && terraform init -backend=false -input=false >/dev/null \
            && terraform validate ) || FAILED=1
    done
fi

run "tflint" tflint --recursive --chdir=infrastructure/terraform
run "IaC security scan" trivy config infrastructure/terraform --severity HIGH,CRITICAL --exit-code 1

# --------------------------------------------------------------- ansible
run "ansible-lint" ansible-lint infrastructure/ansible
run "ansible syntax" ansible-playbook infrastructure/ansible/playbooks/site.yml --syntax-check

# ------------------------------------------------------------ kubernetes
run "yamllint" yamllint -c .yamllint kubernetes/ monitoring/ gitops/

if command -v kustomize >/dev/null 2>&1; then
    for overlay in dev staging prod; do
        printf '\n\033[1m▸ kustomize build (%s)\033[0m\n' "$overlay"
        kustomize build "kubernetes/overlays/$overlay" >/dev/null || FAILED=1
    done
fi

run "manifest policy scan" trivy config kubernetes/ --severity HIGH,CRITICAL

# ------------------------------------------------------------------ helm
run "helm lint" helm lint kubernetes/helm/ivolve-platform \
    -f kubernetes/helm/ivolve-platform/values-prod.yaml

# ----------------------------------------------------------------- shell
run "shellcheck" shellcheck scripts/*.sh

# --------------------------------------------------------------- secrets
# The last line of defence before a credential reaches the remote.
run "secret scan" gitleaks detect --no-banner --redact

printf '\n'
if (( FAILED )); then
    printf '%sValidation failed.%s\n' "$RED" "$RESET"
    exit 1
fi
printf '%sAll checks passed.%s\n' "$GREEN" "$RESET"
