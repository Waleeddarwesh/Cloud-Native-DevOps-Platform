# ADR-0004 · Application code and manifests in one repository

**Status** Accepted · **Date** 2026-07-30

## Context

GitOps needs manifests in git. They can live alongside the application source
(monorepo) or in a dedicated GitOps repository.

## Decision

**Monorepo.** Application source in `application/`, manifests in `kubernetes/`,
infrastructure in `infrastructure/` — one repository.

## Rationale

**"What shipped with this code change" is a one-repo question.** With a split
repository, tracing a production behaviour back to the commit that caused it
means correlating two histories by timestamp.

**One review, one merge.** A change that touches both the application and its
resource limits is a single pull request rather than two that must land in the
right order.

**Fewer moving parts at this scale.** A separate GitOps repo introduces sync
tooling, a second set of branch protections, and a class of "the two repos
disagree" failures.

## Consequences

**Accepted costs**

- ArgoCD's repository credential grants read access to the application source,
  not only the manifests. A split repo would allow tighter scoping.
- GitOps commits must carry `[skip ci]`, or the deploy commit triggers a build
  which produces another deploy commit.
- The repository is larger, and `git log` mixes concerns.

**Gained**

- atomic changes across code and configuration
- a single source of truth for the whole platform, which is also what makes
  this repository legible as one system rather than a collection of parts

## When to revisit

If more than one team ships to this cluster, or if the manifest repository
needs different access control from the source. At that point a split repo with
an ApplicationSet per team is the natural shape.
