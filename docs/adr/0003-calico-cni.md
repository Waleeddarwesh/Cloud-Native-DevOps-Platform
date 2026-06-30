# ADR-0003 · Calico as the CNI

**Status** Accepted · **Date** 2026-07-30

## Context

kubeadm does not install a CNI. The cluster stays `NotReady` until one is
applied. The common choices are Flannel, Calico, Cilium and Weave.

## Decision

**Calico**, installed via the Tigera operator, using `VXLANCrossSubnet`
encapsulation.

## Rationale

**NetworkPolicy enforcement is a hard requirement.** The platform's security
model depends on default-deny in the application namespace
(`kubernetes/policies/network-policies.yaml`). Flannel does not implement
NetworkPolicy at all — those manifests would apply cleanly, report success, and
enforce nothing. A security control that silently does nothing is worse than no
control, because it produces false confidence.

**`VXLANCrossSubnet` rather than IPIP or BGP.** BGP peering needs underlay
support an AWS VPC does not provide without extra configuration.
`VXLANCrossSubnet` routes natively within a subnet and only encapsulates across
subnet boundaries, so intra-AZ traffic avoids the overlay overhead while
cross-AZ traffic still works.

**Cilium was the closest alternative.** eBPF gives better performance and
richer observability, and it would be a defensible choice. Calico was picked
for operational maturity and a smaller surface of things that can go
mysteriously wrong on a self-managed cluster — its failure modes are
well-documented and `calicoctl` makes them diagnosable.

## Consequences

- `pod_network_cidr` (`192.168.0.0/16`) must not overlap the VPC CIDR
  (`10.20.0.0/16`). Overlap causes routing failures that are painful to
  diagnose precisely because everything appears configured correctly.
- Security groups must allow BGP (TCP 179) and VXLAN (UDP 4789) between nodes.
- The operator adds a CRD layer between the manifests and the running
  configuration — one more thing to understand when debugging.

## Reversibility

Low. Changing CNI on a running cluster is disruptive and effectively means
rebuilding it. This decision is best made once.
