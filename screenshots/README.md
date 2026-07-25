# Screenshots

Evidence that the platform runs, not just that it is described.

Recruiters and interviewers look here first. A repository with a beautiful
README and no screenshots reads as a design document; one with ten real
captures reads as a system that was actually built.

## What to capture

| File | Capture | Shows |
|------|---------|-------|
| `01-cluster-nodes.png` | `kubectl get nodes -o wide` | 3 control plane + workers, distinct AZs, real kubeadm cluster |
| `02-jenkins-pipeline.png` | Jenkins stage view | every stage green, including the quality gate and Trivy |
| `03-sonarqube-gate.png` | SonarQube project page | gate passed, new-code coverage figure visible |
| `04-trivy-scan.png` | Trivy image report | zero HIGH/CRITICAL |
| `05-argocd-tree.png` | ArgoCD application tree | Synced / Healthy, the resource graph |
| `06-argocd-history.png` | ArgoCD history | the GitOps commit message that triggered the sync |
| `07-grafana-overview.png` | Grafana platform overview | real data, ideally with a deploy annotation |
| `08-prometheus-alerts.png` | Prometheus → Alerts | rules loaded, targets up |
| `09-rolling-update.png` | `kubectl get rs -w` mid-deploy | old and new ReplicaSets, surge and drain |
| `10-terraform-apply.png` | `terraform apply` output | resource count, no errors |

## Before you commit an image

- **Redact** account IDs, public IPs, tokens, internal hostnames and email
  addresses. A screenshot is as public as the repository.
- Capture a **populated** dashboard. An empty Grafana panel is worse than no
  screenshot — it suggests the stack was installed but never used.
- Use a light terminal theme; dark terminals render poorly in GitHub's light
  mode, which is what most reviewers use.
- PNG, under ~500KB each. Compress before committing; large binaries in git
  history are permanent.
