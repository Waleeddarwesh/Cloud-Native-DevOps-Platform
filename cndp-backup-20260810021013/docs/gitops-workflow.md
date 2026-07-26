# GitOps workflow

## The rule

**Jenkins never runs `kubectl apply`.**

The pipeline builds, tests, scans, publishes an immutable image, and commits the
new tag to `kubernetes/overlays/<env>/kustomization.yaml`. Then it stops.
ArgoCD, running inside the cluster, notices the commit and reconciles.

## Why bother with the extra hop

The obvious alternative — `kubectl apply` at the end of the pipeline — is
simpler and it is what most tutorials do. Three things make it worse:

**1. CI holds production credentials.** A push-based pipeline needs write
access to the cluster. Compromising Jenkins then means compromising production
directly. In the pull model, Jenkins holds a git token and an ECR push
credential. Its worst case is a malicious commit — visible in the history,
revertible in one command.

**2. Drift is invisible.** Someone runs `kubectl edit` during an incident and
forgets to fold it back. Six weeks later nobody knows why staging and
production behave differently. With `selfHeal: true`, the edit is reverted
within three minutes, which forces the fix into git where it belongs.

**3. "Who changed this, and when?" is unanswerable.** With GitOps the answer is
`git log kubernetes/overlays/prod/`. The deployment history *is* the git
history — same author, same diff, same review, same revert.

## The flow

```
Developer pushes
      ↓
GitHub webhook → Jenkins
      ↓
build · test · SonarQube gate · Trivy · push image
      ↓
kustomize edit set image ivolve-api=<registry>/ivolve-api:412-a3f9c21
git commit -m "deploy(prod): ivolve-api 412-a3f9c21"
git push                                          ← CI ends here
      ↓
ArgoCD detects the revision (webhook, or 180s poll)
      ↓
kustomize build kubernetes/overlays/prod
      ↓
diff against live state → apply the difference
      ↓
Kubernetes rolling update, readiness-gated
      ↓
Application: Synced / Healthy
```

## Repository layout

This platform uses a **monorepo**: application source and manifests live in one
repository, in separate directories.

The alternative — a separate GitOps repo — gives a cleaner separation and lets
you grant ArgoCD read access to manifests only. It costs a second repository to
keep in sync and makes "what shipped with this code change" a two-repo question.

For a platform of this size the monorepo is the right trade. The `[skip ci]`
marker on GitOps commits prevents the deploy commit from triggering a build,
which would otherwise loop.

```
kubernetes/
├── base/                    # environment-agnostic manifests
└── overlays/
    ├── dev/kustomization.yaml       ← Jenkins edits the image tag here
    ├── staging/kustomization.yaml
    └── prod/kustomization.yaml
```

## Sync policy, and what each flag actually does

```yaml
syncPolicy:
  automated:
    prune: true
    selfHeal: true
    allowEmpty: false
```

**`prune: true`** — a manifest deleted from git is deleted from the cluster.
Without it, removed resources linger indefinitely with no owner. The first time
you find a Service from a deleted feature still routing traffic, you turn this
on.

**`selfHeal: true`** — a manual `kubectl edit` is reverted on the next
reconcile. This is the flag that makes git authoritative rather than merely
suggestive. It is also the flag people disable during their first incident and
regret later; the correct escape hatch is a sync window, not a permanent
exception.

**`allowEmpty: false`** — refuses to sync a revision that renders to nothing.
A broken kustomization that silently produces an empty manifest set would
otherwise prune the entire namespace.

**`ServerSideApply=true`** — the client-side `last-applied-configuration`
annotation has a 262kB limit, which CRD-heavy manifests exceed. Server-side
apply avoids it and handles field ownership properly.

## `ignoreDifferences` on replicas

```yaml
ignoreDifferences:
  - group: apps
    kind: Deployment
    jsonPointers:
      - /spec/replicas
```

The HPA owns the replica count at runtime. Git says 4; the HPA scales to 9;
ArgoCD sees drift and scales back to 4; the HPA scales up again. Without this
exclusion the two controllers fight on every reconcile, and the resulting
flapping is genuinely confusing to debug because both components are behaving
exactly as designed.

## App-of-apps and sync waves

One Application is applied by hand — the root. Everything else is its child.

```
ivolve-platform (root)
├── wave -1  cert-manager, external-secrets
├── wave  0  monitoring, ingress-nginx
└── wave 10  ivolve-prod, ivolve-staging, ivolve-dev
```

Waves exist because ordering matters:

- **cert-manager before any Ingress** — otherwise the first sync leaves
  ingresses with no valid TLS secret.
- **External Secrets before any workload** — otherwise pods start with no
  credentials and crash-loop on first deploy.
- **CRD-bearing charts before manifests that reference them** — an Application
  that syncs before its CRDs exist fails, retries, and eventually succeeds. It
  works, but the first deploy looks broken for several minutes for no reason.

## AppProject as a security boundary

Without an `AppProject`, every Application runs with ArgoCD's full
cluster-admin privileges. The `ivolve` project scopes them:

- **`sourceRepos`** — only this repository. An Application cannot be pointed at
  an attacker's repo.
- **`destinations`** — only the four namespaces it owns.
- **`clusterResourceWhitelist`** — namespaces only. No ClusterRoleBindings, no
  CRDs.
- **`namespaceResourceBlacklist`** — RBAC objects and ResourceQuota are managed
  centrally, not by an Application that could grant itself more.

Cluster add-ons live in a separate `platform-infra` project, because they
legitimately need the cluster-scoped permissions applications must never have.

## Sync windows

```yaml
syncWindows:
  - kind: deny
    schedule: "0 18 * * 5"   # Friday 18:00 UTC
    duration: 62h
    applications: [ivolve-prod]
    manualSync: true
```

Automatic production syncs stop for the weekend. `manualSync: true` keeps the
override available for an incident. What this prevents is an unattended merge
shipping itself on Saturday morning with nobody watching.

## Rollback

```bash
# Preferred. The deployment history stays truthful because it is the git history.
git revert <sha>
git push
# ArgoCD reconciles within ~3 minutes.

# Incident-time, when three minutes is too long:
argocd app rollback ivolve-prod <history-id>
# Then immediately fix git — selfHeal will otherwise revert your rollback.
```

That last line matters. `argocd app rollback` changes the cluster, not git.
With `selfHeal` on, the next reconcile drags it back to whatever git says. The
rollback buys you minutes to prepare the revert commit; it is not the fix.

## Verifying

```bash
kubectl -n argocd get applications
argocd app get ivolve-prod
argocd app diff ivolve-prod       # what differs from git right now
argocd app history ivolve-prod
```

If an Application sits `OutOfSync` for more than 30 minutes, the
`ArgoCDApplicationOutOfSync` alert fires — with `selfHeal` on, that means the
sync is *erroring*, not merely pending.
