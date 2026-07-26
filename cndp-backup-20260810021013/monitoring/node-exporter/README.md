# Node Exporter

Deployed as part of `kube-prometheus-stack` (see `../prometheus/values.yaml`),
not as a separate manifest — the chart's DaemonSet already carries the correct
host mounts and the ServiceMonitor that scrapes it.

Two settings here are deliberate and worth not reverting:

**`tolerations: [{operator: Exists}]`** — without a blanket toleration the
DaemonSet skips tainted nodes, and the control plane nodes are tainted by
design. That would leave the three most important hosts in the cluster
unmonitored, and the gap is invisible until you go looking for a node that
isn't in the dashboard.

**Host namespaces and root filesystem mount.** The exporter needs `hostPID`,
`hostNetwork` and a read-only bind of `/` to report on the host rather than its
own container. This is why the `monitoring` namespace is labelled
`pod-security.kubernetes.io/enforce: privileged` while every application
namespace is `restricted` — the exception is scoped to the one workload that
genuinely requires it.

## Key series

| Metric | Used by |
|--------|---------|
| `node_cpu_seconds_total` | node saturation panels |
| `node_memory_MemAvailable_bytes` | `NodeMemoryPressure` |
| `node_filesystem_avail_bytes` | `NodeFilesystemFillingUp` (predictive) |
| `node_load15` | capacity review |
| `node_network_receive_bytes_total` | throughput panels |
