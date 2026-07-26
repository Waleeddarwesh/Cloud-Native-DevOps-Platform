#!/usr/bin/env bash
###############################################################################
# bootstrap-platform.sh — build an entire environment from nothing.
#
#   ./scripts/bootstrap-platform.sh dev
#   ./scripts/bootstrap-platform.sh prod --skip-terraform
#
# Order is not negotiable: state backend, infrastructure, then configuration.
# Each phase is individually re-runnable, so a failure part way through is
# recovered by fixing the cause and running again rather than by starting over.
###############################################################################
set -euo pipefail

readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly ROOT_DIR="$(dirname "$SCRIPT_DIR")"
readonly TF_DIR="$ROOT_DIR/infrastructure/terraform"
readonly ANSIBLE_DIR="$ROOT_DIR/infrastructure/ansible"

ENVIRONMENT="${1:-}"
SKIP_TERRAFORM=false
SKIP_ANSIBLE=false

# ------------------------------------------------------------------ output
readonly RED=$'\033[0;31m' GREEN=$'\033[0;32m' YELLOW=$'\033[0;33m'
readonly BLUE=$'\033[0;34m' RESET=$'\033[0m'

log()  { printf '%s[%s]%s %s\n' "$BLUE"  "$(date +%H:%M:%S)" "$RESET" "$*"; }
ok()   { printf '%s  ✓%s %s\n' "$GREEN" "$RESET" "$*"; }
warn() { printf '%s  !%s %s\n' "$YELLOW" "$RESET" "$*" >&2; }
die()  { printf '%s  ✗%s %s\n' "$RED"   "$RESET" "$*" >&2; exit 1; }

usage() {
    cat <<'USAGE'
Usage: bootstrap-platform.sh <dev|staging|prod> [options]

Options:
  --skip-terraform    Infrastructure already exists; configure it only
  --skip-ansible      Provision infrastructure and stop
  -h, --help          This message

Phases:
  1. Preflight        required tooling and credentials
  2. State backend    S3 bucket + DynamoDB lock table (idempotent)
  3. Terraform        VPC, EC2, RDS, ECR, IAM, ALB, monitoring, backup
  4. Inventory        derive Ansible inventory from Terraform outputs
  5. Ansible          kubeadm cluster, CI/CD stack, monitoring, ArgoCD
  6. Verify           prove the cluster and the pipeline are actually up
USAGE
}

# --------------------------------------------------------------- arguments
while [[ $# -gt 0 ]]; do
    case "$1" in
        dev|staging|prod)  ENVIRONMENT="$1"; shift ;;
        --skip-terraform)  SKIP_TERRAFORM=true; shift ;;
        --skip-ansible)    SKIP_ANSIBLE=true; shift ;;
        -h|--help)         usage; exit 0 ;;
        *)                 die "Unknown argument: $1 (try --help)" ;;
    esac
done

[[ -n "$ENVIRONMENT" ]] || { usage; die "An environment is required"; }

