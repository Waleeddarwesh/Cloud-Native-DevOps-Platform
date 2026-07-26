###############################################################################
# iVolve Platform — production environment composition.
#
# This root module wires the reusable modules together. It contains no
# resources of its own: everything is a module call, so dev/staging/prod differ
# only in the values they pass, never in the code they run.
###############################################################################

locals {
  environment = "prod"
  name_prefix = "${var.project_name}-${local.environment}"

  common_tags = {
    Project     = var.project_name
    Environment = local.environment
    ManagedBy   = "terraform"
    Owner       = var.owner
    CostCenter  = var.cost_center
    Repository  = var.repository_url
  }
}

# Buckets and the KMS key come first: almost everything else encrypts with it.
module "storage" {
  source = "../../modules/s3"

  name_prefix             = local.name_prefix
  artifact_retention_days = 180
  log_retention_days      = 730
  backup_retention_days   = 730
  tags                    = local.common_tags
}

module "network" {
  source = "../../modules/vpc"

  name_prefix          = local.name_prefix
  aws_region           = var.aws_region
  vpc_cidr             = var.vpc_cidr
  availability_zones   = var.availability_zones
  single_nat_gateway   = false # one NAT per AZ: no shared failure domain
  enable_flow_logs     = true
  flow_logs_bucket_arn = module.storage.logs_bucket_arn
  tags                 = local.common_tags
}

module "registry" {
  source = "../../modules/ecr"

  name_prefix          = local.name_prefix
  repository_names     = var.ecr_repositories
  kms_key_arn          = module.storage.kms_key_arn
  retained_image_count = 50
  tags                 = local.common_tags
}

module "iam" {
  source = "../../modules/iam"

  name_prefix          = local.name_prefix
  aws_region           = var.aws_region
  cluster_name         = var.cluster_name
  ecr_repository_arns  = values(module.registry.repository_arns)
  artifacts_bucket_arn = module.storage.artifacts_bucket_arn
  kms_key_arn          = module.storage.kms_key_arn
  tags                 = local.common_tags
}

# The ALB security group must exist before node rules can reference it, so the
# load balancer module is instantiated ahead of security-groups and compute.
module "load_balancer" {
  source = "../../modules/alb"

  name_prefix                = local.name_prefix
  vpc_id                     = module.network.vpc_id
  public_subnet_ids          = module.network.public_subnet_ids
  private_subnet_ids         = module.network.private_subnet_ids
  worker_asg_name            = module.compute.worker_asg_name
  control_plane_instance_ids = module.compute.control_plane_instance_ids
  acm_certificate_arn        = var.acm_certificate_arn
  logs_bucket_name           = module.storage.logs_bucket_name
  create_apiserver_lb        = true # three control plane nodes behind one endpoint
  enable_deletion_protection = true
  tags                       = local.common_tags
}

module "security_groups" {
  source = "../../modules/security-groups"

  name_prefix           = local.name_prefix
  vpc_id                = module.network.vpc_id
  cluster_name          = var.cluster_name
  alb_security_group_id = module.load_balancer.security_group_id
  trusted_admin_cidrs   = var.trusted_admin_cidrs
  tags                  = local.common_tags
}

module "compute" {
  source = "../../modules/compute"

  name_prefix        = local.name_prefix
  cluster_name       = var.cluster_name
  kubernetes_version = var.kubernetes_version
  key_pair_name      = var.key_pair_name

  public_subnet_ids  = module.network.public_subnet_ids
  private_subnet_ids = module.network.private_subnet_ids

  bastion_sg_id       = module.security_groups.bastion_sg_id
  control_plane_sg_id = module.security_groups.control_plane_sg_id
  worker_sg_id        = module.security_groups.worker_sg_id
  cicd_sg_id          = module.security_groups.cicd_sg_id

  node_instance_profile_name = module.iam.node_instance_profile_name
  cicd_instance_profile_name = module.iam.cicd_instance_profile_name

  control_plane_count         = 3 # etcd quorum survives one node loss
  control_plane_instance_type = "t3.large"
  worker_instance_type        = "t3.xlarge"
  worker_min_size             = 3
  worker_max_size             = 12
  worker_desired_capacity     = 4
  cicd_instance_type          = "t3.xlarge"

  tags = local.common_tags
}

module "database" {
  source = "../../modules/rds"

  name_prefix         = local.name_prefix
  database_subnet_ids = module.network.database_subnet_ids
  database_sg_id      = module.security_groups.database_sg_id
  kms_key_arn         = module.storage.kms_key_arn

  instance_class        = "db.r6g.large"
  allocated_storage     = 100
  max_allocated_storage = 500
  multi_az              = true
  create_read_replica   = true
  backup_retention_days = 30
  deletion_protection   = true
  skip_final_snapshot   = false

  tags = merge(local.common_tags, { Backup = "true" })
}

module "dns" {
  source = "../../modules/route53"

  name_prefix   = local.name_prefix
  domain_name   = var.domain_name
  app_subdomain = var.app_subdomain
  alb_dns_name  = module.load_balancer.dns_name
  alb_zone_id   = module.load_balancer.zone_id
  tags          = local.common_tags
}

module "secrets" {
  source = "../../modules/secrets-manager"

  name_prefix = local.name_prefix
  kms_key_arn = module.storage.kms_key_arn
  tags        = local.common_tags
}

module "observability" {
  source = "../../modules/cloudwatch"

  name_prefix           = local.name_prefix
  aws_region            = var.aws_region
  kms_key_arn           = module.storage.kms_key_arn
  alert_email_addresses = var.alert_email_addresses

  worker_asg_name            = module.compute.worker_asg_name
  worker_min_healthy         = 3
  control_plane_instance_ids = module.compute.control_plane_instance_ids

  rds_instance_id         = "${local.name_prefix}-mysql"
  alb_arn_suffix          = split("/", module.load_balancer.target_group_arn)[1]
  alb_target_group_suffix = split(":", module.load_balancer.target_group_arn)[5]

  log_retention_days = 365
  tags               = local.common_tags
}

module "backup" {
  source = "../../modules/backup"

  name_prefix       = local.name_prefix
  kms_key_arn       = module.storage.kms_key_arn
  enable_vault_lock = true

  daily_retention_days  = 35
  weekly_retention_days = 730

  tags = local.common_tags
}
