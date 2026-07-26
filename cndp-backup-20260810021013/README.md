<div align="center">

# Cloud-Native DevOps Platform

**A self-managed Kubernetes platform on AWS — provisioned with Terraform, configured with Ansible, delivered through Jenkins and Argo CD.**

[![Kubernetes](https://img.shields.io/badge/Kubernetes-1.30_(kubeadm)-326CE5?style=flat-square&logo=kubernetes&logoColor=white)](infrastructure/ansible/roles/control-plane)
[![Terraform](https://img.shields.io/badge/Terraform-%E2%89%A5_1.6-7B42BC?style=flat-square&logo=terraform&logoColor=white)](infrastructure/terraform)
[![Ansible](https://img.shields.io/badge/Ansible-%E2%89%A5_9.0-EE0000?style=flat-square&logo=ansible&logoColor=white)](infrastructure/ansible)
[![AWS](https://img.shields.io/badge/AWS-us--east--1-232F3E?style=flat-square&logo=amazonwebservices&logoColor=white)](infrastructure/terraform)
[![Argo CD](https://img.shields.io/badge/Argo_CD-GitOps-EF7B4D?style=flat-square&logo=argo&logoColor=white)](gitops/argocd)
[![License](https://img.shields.io/badge/License-MIT-green?style=flat-square)](LICENSE)

</div>

---

I wanted to understand the parts of Kubernetes that a managed service hides, so
I built a cluster without one. Three control plane nodes, an etcd quorum,
containerd, Calico — all provisioned with Terraform and configured with Ansible,
then delivered to through a pipeline that never touches the cluster directly.

Two small applications run on it, but they aren't the point. They exist to
exercise the delivery path end to end. **The platform is the artifact.**

Everything below is implemented in this repository. Where something is missing,
it is listed under [Known gaps](#known-gaps) rather than left for you to find.

---

## Contents

- [Architecture](#architecture)
- [How it works](#how-it-works)
- [The one decision worth explaining](#the-one-decision-worth-explaining)
- [What's in the repository](#whats-in-the-repository)
- [Running it yourself](#running-it-yourself)
- [Security](#security)
- [Monitoring](#monitoring)
- [Failure behaviour](#failure-behaviour)
- [Design decisions](#design-decisions)
- [Known gaps](#known-gaps)
- [Documentation](#documentation)
- [License](#license)

---

## Architecture

![Cloud-Native DevOps Platform — full architecture](diagrams/architecture.png)

**Reading it, roughly left to right:**

- **Left column** — the nine-stage Jenkins pipeline. Stage 6 is the one to
  notice: the image is scanned *after* it is built and *before* it is pushed, so
  a vulnerable image never reaches the registry at all.
- **Centre** — the VPC. Three control plane nodes behind an internal NLB on
  `:6443`, workers in an Auto Scaling Group, and the CI/CD host on its own EC2
  instance in a private subnet. The database subnets have no internet route in
  either direction.
- **Bottom** — the GitOps loop. Stage 9 pushes to GitHub; Argo CD pulls from it.
  Jenkins never applies to the cluster.
- **Right column** — how a credential actually reaches a pod: AWS Secrets
  Manager → External Secrets Operator → Kubernetes Secret → application pods.
  No secret value is ever committed.

Text versions with per-AZ detail, which diff cleanly in a pull request:
[architecture](diagrams/architecture.txt) ·
[pipeline](diagrams/cicd-pipeline.txt) ·
[gitops](diagrams/gitops-flow.txt) ·
[security](diagrams/security-layers.txt)

### Who owns what

Each layer has exactly one owner. Where two tools could do a job, one of them is
deliberately not doing it.

| Layer | Owner | Scope |
|-------|-------|-------|
| Cloud resources | **Terraform** | VPC, EC2, ASG, ALB/NLB, RDS, ECR, S3, IAM, KMS, Route 53, CloudWatch, Secrets Manager, AWS Backup |
| Host configuration | **Ansible** | hardening, containerd, `kubeadm init`/`join`, Calico, ingress, cert-manager, Jenkins, SonarQube, Nexus, monitoring, Argo CD |
| Workload state | **Argo CD** | every application manifest, reconciled continuously from git |
| Build and release | **Jenkins** | build, test, scan, publish, commit the new tag — **never deploy** |

---

## How it works

A push to `main` reaches production without anyone running `kubectl`:

```
push → webhook → Jenkins
                   │
                   ├─ build + unit tests
                   ├─ SonarQube ⟷ Trivy (filesystem + IaC)   ← parallel
                   ├─ quality gate                            ← blocks on failure
                   ├─ build image
                   ├─ Trivy image scan                        ← blocks the push
                   ├─ push to ECR (immutable tag)
                   └─ commit the tag to kubernetes/overlays/<env>/
                                    │
                                    └─ Argo CD reconciles → rolling update
```

Every gate fails closed. A blocked build publishes nothing; a stalled rollout
leaves the previous version serving every request.

| Gate | Blocks on | Effect |
|------|-----------|--------|
| Unit tests | any failure | nothing built |
| SonarQube quality gate | new-code coverage, rating below A | nothing built |
| Trivy filesystem | HIGH/CRITICAL dependency CVE | nothing built |
| Trivy image | HIGH/CRITICAL in image layers | **nothing published** |
| Readiness probe | app unhealthy on start | previous version keeps serving |

The rollout uses `maxUnavailable: 0` with `maxSurge: 1`, so a broken image
cannot reduce serving capacity — the rollout simply stalls with the old version
still handling traffic.

---

## The one decision worth explaining

**Jenkins never runs `kubectl apply`.**

It commits the new image tag to a Kustomize overlay and stops. Argo CD, running
inside the cluster, notices the commit and reconciles.

The obvious alternative — `kubectl apply` as a final pipeline stage — is simpler,
and it's what most tutorials do. Three things make it worse:

1. **CI would need production credentials.** A push-based pipeline requires
   cluster write access, so compromising Jenkins means compromising production.
   Here, Jenkins holds a git token and a registry push credential. Its worst
   case is a malicious commit, which is visible in the history and revertible.
2. **Drift would be invisible.** Someone edits the cluster during an incident and
   forgets to fold it back. Six weeks later nobody knows why staging and
   production behave differently. With `selfHeal: true`, that edit is reverted
   on the next reconcile, which forces the fix into git where it belongs.
3. **"Who changed this, and when?"** becomes `git log` on the overlay directory.
   The deployment history *is* the git history — same author, same diff, same
   review, same revert.

What it costs: about three minutes of extra latency per deploy, a second
controller to operate, and an `ignoreDifferences` rule on `/spec/replicas` so
Argo CD doesn't fight the autoscaler. Written up in
[ADR-0002](docs/adr/0002-gitops-over-push-deploys.md).

---

## What's in the repository

```
├── application/          two services — the payload the pipeline carries
│   ├── ivolve-api/       Spring Boot · Actuator probes · JaCoCo
│   └── ivolve-storefront/ Node/Express · prom-client · graceful drain
│
├── infrastructure/
│   ├── terraform/
│   │   ├── bootstrap/    remote state bucket + lock table (run once)
│   │   ├── modules/      12 modules: vpc · security-groups · iam · compute
│   │   │                 alb · rds · s3 · ecr · route53 · cloudwatch
│   │   │                 secrets-manager · backup
│   │   └── environments/ dev · staging · prod — module calls only, no resources
│   ├── ansible/          13 roles, 8 playbooks, dynamic EC2 inventory
│   └── aws/              IAM policy documents, cost reporting
│
├── kubernetes/
│   ├── base/             deployments · services · HPA · PDB · StatefulSet
│   ├── overlays/         dev · staging · prod (Kustomize)
│   ├── helm/             chart with per-environment values
│   ├── policies/         NetworkPolicy — default deny
│   └── rbac/             ci-verifier · developer · auditor · operator
│
├── jenkins/              pipeline · 8-step shared library · agent image · JCasC
├── gitops/argocd/        app-of-apps · AppProjects · applications
├── monitoring/           alert + recording rules · dashboards · Alertmanager
├── scripts/              bootstrap · health-check · backup-etcd · validate-all
├── diagrams/             architecture · pipeline · gitops · security
└── docs/                 architecture · runbooks · 5 ADRs
```

The environments contain **no resources of their own** — only module calls. dev,
staging and prod run identical code and differ only in the values they pass, so
a change proven in dev exercises the same path it will take in production.

---

## Running it yourself

Full walkthrough, including the parts that go wrong:
**[Cloud-Native-DevOps-Handbook → Chapter 00](../Cloud-Native-DevOps-Handbook/00_START_HERE.md)**

### Before you start

- An AWS account with billing enabled — **this is not free-tier**
- An existing EC2 key pair, a Route 53 hosted zone, an issued ACM certificate
- Terraform ≥ 1.6 · Ansible ≥ 9.0 · AWS CLI ≥ 2.15 · kubectl ≥ 1.30 · Helm ≥ 3.15 · kustomize · jq

### What it costs

| Environment | Monthly | Shape |
|-------------|--------:|-------|
| `dev` | **~$180** | 1 control plane, 2 × t3.medium workers, shared NAT, `db.t3.small` |
| `staging` | ~$600 | production topology, smaller instances |
| `prod` | ~$1,300 | 3 control planes, 4 × t3.xlarge workers, Multi-AZ RDS + replica |

Build `dev`. It exercises every code path here. The three things that actually
cost money, in order: EC2 instances, NAT gateways (~$32/month **each** — prod
runs three), and Multi-AZ RDS.

Set a billing alarm first, and get into the habit of destroying the environment
at the end of a session. Rebuilding takes about 45 minutes and costs nothing.

### Build it

```bash
git clone https://github.com/WaleedDarwesh/cloud-native-devops-platform.git
cd cloud-native-devops-platform

cp infrastructure/terraform/environments/dev/terraform.tfvars.example \
   infrastructure/terraform/environments/dev/terraform.tfvars
$EDITOR infrastructure/terraform/environments/dev/terraform.tfvars

cp infrastructure/ansible/group_vars/vault.yml.example \
   infrastructure/ansible/group_vars/vault.yml
ansible-vault encrypt infrastructure/ansible/group_vars/vault.yml

./scripts/bootstrap-platform.sh dev      # ~45 min, mostly waiting on AWS
```

Then confirm it actually works, rather than assuming:

```bash
./scripts/get-kubeconfig.sh dev
./scripts/health-check.sh dev
```

`health-check.sh` exercises the cluster, workloads, networking, monitoring,
GitOps and security posture, and exits non-zero naming whatever is broken.

### Doing it by hand

If you'd rather see each phase, the bootstrap script is just these steps:

```bash
# 1 · remote state backend, once per AWS account
cd infrastructure/terraform/bootstrap && terraform init && terraform apply

# 2 · infrastructure — read the plan before applying it
cd ../environments/dev
terraform init
terraform plan -out=tfplan
terraform apply tfplan

# 3 · the cluster
export IVOLVE_BASTION_IP=$(terraform output -raw bastion_public_ip)
cd ../../../ansible
ansible-galaxy collection install -r requirements.yml
ansible-playbook playbooks/site.yml
```

`terraform plan -out=tfplan` then applying the saved plan is deliberate. `-/+` in
a plan means destroy-and-recreate, and on a database that is your data.

```bash
make help          # every operational target
make validate      # everything CI would check, locally
```

---

## Security

Full posture in [docs/security.md](docs/security.md); layer map in
[diagrams/security-layers.txt](diagrams/security-layers.txt).

**There are no long-lived AWS access keys anywhere in this platform.** Every
instance authenticates with an EC2 instance profile. The RDS password is
generated by Terraform, written straight into Secrets Manager, and read from
there by External Secrets — no human handles it and it appears in no tfvars file.

Every application container runs non-root with a read-only root filesystem, all
capabilities dropped, `seccompProfile: RuntimeDefault`, and no service account
token mounted. Namespaces enforce the `restricted` Pod Security Standard at
admission, so these are refused rather than reported.

NetworkPolicy is default-deny — a new pod can reach nothing until a rule says
otherwise — and pod egress explicitly denies `169.254.169.254`, the standard
SSRF-to-credential-theft path. IMDSv2 is required at the instance level, closing
it from both ends.

RBAC is scoped so that **CI can watch a rollout but not cause one**: the
`ci-verifier` account has `get`/`list`/`watch` and deliberately not `patch`. If
the pipeline could apply, "git is the source of truth" would be a convention
rather than a constraint.

What an attacker actually gets:

| Compromise | What they hold |
|---|---|
| A dependency | Trivy blocks the build; nothing is published |
| **Jenkins** | a git token and ECR push access. **No cluster write access.** |
| A running pod | read-only FS, no capabilities, no token, no metadata endpoint, egress limited to the database and `:443` |
| A worker node | `NodeRestriction` blocks self-relabelling and reading other nodes' secrets |

---

## Monitoring

`kube-prometheus-stack` — Prometheus and Alertmanager at two replicas each with
required pod anti-affinity, plus Grafana, node-exporter and kube-state-metrics.

Prometheus watches inside the cluster. CloudWatch watches EC2 status checks, RDS,
ALB target health and Route 53 — because if the cluster is down, Prometheus is
down with it, and you still want something reporting.

Alerts are symptom-based where possible. `IvolveHighErrorRate` fires on the
user-visible error *ratio*, not a raw count: 50 errors matters at 100 rps and
doesn't at 100,000. There's SLO burn-rate alerting that pages when the monthly
error budget is being spent about 14× faster than sustainable, and inhibition
rules so a failed node produces one page rather than thirty.

Every alert carries a `runbook_url` pointing at [docs/runbooks.md](docs/runbooks.md).
An alert the on-call engineer can't act on is a bug in the alert.

Dashboards are ConfigMaps loaded by the Grafana sidecar with
`allowUiUpdates: false`, so a dashboard change is a reviewed commit rather than
someone editing a panel at 2am.

---

## Failure behaviour

| Failure | Response | User impact |
|---------|----------|-------------|
| Worker node lost | ASG replaces it; pods reschedule | **none** — PDBs keep 2+ replicas serving |
| Control plane node lost | NLB routes to the other two; etcd keeps quorum | **none** |
| Availability zone lost | workloads reschedule; RDS fails over | brief; one AZ of capacity gone |
| RDS primary lost | Multi-AZ automatic failover | ~60s of connection errors |
| Bad deploy | readiness fails, rollout stalls | **none** — old version keeps serving |
| Two control plane nodes lost | quorum lost, API read-only | **restore required** |
| Region lost | manual restore from cross-region backups | hours, and untested |

etcd snapshots are handled by [`scripts/backup-etcd.sh`](scripts/backup-etcd.sh),
which verifies the snapshot before uploading it to S3 with KMS encryption. It is
a script intended to be driven by a systemd timer — **there is no scheduler
deployed in this repository**, which is the honest state of it. AWS Backup does
cover RDS on a tag-driven plan with Vault Lock.

The restore procedure is written up in
[docs/runbooks.md](docs/runbooks.md#etcd-restore). GitOps shortens it
considerably: workload state comes back from git automatically, so only
cluster-level objects need attention.

---

## Design decisions

Recorded with the costs they accepted, not just the benefits.

| ADR | Decision | Trade accepted |
|-----|----------|----------------|
| [0001](docs/adr/0001-kubeadm-over-managed-kubernetes.md) | kubeadm, not EKS | we own etcd backups, cert rotation and upgrades |
| [0002](docs/adr/0002-gitops-over-push-deploys.md) | Argo CD pull, not `kubectl apply` | deploys take ~3 minutes longer |
| [0003](docs/adr/0003-calico-cni.md) | Calico, not Flannel | an operator CRD layer to understand |
| [0004](docs/adr/0004-monorepo-for-manifests.md) | Monorepo | Argo CD's token reads source, not just manifests |
| [0005](docs/adr/0005-no-cpu-limits.md) | CPU requests, no CPU limits | a pod can use idle CPU on its node |

The last one diverges from common advice, so it's worth a sentence: CFS
throttling on a JVM produces latency spikes worse than the noisy-neighbour risk a
limit avoids. Requests plus the namespace ResourceQuota bound consumption
instead. Memory limits *are* set, because memory is incompressible.

---

## Known gaps

Stated plainly rather than left to be discovered:

- **No multi-region failover.** Backups are copied cross-region; there is no
  tested restore runbook and no warm standby. The RTO above is a guess.
- **etcd backup is not scheduled.** The script exists and is verified; nothing
  runs it on a timer yet.
- **No service mesh.** Service-to-service traffic isn't mTLS-encrypted.
  NetworkPolicy controls who may talk to whom, not what's readable on the wire.
- **No progressive delivery.** Rolling updates catch a pod that won't start, but
  not a release that starts fine and is subtly wrong. Argo Rollouts with
  automated metric analysis is the next thing I'd add.
- **Images are scanned but not signed.** Scanning proves what's in an image;
  signing proves the pipeline produced it. Cosign plus an admission check would
  close that.
- **HA claims are reasoned about, not continuously verified.** No automated
  chaos testing.
- **Single AWS account.** Production and non-production share a boundary.
  Separate accounts would be the next real hardening step.

---

## Documentation

| Document | Contents |
|----------|----------|
| [architecture.md](docs/architecture.md) | topology, layer ownership, HA analysis |
| [installation.md](docs/installation.md) | end-to-end setup, costs, first-run failures |
| [pipeline.md](docs/pipeline.md) | every stage, what blocks where, library conventions |
| [gitops-workflow.md](docs/gitops-workflow.md) | pull vs push, sync policy, waves, rollback |
| [security.md](docs/security.md) | credentials, hardening, RBAC, threat model |
| [monitoring.md](docs/monitoring.md) | stack, alerting philosophy, recording rules |
| [runbooks.md](docs/runbooks.md) | one entry per alert — confirm, then fix |
| [adr/](docs/adr/) | five decisions with their costs |

There's also a **[47-chapter handbook](../Cloud-Native-DevOps-Handbook/)** that
teaches this platform from zero, with every code sample verified against the
files here.

---

## Contributing

```bash
./scripts/validate-all.sh    # run this before pushing
```

Conventions and the PR checklist are in [CONTRIBUTING.md](CONTRIBUTING.md).
Security issues: [SECURITY.md](SECURITY.md) — please don't open a public issue.

---

## License

MIT — see [LICENSE](LICENSE).

---

<div align="center">

**Waleed Darwesh** · Cloud & DevOps Engineer

[![LinkedIn](https://img.shields.io/badge/LinkedIn-Connect-0A66C2?style=flat-square&logo=linkedin&logoColor=white)](https://www.linkedin.com/in/waleeddarwesh1)
[![GitHub](https://img.shields.io/badge/GitHub-Follow-181717?style=flat-square&logo=github&logoColor=white)](https://github.com/WaleedDarwesh)

</div>
