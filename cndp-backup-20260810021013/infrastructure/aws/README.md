# AWS

Everything AWS is created by Terraform in [`../terraform`](../terraform).
Nothing in this directory provisions anything.

## What lives here

`policies/` — IAM policy documents kept as standalone JSON where they are
easier to review, diff and lint than as an inline `jsonencode()` block in HCL.
The Terraform IAM module reads them with `file()`.

`scripts/` — one-off operational helpers that are not part of any provisioning
path: cost queries, tag audits, and the occasional cleanup that is deliberately
not automated.

## Service inventory

| Service | Purpose | Defined in |
|---------|---------|-----------|
| VPC, subnets, NAT, IGW, flow logs | three-tier network across 3 AZs | `modules/vpc` |
| EC2, Auto Scaling, launch templates | control plane, workers, bastion, CI/CD | `modules/compute` |
| ALB + internal NLB | public entry point; apiserver endpoint | `modules/alb` |
| RDS MySQL | Multi-AZ database with a read replica | `modules/rds` |
| ECR | immutable-tag image repositories | `modules/ecr` |
| S3 + KMS | artifacts, logs, backups | `modules/s3` |
| IAM | instance roles — no long-lived access keys | `modules/iam` |
| Route53 + ACM | DNS, health checks, TLS | `modules/route53` |
| CloudWatch + SNS | infrastructure alarms and the dashboard | `modules/cloudwatch` |
| Secrets Manager | runtime credentials and rotation policy | `modules/secrets-manager` |
| AWS Backup | tag-driven plan with Vault Lock | `modules/backup` |

## Cost

Full production is roughly **$1,300/month** in us-east-1; `dev` is about
**$180**. The breakdown is in [`../../docs/installation.md`](../../docs/installation.md).

The three biggest levers, in order: worker instance size, RDS Multi-AZ, and NAT
gateways (one per AZ costs ~$100/month more than a shared one, and that is the
first thing to collapse in a non-production environment).