# --------------------------------------------------------------- preflight
preflight() {
    log "Phase 1/6 — preflight"

    local missing=()
    for tool in terraform ansible ansible-playbook aws kubectl helm jq; do
        command -v "$tool" >/dev/null 2>&1 || missing+=("$tool")
    done

    (( ${#missing[@]} == 0 )) || die "Missing required tools: ${missing[*]}"

    # Fail here rather than three minutes into a terraform apply.
    aws sts get-caller-identity >/dev/null 2>&1 \
        || die "AWS credentials are not valid. Run 'aws configure' or export a profile."

    local account
    account="$(aws sts get-caller-identity --query Account --output text)"
    ok "AWS account $account"

    [[ -f "$TF_DIR/environments/$ENVIRONMENT/terraform.tfvars" ]] \
        || die "Missing $TF_DIR/environments/$ENVIRONMENT/terraform.tfvars (copy the .example and fill it in)"

    [[ -f "$ANSIBLE_DIR/group_vars/vault.yml" ]] \
        || warn "No encrypted vault at group_vars/vault.yml — the Ansible phase will fail without it"

    ok "preflight complete"
}

# --------------------------------------------------------- state backend
bootstrap_state() {
    log "Phase 2/6 — remote state backend"

    pushd "$TF_DIR/bootstrap" >/dev/null

    terraform init -input=false

    # Already-existing resources make this a no-op; the module marks them
    # prevent_destroy so a re-run can never delete the state bucket.
    if terraform plan -detailed-exitcode -input=false >/dev/null 2>&1; then
        ok "state backend already current"
    else
        terraform apply -auto-approve -input=false
        ok "state backend created"
    fi

    popd >/dev/null
}

# -------------------------------------------------------------- terraform
provision_infrastructure() {
    if [[ "$SKIP_TERRAFORM" == true ]]; then
        warn "skipping Terraform (--skip-terraform)"
        return
    fi

    log "Phase 3/6 — infrastructure ($ENVIRONMENT)"

    pushd "$TF_DIR/environments/$ENVIRONMENT" >/dev/null

    terraform init -input=false
    terraform fmt -check -recursive || warn "terraform fmt would change files"
    terraform validate

    terraform plan -input=false -out=tfplan

    # Production changes are never applied unattended from a shell script.
    if [[ "$ENVIRONMENT" == "prod" ]]; then
        echo
        warn "About to apply the above plan to PRODUCTION."
        read -r -p "Type the environment name to continue: " confirm
        [[ "$confirm" == "prod" ]] || die "aborted"
    fi

    terraform apply -input=false tfplan
    rm -f tfplan

    ok "infrastructure ready"
    popd >/dev/null
}

# -------------------------------------------------------------- inventory
build_inventory() {
    log "Phase 4/6 — Ansible inventory from Terraform state"

    pushd "$TF_DIR/environments/$ENVIRONMENT" >/dev/null

    local bastion_ip
    bastion_ip="$(terraform output -raw bastion_public_ip)"
    [[ -n "$bastion_ip" ]] || die "could not read bastion_public_ip from Terraform output"

    # The dynamic inventory reaches private nodes through this host, so the
    # ProxyCommand is assembled from a live Terraform output rather than a
    # value someone remembered to update.
    export IVOLVE_BASTION_IP="$bastion_ip"
    echo "export IVOLVE_BASTION_IP=$bastion_ip" > "$ROOT_DIR/.env.$ENVIRONMENT"

    ok "bastion $bastion_ip"
    popd >/dev/null

    pushd "$ANSIBLE_DIR" >/dev/null
    ansible-galaxy collection install -r requirements.yml >/dev/null
    ansible-inventory --graph || die "dynamic inventory returned nothing — check EC2 tags"
    popd >/dev/null
}

# ---------------------------------------------------------------- ansible
configure_platform() {
    if [[ "$SKIP_ANSIBLE" == true ]]; then
        warn "skipping Ansible (--skip-ansible)"
        return
    fi

    log "Phase 5/6 — platform configuration"

    pushd "$ANSIBLE_DIR" >/dev/null

    # Instances need a moment after creation before sshd answers.
    log "waiting for SSH on every discovered host"
    local attempt=0
    until ansible all -m ping >/dev/null 2>&1; do
        (( ++attempt < 20 )) || die "hosts did not become reachable"
        sleep 15
    done
    ok "all hosts reachable"

    ansible-playbook playbooks/site.yml --diff

    ok "platform configured"
    popd >/dev/null
}

# ----------------------------------------------------------------- verify
verify() {
    log "Phase 6/6 — verification"
    "$SCRIPT_DIR/health-check.sh" "$ENVIRONMENT"
}

main() {
    log "Bootstrapping the iVolve platform — environment: $ENVIRONMENT"
    preflight
    bootstrap_state
    provision_infrastructure
    build_inventory
    configure_platform
    verify

    echo
    ok "Environment '$ENVIRONMENT' is up."
    cat <<EOF

  Next:
    source .env.$ENVIRONMENT
    ./scripts/get-kubeconfig.sh $ENVIRONMENT
    kubectl get nodes

  Endpoints are printed by:
    cd infrastructure/terraform/environments/$ENVIRONMENT && terraform output

EOF
}

main "$@"
