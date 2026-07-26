#!/usr/bin/env bash
###############################################################################
# health-check.sh — prove the platform is actually working, not merely deployed.
#
#   ./scripts/health-check.sh prod
#
# Exits non-zero if any check fails, so it is usable as a CI gate and as a
# post-incident "are we back" command.
###############################################################################
set -uo pipefail   # deliberately not -e: every check must run, then report

ENVIRONMENT="${1:-prod}"
NAMESPACE="ivolve"
[[ "$ENVIRONMENT" == "dev" ]] && NAMESPACE="ivolve-dev"
[[ "$ENVIRONMENT" == "staging" ]] && NAMESPACE="ivolve-staging"

readonly GREEN=$'\033[0;32m' RED=$'\033[0;31m' YELLOW=$'\033[0;33m' RESET=$'\033[0m'

PASS=0
FAIL=0
WARN=0

check() {
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then
        printf '%s ✓ %s%s\n' "$GREEN" "$name" "$RESET"
        (( ++PASS ))
    else
        printf '%s ✗ %s%s\n' "$RED" "$name" "$RESET"
        (( ++FAIL ))
    fi
}

soft_check() {
    local name="$1"; shift
    if "$@" >/dev/null 2>&1; then
        printf '%s ✓ %s%s\n' "$GREEN" "$name" "$RESET"
        (( ++PASS ))
    else
        printf '%s ! %s%s\n' "$YELLOW" "$name" "$RESET"
        (( ++WARN ))
    fi
}

section() { printf '\n\033[1m%s\033[0m\n' "$1"; }

# ------------------------------------------------------------------ cluster
section "Cluster"

check "kube-apiserver reachable" kubectl cluster-info

# A node that is merely present is not a node that is usable.
not_ready="$(kubectl get nodes --no-headers 2>/dev/null | grep -cv ' Ready ' || true)"
check "all nodes Ready" test "${not_ready:-1}" -eq 0

check "control plane components healthy" \
    bash -c 'kubectl get --raw /readyz | grep -q ok'

check "CoreDNS running" \
    bash -c 'kubectl -n kube-system get deploy coredns -o jsonpath="{.status.readyReplicas}" | grep -qv "^0\?$"'

check "Calico ready" \
    bash -c 'kubectl -n calico-system get daemonset calico-node -o jsonpath="{.status.numberUnavailable}" | grep -qv "[1-9]"'

check "metrics-server answering" kubectl top nodes

# ---------------------------------------------------------------- workloads
section "Workloads ($NAMESPACE)"

for deploy in ivolve-api ivolve-storefront; do
    check "$deploy rollout complete" \
        kubectl -n "$NAMESPACE" rollout status "deploy/$deploy" --timeout=30s
done

# CrashLoopBackOff is the single most common real failure; check for it
# explicitly rather than inferring it from replica counts.
crashing="$(kubectl -n "$NAMESPACE" get pods --no-headers 2>/dev/null \
            | grep -cE 'CrashLoopBackOff|Error|ImagePullBackOff' || true)"
check "no pods in a failure state" test "${crashing:-1}" -eq 0

pending="$(kubectl -n "$NAMESPACE" get pods --no-headers 2>/dev/null | grep -c 'Pending' || true)"
soft_check "no Pending pods" test "${pending:-1}" -eq 0

check "PVCs bound" \
    bash -c "kubectl -n $NAMESPACE get pvc --no-headers 2>/dev/null | grep -qv Bound && exit 1 || exit 0"

# ------------------------------------------------------------------ network
section "Networking"

check "ingress controller ready" \
    kubectl -n ingress-nginx rollout status deploy/ingress-nginx-controller --timeout=30s

check "ingress has an address" \
    bash -c "kubectl -n $NAMESPACE get ingress -o jsonpath='{.items[0].status.loadBalancer}' | grep -q ."

check "NetworkPolicies present" \
    bash -c "test \"\$(kubectl -n $NAMESPACE get networkpolicy --no-headers 2>/dev/null | wc -l)\" -gt 0"

# An in-cluster probe: proves Service routing and DNS work, not just that the
# pods are running.
check "service reachable in-cluster" \
    kubectl -n "$NAMESPACE" run healthcheck-probe-$$ \
        --rm -i --restart=Never --timeout=60s \
        --image=curlimages/curl:8.8.0 -- \
        curl -sf --max-time 10 "http://ivolve-storefront/healthz"

# --------------------------------------------------------------- monitoring
section "Monitoring"

check "Prometheus ready" \
    bash -c 'kubectl -n monitoring get statefulset -l app.kubernetes.io/name=prometheus -o jsonpath="{.items[0].status.readyReplicas}" | grep -qv "^0\?$"'

check "Alertmanager ready" \
    bash -c 'kubectl -n monitoring get statefulset -l app.kubernetes.io/name=alertmanager -o jsonpath="{.items[0].status.readyReplicas}" | grep -qv "^0\?$"'

check "Grafana ready" \
    kubectl -n monitoring rollout status deploy/kube-prometheus-stack-grafana --timeout=30s

# Targets down means the dashboards are lying, which is worse than no dashboard.
soft_check "no down scrape targets" \
    bash -c 'kubectl -n monitoring exec -i statefulset/prometheus-kube-prometheus-stack-prometheus -c prometheus -- \
             wget -qO- http://localhost:9090/api/v1/targets 2>/dev/null \
             | grep -o "\"health\":\"down\"" | head -1 | grep -qv down'

# ------------------------------------------------------------------ gitops
section "GitOps"

check "ArgoCD server ready" \
    kubectl -n argocd rollout status deploy/argocd-server --timeout=30s

check "all Applications Synced" \
    bash -c "kubectl -n argocd get applications -o jsonpath='{.items[*].status.sync.status}' | grep -qv OutOfSync"

check "all Applications Healthy" \
    bash -c "kubectl -n argocd get applications -o jsonpath='{.items[*].status.health.status}' | grep -qv Degraded"

# ---------------------------------------------------------------- security
section "Security posture"

check "no privileged pods in $NAMESPACE" \
    bash -c "kubectl -n $NAMESPACE get pods -o jsonpath='{.items[*].spec.containers[*].securityContext.privileged}' | grep -qv true"

check "no containers running as root in $NAMESPACE" \
    bash -c "kubectl -n $NAMESPACE get pods -o jsonpath='{.items[*].spec.securityContext.runAsNonRoot}' | grep -qv false"

soft_check "resource limits set on every container" \
    bash -c "test -z \"\$(kubectl -n $NAMESPACE get pods -o json | jq -r '.items[].spec.containers[] | select(.resources.limits == null) | .name')\""

# ------------------------------------------------------------------ report
printf '\n\033[1mResult\033[0m\n'
printf '  %spassed  %d%s\n' "$GREEN"  "$PASS" "$RESET"
printf '  %swarn    %d%s\n' "$YELLOW" "$WARN" "$RESET"
printf '  %sfailed  %d%s\n' "$RED"    "$FAIL" "$RESET"

if (( FAIL > 0 )); then
    printf '\n%sPlatform is not healthy.%s Start with:\n' "$RED" "$RESET"
    printf '  kubectl -n %s get events --sort-by=.lastTimestamp | tail -30\n' "$NAMESPACE"
    printf '  docs/runbooks.md\n'
    exit 1
fi

printf '\n%sPlatform healthy.%s\n' "$GREEN" "$RESET"
