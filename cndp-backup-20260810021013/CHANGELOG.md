# Changelog

Format: [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versioning: [Semantic Versioning](https://semver.org/).

## [1.0.0] — 2026-07-30

First complete platform release.

### Infrastructure
- 12 Terraform modules: vpc, security-groups, iam, compute, alb, rds, s3, ecr,
  route53, cloudwatch, secrets-manager, backup
- dev / staging / prod environments composed purely of module calls
- Remote state backend bootstrap with S3 versioning, KMS and DynamoDB locking
- Multi-AZ RDS with generated credentials written directly to Secrets Manager
- AWS Backup with Vault Lock and cross-region weekly copies

### Kubernetes
- Self-managed kubeadm cluster: 3 control plane nodes behind an internal NLB
- containerd runtime with the systemd cgroup driver
- Calico CNI with VXLANCrossSubnet and NetworkPolicy enforcement
- kube-proxy in IPVS mode
- API server audit policy, NodeRestriction and PodSecurity admission
- Worker Auto Scaling Group with rolling instance refresh
- Rolling upgrade playbook with per-node drain and guaranteed uncordon

### Configuration management
- 13 Ansible roles covering hardening through to ArgoCD
- Dynamic EC2 inventory with bastion ProxyCommand
- Vault-encrypted secrets, `no_log` on every credential-handling task

### Delivery
- Jenkins configured entirely as code, with pinned plugin versions
- 8-step shared pipeline library
- SonarQube quality gate scoped to new code, blocking the build
- Trivy filesystem, image and IaC scanning; the image scan precedes the push
- CycloneDX SBOM published per build
- ArgoCD app-of-apps with sync waves, AppProjects and a weekend sync window

### Observability
- kube-prometheus-stack, Prometheus and Alertmanager both HA
- Symptom-based alert rules with SLO burn-rate alerting
- Recording rules backing dashboards and alerts
- Grafana dashboards as code, with deploy annotations
- CloudWatch alarms for what Prometheus cannot see

### Security
- No long-lived AWS access keys; instance profiles throughout
- IMDSv2 required, metadata endpoint denied to pods
- Default-deny NetworkPolicy, restricted Pod Security Standard enforced
- RBAC in which CI can observe a rollout but not cause one
- KMS encryption for EBS, RDS, S3, ECR and Secrets Manager

### Documentation
- Architecture, installation, pipeline, GitOps, security, monitoring
- Five ADRs recording decisions with their accepted costs
- Runbooks keyed to every alert
- Four ASCII diagrams
