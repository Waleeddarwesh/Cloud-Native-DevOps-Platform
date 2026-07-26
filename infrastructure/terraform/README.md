# Terraform

All AWS infrastructure for the iVolve platform. Nothing is created by hand.

## Layout

```
terraform/
├── bootstrap/                 # remote-state bucket + lock table (run once, local state)
├── modules/                   # reusable, environment-agnostic building blocks
│   ├── vpc/                   # 3-tier network, per-AZ NAT, flow logs, S3 endpoint
│   ├── security-groups/       # least-privilege SGs, referenced by id not CIDR
│   ├── iam/                   # instance roles, no long-lived access keys
│   ├── compute/               # bastion, kubeadm control plane, worker ASG, CI/CD host
│   ├── alb/                   # public ALB + internal apiserver NLB
│   ├── rds/                   # Multi-AZ MySQL, generated credentials -> Secrets Manager
│   ├── s3/                    # artifacts/logs/backup buckets + platform KMS key
│   ├── ecr/                   # immutable-tag repositories, scan on push
│   ├── route53/               # DNS records + health check
│   ├── cloudwatch/            # infra alarms, dashboard, SNS
│   ├── secrets-manager/       # secret containers + rotation policy
│   └── backup/                # tag-driven AWS Backup plan with vault lock
└── environments/
    ├── dev/                   # 1 control plane, shared NAT, single-AZ RDS
    ├── staging/               # production topology, smaller instances
    └── prod/                  # 3 control planes, Multi-AZ, vault lock, deletion protection
```

The environments contain **no resources of their own** — only module calls. dev,
staging and prod run identical code and differ only in the values they pass.

## First run

```bash
# 1. Create the state backend (once per AWS account)
cd bootstrap
terraform init
terraform apply

# 2. Provision an environment
cd ../environments/dev
cp terraform.tfvars.example terraform.tfvars   # fill in the blanks
terraform init
terraform plan  -out=tfplan
terraform apply tfplan
```

## Conventions

| Rule | Why |
|------|-----|
| Modules never hardcode a region or account | keeps them reusable across environments |
| Every module takes `name_prefix` and `tags` | consistent naming and cost allocation |
| Secrets are never Terraform inputs | plaintext would land in the state file |
| `terraform.tfvars` is gitignored, `.example` is committed | no credentials in version control |
| State is locked via DynamoDB | concurrent applies corrupt state |
| `prevent_destroy` on state and etcd volumes | protects the unrecoverable things |

## Before every apply

```bash
terraform fmt -recursive -check
terraform validate
tflint
tfsec .        # or: trivy config .
terraform plan -out=tfplan     # read the plan; never apply blind
```
