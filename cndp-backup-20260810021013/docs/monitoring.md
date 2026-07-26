# Monitoring

## What watches what

Two systems, with a deliberate split:

- **Prometheus** — everything inside the cluster: workloads, nodes, control
  plane components, ArgoCD, ingress.
- **CloudWatch** — everything Prometheus cannot see when the cluster itself is
  unhealthy: EC2 status checks, RDS, ALB target health, Route53.

If the cluster is down, Prometheus is down with it. CloudWatch is the outside
observer that still works. That is the whole reason for keeping both.

## Stack

`kube-prometheus-stack`, deployed by Ansible at bootstrap and thereafter
managed by ArgoCD.

| Component | Replicas | Storage | Retention |
|-----------|---------:|--------:|-----------|
| Prometheus | 2 | 50Gi gp3 | 30d / 45GB |
| Alertmanager | 2 | 5Gi gp3 | 120h |
| Grafana | 1 | 10Gi gp3 | — |
| node-exporter | DaemonSet | — | — |
| kube-state-metrics | 1 | — | — |

Prometheus replicas carry a required pod anti-affinity across hostnames.
Losing one node should not blind the platform at the moment monitoring matters
most.

Both `retention` and `retentionSize` are set. Whichever is hit first wins, so
the PVC cannot fill and wedge the TSDB.

## The setting that quietly breaks everything

```yaml
serviceMonitorSelectorNilUsesHelmValues: false
podMonitorSelectorNilUsesHelmValues: false
ruleSelectorNilUsesHelmValues: false
```

Left at the default, Prometheus only discovers ServiceMonitors carrying the
Helm release label. A team creating a ServiceMonitor in their own namespace
gets no error and no metrics — the target simply never appears. It is one of
the quietest ways monitoring stops working, and the symptom (a blank dashboard
panel) points nowhere near the cause.

## Alerting philosophy

**Symptom-based over cause-based.** `IvolveHighErrorRate` fires on the
user-visible error *ratio*. A raw count is meaningless without volume: 50
errors matters at 100 rps and does not at 100,000 rps.

**Every alert links to a runbook.** An alert the on-call engineer cannot act on
is a bug in the alert, not a gap in their knowledge.

**Inhibition prevents alert storms.** A failed node produces a dozen symptoms.
The inhibit rules suppress the pod-level warnings when `KubeNodeNotReady` is
already firing for that node, so one failure produces one page.

**Burn-rate alerting on the SLO.** `IvolveErrorBudgetBurn` fires when the
monthly 99.9% budget is being consumed roughly 14× faster than sustainable —
exhausting it in about two days. That is worth waking someone for. A single
brief error spike is not.

### Grouping and timing

```yaml
group_by: [alertname, namespace, severity]
group_wait: 30s        # let related alerts arrive before the first page
group_interval: 5m     # then batch updates
repeat_interval: 4h    # re-notify while still firing
```

`group_wait` is the difference between one notification listing twelve failing
pods and twelve separate notifications.

### The Watchdog

`Watchdog` fires permanently by design and routes to `null`. An external
dead-man's-switch alerts if it ever *stops* — which proves the entire alerting
path, from rule evaluation through Alertmanager to the notifier, is alive.
Without it, a broken alerting pipeline looks exactly like a healthy platform.

## Recording rules

Dashboards and alerts share pre-computed series rather than each re-deriving
them:

| Rule | Purpose |
|------|---------|
| `ivolve:http_requests:rate5m` | request rate by service |
| `ivolve:http_error_ratio:rate5m` | error ratio, used by the alert and the panel |
| `ivolve:http_latency_p{50,95,99}:5m` | latency percentiles |
| `ivolve:availability:ratio30d` | availability against the SLO |
| `ivolve:error_budget_remaining:30d` | how much budget is left this period |
| `ivolve:cluster_cpu_requested:ratio` | committed vs allocatable capacity |

A Grafana panel running `histogram_quantile` over 30 days of raw buckets is
slow enough to time out. Against a recorded series it is instant.

## Dashboards

`monitoring/grafana/dashboards/*.json`, loaded by the Grafana sidecar from
ConfigMaps labelled `grafana_dashboard=1`. Adding a dashboard is a git commit,
not a UI import — and `allowUiUpdates: false` means the file wins on every
restart.

The overview dashboard is laid out in the order questions are actually asked:

1. **Service level** — availability, error budget, request rate, p99
2. **Workloads** — replicas desired vs available, restarts, CPU and memory
3. **Cluster capacity** — requested vs allocatable, nodes Ready, apps OutOfSync

Deploy annotations are overlaid on every panel. "Did this start with the last
release?" is the first question in most incidents, and the annotation answers
it without leaving the dashboard.

## Application instrumentation

Both services expose Prometheus metrics and a liveness/readiness split that
matters:

- **`/healthz` (liveness) never touches the database.** A database outage
  should drain traffic via readiness, not restart every pod. Restarting a pod
  because its dependency is down turns a degradation into a crash loop.
- **`/readyz` (readiness) checks the database.** An unready pod is removed from
  the Service endpoints, so traffic stops arriving at a pod that cannot serve
  it.

The Node service enforces this in a unit test — the contract is easy to break
accidentally when adding a health check.

## Access

```bash
kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090
kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80
kubectl -n monitoring port-forward svc/kube-prometheus-stack-alertmanager 9093
```

Or the ingresses at `grafana.<domain>`.

## Adding a service

```yaml
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: my-service
  namespace: my-namespace
spec:
  selector:
    matchLabels:
      app.kubernetes.io/name: my-service
  endpoints:
    - port: http
      path: /metrics
      interval: 30s
```

Then confirm the target actually appears — Status → Targets in the Prometheus
UI. A ServiceMonitor that matches no Service produces no error.

## Verifying

```bash
# Any down targets? A down target means the dashboards are lying.
kubectl -n monitoring exec -it statefulset/prometheus-kube-prometheus-stack-prometheus \
  -c prometheus -- wget -qO- localhost:9090/api/v1/targets | jq '[.data.activeTargets[] | select(.health!="up")]'

# Are the rules loaded?
kubectl -n monitoring get prometheusrule

# Is Alertmanager routing?
kubectl -n monitoring exec -it statefulset/alertmanager-kube-prometheus-stack-alertmanager \
  -- amtool config routes show
```
