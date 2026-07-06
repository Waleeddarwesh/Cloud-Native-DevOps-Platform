###############################################################################
# iVolve Platform — development environment.
#
# Same modules as production, deliberately cheaper: one control plane node,
# one shared NAT gateway, single-AZ database, no deletion protection. The point
# is that the *code path* is identical, so a change proven here behaves the
# same way in prod.
###############################################################################

locals {
  environment = "dev"
  name_prefix = "${var.project_name}-${local.environment}"

  common_tags = {
    Project     = var.project_name
    Environment = local.environment
    ManagedBy   = "terraform"
    Owner       = var.owner
    CostCenter  = var.cost_center
  }
}

module "storage" {
  source = "../../modules/s3"

  name_prefix             = local.name_prefix
  artifact_retention_days = 30
  log_retention_days      = 30
  backup_retention_days   = 30
  tags                    = local.common_tags
}

module "network" {
  source = "../../modules/vpc"

  name_prefix          = local.name_prefix
  aws_region           = var.aws_region
  vpc_cidr             = var.vpc_cidr
  availability_zones   = var.availability_zones
  single_nat_gateway   = true # one NAT saves ~$65/month; acceptable in dev
  enable_flow_logs     = false
  flow_logs_bucket_arn = module.storage.logs_bucket_arn
  tags                 = local.common_tags
}

module "registry" {
  source = "../../modules/ecr"

  name_prefix          = local.name_prefix
  repository_names     = var.ecr_repositories
  kms_key_arn          = module.storage.kms_key_arn
  retained_image_count = 10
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
  create_operator_role = false
  tags                 = local.common_tags
}

module "load_balancer" {
  source = "../../modules/alb"

  name_prefix                = local.name_prefix
  vpc_id                     = module.network.vpc_id
  public_subnet_ids          = module.network.public_subnet_ids
  private_subnet_ids         = module.network.private_subnet_ids
  worker_asg_name            = module.compute.worker_asg_name
  acm_certificate_arn        = var.acm_certificate_arn
  logs_bucket_name           = module.storage.logs_bucket_name
  create_apiserver_lb        = false # single control plane node in dev
  enable_deletion_protection = false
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

  control_plane_count         = 1
  control_plane_instance_type = "t3.medium"
  worker_instance_type        = "t3.medium"
  worker_min_size             = 1
  worker_max_size             = 3
  worker_desired_capacity     = 2
  cicd_instance_type          = "t3.large"

  tags = local.common_tags
}

module "database" {
  source = "../../modules/rds"

  name_prefix         = local.name_prefix
  database_subnet_ids = module.network.database_subnet_ids
  database_sg_id      = module.security_groups.database_sg_id
  kms_key_arn         = module.storage.kms_key_arn

  instance_class        = "db.t3.small"
  allocated_storage     = 20
  max_allocated_storage = 50
  multi_az              = false
  backup_retention_days = 7
  deletion_protection   = false
  skip_final_snapshot   = true # dev data is disposable

  tags = local.common_tags
}

module "secrets" {
  source = "../../modules/secrets-manager"

  name_prefix          = local.name_prefix
  kms_key_arn          = module.storage.kms_key_arn
  recovery_window_days = 0 # allow immediate re-create while iterating
  tags                 = local.common_tags
}

module "observability" {
  source = "../../modules/cloudwatch"

  name_prefix           = local.name_prefix
  aws_region            = var.aws_region
  kms_key_arn           = module.storage.kms_key_arn
  alert_email_addresses = var.alert_email_addresses

  worker_asg_name    = module.compute.worker_asg_name
  worker_min_healthy = 1

  rds_instance_id         = "${local.name_prefix}-mysql"
  alb_arn_suffix          = split("/", module.load_balancer.target_group_arn)[1]
  alb_target_group_suffix = split(":", module.load_balancer.target_group_arn)[5]

  log_retention_days = 14
  tags               = local.common_tags
}
