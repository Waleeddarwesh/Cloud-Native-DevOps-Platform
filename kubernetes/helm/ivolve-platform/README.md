# ivolve-platform chart

Packages the two application workloads plus everything they need to run safely:
service accounts, network policy, autoscaling, disruption budgets, ingress and
ServiceMonitors.

## Install

```bash
helm dependency update .
helm lint . -f values-prod.yaml

# See exactly what will be applied before applying it.
helm template ivolve . -f values-prod.yaml | less

helm upgrade --install ivolve . \
  --namespace ivolve --create-namespace \
  -f values-prod.yaml \
  --set api.image.tag=1.4.2 \
  --wait --timeout 10m --atomic
```

`--atomic` rolls back automatically if the release does not become healthy,
so a failed deploy leaves the previous version serving rather than a half-
applied one.

## Values files

| File | Shape |
|------|-------|
| `values.yaml` | defaults; nothing environment-specific |
| `values-dev.yaml` | 1 replica, in-cluster MySQL, no PDB, debug logging |
| `values-staging.yaml` | production topology, smaller scale |
| `values-prod.yaml` | 4+ replicas, RDS, strict topology spread, rate limiting |

## Design notes

- **Selector labels exclude the version.** A Deployment's `selector` is
  immutable; including `app.kubernetes.io/version` there would make every
  upgrade fail with a field-immutable error.
- **`checksum/config` annotation.** Pods roll when the ConfigMap changes.
  Without it a config edit leaves the running pods on stale values silently.
- **No CPU limits on the API.** CFS throttling on a JVM produces latency
  spikes worse than the noisy-neighbour risk. Requests plus the namespace
  ResourceQuota bound consumption instead.
- **PDBs are disabled in dev.** `minAvailable: 2` against a 1-replica
  deployment blocks every node drain in the cluster.
- **Secrets are referenced, never templated.** The chart consumes an existing
  Secret created by External Secrets from AWS Secrets Manager.
