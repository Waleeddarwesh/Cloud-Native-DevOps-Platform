# GitOps

ArgoCD reconciles the cluster to git. Jenkins never runs `kubectl apply`.

## The model

```
Jenkins builds and pushes an image
        │
        └─ commits the new tag to kubernetes/overlays/<env>/kustomization.yaml
                 │
                 └─ ArgoCD detects the commit (webhook, or 3-minute poll)
                          │
                          └─ applies the diff → Kubernetes performs a rolling update
```

Two properties follow, and they are the reason for the extra hop:

1. **Every change to what is running is a commit** — with an author, a diff, a
   review and a revert. `git log` on the overlay directory is the deployment
   history.
2. **Jenkins holds no write credentials for the cluster.** Its blast radius is
   a git branch. Compromising CI cannot directly change production.

## Layout

```
gitops/argocd/
├── app-of-apps.yaml          # the one object applied imperatively
├── install/values.yaml       # ArgoCD's own HA configuration
├── projects/
│   ├── ivolve-project.yaml         # scopes app deploys: repos, namespaces, kinds
│   └── platform-infra-project.yaml # cluster add-ons, which need broader rights
└── applications/
    ├── ivolve-{dev,staging,prod}.yaml
    ├── monitoring.yaml       # wave 0 — installs the CRDs others depend on
    ├── ingress-nginx.yaml    # wave 0
    ├── cert-manager.yaml     # wave -1
    └── external-secrets.yaml # wave -1
```

## Bootstrap

```bash
kubectl apply -f projects/
kubectl apply -f app-of-apps.yaml
# Everything else is adopted from git.
```

## Decisions worth knowing

**`selfHeal: true` in production.** A manual `kubectl edit` is reverted on the
next reconcile. That is deliberate: it is what makes git the source of truth
rather than a suggestion. The escape hatch for an incident is a sync window
with `manualSync: true`, not a permanent exception.

**`ignoreDifferences` on `/spec/replicas`.** The HPA owns the replica count at
runtime. Without this, ArgoCD reads the scaled count as drift and fights the
autoscaler on every reconcile — a genuinely confusing outage to debug.

**Sync waves.** cert-manager and External Secrets are wave −1, CRD-bearing
charts are wave 0, applications are wave 10. An application that syncs before
its CRDs exist fails, retries, and eventually succeeds — but the first deploy
looks broken for several minutes for no reason.

**A deny sync window over the weekend.** Automatic production syncs stop at
Friday 18:00 UTC. `manualSync: true` keeps the override available for an
incident; what it prevents is an unattended merge shipping itself on Saturday.

## Rollback

```bash
# Preferred: revert the commit. The deployment history stays truthful.
git revert <sha> && git push

# Incident-time: pin to a previous revision, then reconcile git afterwards.
argocd app rollback ivolve-prod <history-id>
```
