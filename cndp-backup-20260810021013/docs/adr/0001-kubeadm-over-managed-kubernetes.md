# ADR-0001 · Self-managed kubeadm instead of EKS

**Status** Accepted · **Date** 2026-07-30

## Context

The platform needs a Kubernetes cluster. The realistic options were EKS, a
kubeadm cluster on EC2, or a single-node local development tool.

## Decision

Build the cluster with **kubeadm** on EC2: three control plane nodes across
three availability zones, workers in an Auto Scaling Group, containerd as the
runtime and Calico as the CNI.

## Rationale

**A single-node local tool was never a real option.** It
has no HA control plane, no etcd quorum, and no way to demonstrate a node
failure, a rolling upgrade or a drain. A cluster that cannot lose a node is not
a platform.

**EKS would be the right choice for most teams.** It removes control plane
management entirely, and for a team shipping a product that is time better
spent elsewhere. It is not chosen here because the goal is to own and
demonstrate the operations EKS abstracts away: etcd snapshots and restore,
certificate rotation, `kubeadm upgrade` across a live cluster, and quorum
recovery.

**kubeadm is the production-supported path**, not a shortcut. It is what the
upstream project recommends for self-managed clusters, and the resulting
cluster is conformant.

## Consequences

**Accepted costs**

- etcd backups are our responsibility — `scripts/backup-etcd.sh` plus a runbook
- control plane certificates expire in a year and must be rotated
- version upgrades are a deliberate, ordered operation (`90-cluster-upgrade.yml`)
- roughly $150/month for control plane instances that EKS would charge $73 for

**Gained**

- full control over API server flags: the audit policy and admission plugin set
  used here are not all configurable on EKS
- no dependency on a managed control plane's upgrade cadence
- failure modes are visible and rehearsable rather than hidden

## Reversibility

Moderate. The Terraform is structured so the compute module could be replaced
with an EKS module without touching the application manifests, the Helm chart,
the GitOps layer or the pipeline. The Ansible cluster roles would be deleted;
the tooling roles would survive unchanged.
