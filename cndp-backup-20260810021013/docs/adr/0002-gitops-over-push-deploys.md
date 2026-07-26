# ADR-0002 · Pull-based delivery with ArgoCD instead of `kubectl apply` from CI

**Status** Accepted · **Date** 2026-07-30

## Context

The pipeline needs to get a new image into the cluster. The straightforward
approach is a final stage that runs `kubectl apply` or `helm upgrade`. The
alternative is committing the change to git and letting an in-cluster
controller reconcile.

## Decision

**Jenkins never applies to the cluster.** It commits the new image tag to
`kubernetes/overlays/<env>/kustomization.yaml` and stops. ArgoCD reconciles.

## Rationale

Three properties, in order of how much they matter:

1. **CI holds no cluster write credential.** A push-based pipeline needs one.
   Compromising Jenkins then means compromising production directly. Here,
   Jenkins holds a git token and a registry push credential; its worst case is
   a malicious commit, which is visible in the history and revertible.

2. **Drift is corrected automatically.** `selfHeal: true` reverts a manual
   `kubectl edit` within one reconcile interval. Without it, an emergency edit
   made during an incident silently persists and environments diverge.

3. **The deployment history is the git history.** "Who changed this, when, and
   why" is `git log` on the overlay directory — with the same author, review
   and revert semantics as any other change.

## Consequences

**Accepted costs**

- an extra hop: deploys take up to three minutes longer than a direct apply
- a second controller to operate and monitor
- GitOps commits must carry `[skip ci]`, or the deploy commit triggers a build
  which produces another deploy commit
- `ignoreDifferences` on `/spec/replicas` is mandatory, or ArgoCD fights the
  HPA on every reconcile

**Gained**

- the security property above, which is the main reason
- rollback is `git revert`, and the history stays truthful
- workload state after a disaster restore comes back from git automatically,
  which materially shortens the etcd restore runbook

## Alternatives considered

**Flux** would serve equally well. ArgoCD was chosen for its UI, which makes
sync state and diffs legible to people who do not live in `kubectl` — a real
consideration when a platform is also a communication artifact.

**Helm from CI** keeps a single tool, but retains the credential problem and
loses the drift correction, which are the two things this decision is about.
