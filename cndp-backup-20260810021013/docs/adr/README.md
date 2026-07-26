# Architecture Decision Records

Decisions that were not obvious, with the reasoning that produced them and the
costs accepted. Written so that six months from now — or in an interview — the
answer to "why is it like this?" is a document rather than a recollection.

| # | Decision | Status |
|---|----------|--------|
| [0001](0001-kubeadm-over-managed-kubernetes.md) | Self-managed kubeadm instead of EKS | Accepted |
| [0002](0002-gitops-over-push-deploys.md) | Pull-based delivery with ArgoCD | Accepted |
| [0003](0003-calico-cni.md) | Calico as the CNI | Accepted |
| [0004](0004-monorepo-for-manifests.md) | Application code and manifests in one repository | Accepted |
| [0005](0005-no-cpu-limits.md) | CPU requests without CPU limits | Accepted |

## Format

Context · Decision · Rationale · Consequences · Reversibility.

The Consequences section is the one that matters. A decision record that lists
only benefits is marketing; the accepted costs are what make it a record.
