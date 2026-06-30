# Installation

End to end, from an empty AWS account to a working platform. Roughly 45–60
minutes, most of it waiting on AWS.

## Prerequisites

### Tooling

| Tool | Version | Purpose |
|------|---------|---------|
| Terraform | ≥ 1.6 | infrastructure |
| Ansible | ≥ 9.0 | configuration |
| AWS CLI | ≥ 2.15 | credentials, verification |
| kubectl | ≥ 1.30 | cluster access |
| Helm | ≥ 3.15 | chart installs |
| kustomize | ≥ 5.4 | overlay rendering |
| jq | any | script glue |

```bash
# Verify everything at once
for t in terraform ansible aws kubectl helm kustomize jq; do
  printf '%-12s %s\n' "$t" "$(command -v $t || echo MISSING)"
done
```

### AWS

- An account with permission to create VPC, EC2, RDS, IAM, S3, KMS and ECR
  resources.
- **An EC2 key pair that already exists** in the target region. Terraform
  references it; it does not create it.
- **A Route53 public hosted zone** for your domain.
- **An ACM certificate** in the same region covering your hostname and its
  wildcard, in `ISSUED` state.

```bash
aws sts get-caller-identity          # confirm credentials
aws ec2 describe-key-pairs --key-names ivolve-prod
aws acm list-certificates --query "CertificateSummaryList[?Status=='ISSUED']"
```

### Cost

A rough production figure, us-east-1, before free-tier credits:

| Item | Monthly |
|------|---------|
| 3 × t3.large control plane | ~$150 |
| 4 × t3.xlarge workers | ~$480 |
| 1 × t3.xlarge CI/CD | ~$120 |
| RDS db.r6g.large Multi-AZ + replica | ~$390 |
| 3 × NAT gateway | ~$100 |
| ALB, S3, ECR, KMS, backups | ~$60 |
| **Total** | **~$1,300** |

`dev` with a single NAT, one control plane and `db.t3.small` is roughly $180.
Start there.

> Destroy what you are not using. `terraform destroy` in the dev environment is
> a one-line habit that saves a four-figure surprise.

---

## 1 · Clone and configure

```bash
git clone https://github.com/WaleedDarwesh/cloud-native-devops-platform.git
cd cloud-native-devops-platform

cp infrastructure/terraform/environments/dev/terraform.tfvars.example \
   infrastructure/terraform/environments/dev/terraform.tfvars
```

Fill in `terraform.tfvars`:

```hcl
key_pair_name       = "ivolve-dev"
trusted_admin_cidrs = ["203.0.113.42/32"]   # your IP. Not 0.0.0.0/0.
domain_name         = "example.com"
app_subdomain       = "dev.ivolve.example.com"
acm_certificate_arn = "arn:aws:acm:us-east-1:111122223333:certificate/..."
```

`terraform.tfvars` is gitignored. The `.example` is not.

## 2 · Ansible secrets

```bash
cd infrastructure/ansible
cp group_vars/vault.yml.example group_vars/vault.yml
# fill in the values
ansible-vault encrypt group_vars/vault.yml

echo 'your-vault-password' > .vault_pass && chmod 600 .vault_pass
cd ../..
```

`.vault_pass` is gitignored. In CI the password comes from Secrets Manager and
is never written to disk.

## 3 · Everything, in one command

```bash
./scripts/bootstrap-platform.sh dev
```

That runs the six phases below. If you would rather do them by hand, or a phase
fails and you want to resume, run them individually.

---

## Manual path

### 3a · Remote state backend

Once per AWS account. State cannot live in the bucket that holds state, so this
root module uses local state and marks its resources `prevent_destroy`.

```bash
cd infrastructure/terraform/bootstrap
terraform init
terraform apply
cd ../../..
```

### 3b · Infrastructure

```bash
cd infrastructure/terraform/environments/dev
terraform init
terraform plan -out=tfplan     # read this. Never apply blind.
terraform apply tfplan
```

~15 minutes, mostly RDS.

```bash
terraform output
```

### 3c · Ansible inventory

The dynamic inventory reaches private nodes through the bastion, so the
ProxyCommand needs the bastion's live address:

