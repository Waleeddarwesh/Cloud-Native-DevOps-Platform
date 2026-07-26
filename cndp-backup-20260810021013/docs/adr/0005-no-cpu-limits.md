# ADR-0005 · CPU requests without CPU limits

**Status** Accepted · **Date** 2026-07-30

## Context

Kubernetes lets a container declare CPU requests (a scheduling guarantee) and
CPU limits (a hard ceiling enforced by the CFS quota). Conventional advice is
to set both.

## Decision

Set **CPU requests and memory limits**. Do **not** set CPU limits on the
application containers.

## Rationale

**CFS throttling is worse than the problem it solves.** When a container
reaches its CPU limit, the kernel throttles it for the remainder of the 100ms
period — even if the node is otherwise idle. For a JVM with GC threads and a
request thread pool this produces latency spikes that are hard to attribute:
the application looks slow, the node looks unloaded, and nothing in the pod's
own metrics explains it.

**Requests already provide the guarantee that matters.** The scheduler places
pods by request, and CFS shares divide contended CPU proportionally to
requests. A pod with a 500m request gets at least its share under contention
and can burst above it when capacity is free — which is exactly the desired
behaviour.

**Memory is different, and limits are set there.** Memory is incompressible: a
container exceeding it cannot be throttled, only killed. A memory limit is the
difference between one pod being OOMKilled and the node running out of memory
and taking everything on it down.

**The blast radius is bounded elsewhere.** The namespace `ResourceQuota` caps
total CPU, and the `LimitRange` supplies defaults for any container that omits
requests. A runaway pod cannot consume the cluster.

## Consequences

- A misbehaving container can consume idle CPU on its node. Accepted: the
  scheduler protects pods that declared requests, and the HPA reacts to
  sustained load.
- Capacity planning is driven by requests, not limits — which is what the
  `ivolve:cluster_cpu_requested:ratio` recording rule reports.
- This diverges from the common default, so it is documented here rather than
  looking like an oversight.