```bash
export IVOLVE_BASTION_IP=$(terraform output -raw bastion_public_ip)
cd ../../ansible

ansible-galaxy collection install -r requirements.yml
ansible-inventory --graph      # should list control_plane, worker, cicd
ansible all -m ping
```

If `--graph` is empty, the EC2 tags are wrong — check `Project=ivolve` and
`Role=` on the instances.

### 3d · Build the cluster

```bash
ansible-playbook playbooks/site.yml --check    # dry run
ansible-playbook playbooks/site.yml
```

~25 minutes. Stages, if you want them separately:

```bash
ansible-playbook playbooks/site.yml --tags baseline     # hardening
ansible-playbook playbooks/site.yml --tags kubernetes   # kubeadm cluster
ansible-playbook playbooks/site.yml --tags addons       # ingress, storage, certs
ansible-playbook playbooks/site.yml --tags cicd         # Jenkins, Sonar, Nexus
ansible-playbook playbooks/site.yml --tags monitoring   # Prometheus, Grafana
ansible-playbook playbooks/site.yml --tags gitops       # ArgoCD
```

### 3e · Cluster access

```bash
cd ../..
./scripts/get-kubeconfig.sh dev
kubectl get nodes
```

The script merges into `~/.kube/config` under a `ivolve-dev` context rather
than overwriting it.

### 3f · Verify

```bash
./scripts/health-check.sh dev
```

Checks the cluster, workloads, networking, monitoring, GitOps and security
posture. Non-zero exit means something is genuinely wrong; the output names it.

---

## 4 · Post-install

### Credentials

```bash
# ArgoCD
kubectl -n argocd get secret argocd-initial-admin-secret \
  -o jsonpath='{.data.password}' | base64 -d

# Grafana
kubectl -n monitoring get secret grafana-admin \
  -o jsonpath='{.data.admin-password}' | base64 -d
```

Change both immediately. The ArgoCD initial secret should then be deleted:

```bash
kubectl -n argocd delete secret argocd-initial-admin-secret
```

### Endpoints

| Service | URL |
|---------|-----|
| Application | `https://dev.ivolve.example.com` |
| ArgoCD | `https://argocd.ivolve.example.com` |
| Grafana | `https://grafana.ivolve.example.com` |
| Jenkins | `https://jenkins.ivolve.example.com` |
| SonarQube | `https://sonarqube.ivolve.example.com` |

### GitHub webhook

In the repository settings → Webhooks:

- **Payload URL** `https://jenkins.ivolve.example.com/github-webhook/`
- **Content type** `application/json`
- **Secret** the value stored at `ivolve-dev/ci/github`
- **Events** Just the push event

Without the webhook, Jenkins falls back to polling and feedback becomes minutes
slower than it needs to be.

---

## Promoting to production

```bash
cp infrastructure/terraform/environments/prod/terraform.tfvars.example \
   infrastructure/terraform/environments/prod/terraform.tfvars
# edit, then:
./scripts/bootstrap-platform.sh prod
```

The script requires you to type `prod` before applying. That prompt is
deliberate.

---

## Teardown

```bash
cd infrastructure/terraform/environments/dev
terraform destroy
```

Production has `deletion_protection` on RDS and the ALB, and `prevent_destroy`
on the state backend. Removing those is a deliberate, separate commit — which
is the intent.

---

## Common first-run failures

**`ansible-inventory --graph` returns nothing**
EC2 tags do not match the inventory filter. Confirm `Project=ivolve` and a
`Role` tag on each instance.

**Hosts unreachable through the bastion**
`IVOLVE_BASTION_IP` is not exported, or your IP is not in
`trusted_admin_cidrs`. A changed home IP is the usual cause.

**Nodes stay `NotReady` after `kubeadm init`**
Calico has not finished installing. `kubectl -n calico-system get pods`. If
`calico-node` is crash-looping, `pod_network_cidr` almost certainly overlaps
the VPC CIDR.

**Pods stuck in `ContainerCreating`**
containerd's cgroup driver does not match the kubelet's. Check
`SystemdCgroup = true` in `/etc/containerd/config.toml`.

**`terraform apply` fails on the ACM certificate**
The certificate must be `ISSUED` and in the same region as the ALB.

Everything else: [runbooks.md](runbooks.md).
